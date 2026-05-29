"""
Options Co-Pilot — yfinance data proxy
Returns one JSON object per ticker in the same shape the React app uses.
Deploy free on Render or Railway in ~3 minutes.
"""
from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from datetime import datetime, timezone
import time
import numpy as np
import yfinance as yf

app = FastAPI(title="Options Co-Pilot Data Proxy")

# CORS: open for prototyping. In production restrict to your frontend's origin.
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["GET"],
    allow_headers=["*"],
)

# ----- 5-minute in-memory cache so you don't hammer Yahoo -----
_CACHE: dict = {}
_TTL_SECONDS = 300


def _cache_get(key):
    v = _CACHE.get(key)
    if v and time.time() - v[0] < _TTL_SECONDS:
        return v[1]
    return None


def _cache_put(key, val):
    _CACHE[key] = (time.time(), val)


# ----- helpers -----
HIGH_KW = ["earnings", "guidance", "fda", "lawsuit", "investigat", "downgrade", "upgrade",
           "miss", "beat", "delist", "filing", "buyout", "acquisition", "merger", "ceo",
           "recall", "settlement", "bankrupt", "subpoena", "probe"]
BEAR_KW = ["miss", "downgrade", "lawsuit", "investigat", "delay", "delist", "recall",
           "loss", "cut", "warn", "fall", "drop", "concern", "fraud", "weak", "probe"]
BULL_KW = ["beat", "upgrade", "launch", "win", "surge", "growth", "raise", "record",
           "approve", "strong", "rally", "buyback", "expand"]


def classify_news(headline: str):
    h = (headline or "").lower()
    impact = "high" if any(k in h for k in HIGH_KW) else "mid"
    if any(k in h for k in BEAR_KW):
        tone = "bearish"
    elif any(k in h for k in BULL_KW):
        tone = "bullish"
    else:
        tone = "neutral"
    return impact, tone


def realized_vol(closes, window=30):
    if len(closes) < window + 1:
        return float("nan")
    rets = np.diff(np.log(closes[-(window + 1):]))
    return float(np.std(rets) * np.sqrt(252))


def iv_rank_from_history(current_iv, closes):
    """Approximate IV rank using rolling 30-day realized vol as a proxy for historical IV."""
    if np.isnan(current_iv):
        return 50
    rolling = []
    for i in range(30, len(closes), 5):
        rv = realized_vol(closes[: i + 1])
        if not np.isnan(rv):
            rolling.append(rv)
    if not rolling:
        return 50
    arr = np.array(rolling)
    lo, hi = float(arr.min()), float(arr.max())
    if hi - lo < 1e-6:
        return 50
    return int(round(max(0.0, min(1.0, (current_iv - lo) / (hi - lo))) * 100))


def get_atm_iv(t, price):
    try:
        exps = t.options
        if not exps:
            return float("nan"), None
        today = datetime.now().date()
        scored = []
        for e in exps:
            try:
                d = datetime.strptime(e, "%Y-%m-%d").date()
                scored.append((abs((d - today).days - 35), d, e))
            except Exception:
                continue
        if not scored:
            return float("nan"), None
        scored.sort()
        _, _, exp = scored[0]
        chain = t.option_chain(exp)
        calls = chain.calls
        if calls.empty:
            return float("nan"), None
        idx = (calls["strike"] - price).abs().idxmin()
        return float(calls.loc[idx, "impliedVolatility"]), exp
    except Exception:
        return float("nan"), None


def days_to_earnings(t):
    try:
        cal = t.calendar
        if cal is None:
            return -1
        ed = None
        if isinstance(cal, dict):
            ed = cal.get("Earnings Date")
        if isinstance(ed, list) and ed:
            ed = ed[0]
        if ed is None:
            return -1
        d = ed.date() if hasattr(ed, "date") else (ed if hasattr(ed, "year") else None)
        if d is None:
            return -1
        return (d - datetime.now().date()).days
    except Exception:
        return -1


def parse_news(raw_news):
    items = []
    now = time.time()
    for n in (raw_news or [])[:6]:
        title = n.get("title") or (n.get("content") or {}).get("title") or ""
        if not title:
            continue
        pub = n.get("providerPublishTime") or (n.get("content") or {}).get("pubDate") or now
        if isinstance(pub, str):
            try:
                pub = datetime.fromisoformat(pub.replace("Z", "+00:00")).timestamp()
            except Exception:
                pub = now
        age = max(0, now - float(pub))
        date_str = f"{int(age // 3600)}h ago" if age < 86400 else f"{int(age // 86400)}d ago"
        impact, tone = classify_news(title)
        items.append({
            "headline": title,
            "impact": impact,
            "tone": tone,
            "summary": (n.get("summary") or "")[:280],
            "date": date_str,
        })
    return items


# ----- main endpoint -----
@app.get("/stock/{ticker}")
def get_stock(ticker: str):
    ticker = ticker.upper().strip()
    cached = _cache_get(ticker)
    if cached:
        return cached

    try:
        t = yf.Ticker(ticker)
        info = t.info or {}

        hist = t.history(period="1y", interval="1d", auto_adjust=True)
        if hist.empty:
            raise HTTPException(404, f"No data for {ticker}")
        closes = hist["Close"].values.astype(float)
        volumes = hist["Volume"].values.astype(float)
        price = float(closes[-1])

        ma50 = float(np.mean(closes[-50:])) if len(closes) >= 50 else price
        ma200 = float(np.mean(closes[-200:])) if len(closes) >= 200 else price
        if price > ma50 and ma50 > ma200:
            trend = "bullish"
        elif price < ma50 and ma50 < ma200:
            trend = "bearish"
        else:
            trend = "neutral"

        # RSI(14)
        diffs = np.diff(closes)
        if len(diffs) >= 14:
            gains = np.where(diffs > 0, diffs, 0.0)
            losses = np.where(diffs < 0, -diffs, 0.0)
            avg_gain = float(np.mean(gains[-14:]))
            avg_loss = float(np.mean(losses[-14:])) or 1e-9
            rsi = 100 - 100 / (1 + avg_gain / avg_loss)
        else:
            rsi = 50.0

        avg_vol = float(np.mean(volumes[-30:])) if len(volumes) >= 30 else 0.0
        liquidity = "good" if avg_vol > 5_000_000 else "moderate" if avg_vol > 500_000 else "poor"

        atm_iv, atm_exp = get_atm_iv(t, price)
        if np.isnan(atm_iv):
            atm_iv = realized_vol(closes) or 0.3
        iv_rank = iv_rank_from_history(atm_iv, closes)

        dte_earn = days_to_earnings(t)

        # Technical card
        tech_summary = ("Uptrend, above 50 & 200-day MAs" if trend == "bullish"
                        else "Downtrend, below 50 & 200-day MAs" if trend == "bearish"
                        else "No clear trend on the daily")
        tech_details = [
            f"Price ${price:.2f}; 50-day MA ${ma50:.2f}; 200-day MA ${ma200:.2f}.",
            f"RSI(14) {rsi:.0f} — {'overbought' if rsi > 70 else 'oversold' if rsi < 30 else 'neutral momentum'}.",
            f"30-day average volume: {avg_vol:,.0f} shares.",
        ]

        # Fundamental card
        fund_details = []
        if info.get("forwardPE"):
            fund_details.append(f"Forward P/E ~{info['forwardPE']:.1f}.")
        if info.get("profitMargins") is not None:
            fund_details.append(f"Profit margin ~{info['profitMargins'] * 100:.1f}%.")
        if info.get("marketCap"):
            fund_details.append(f"Market cap ~${info['marketCap'] / 1e9:.1f}B.")
        if info.get("dividendYield"):
            fund_details.append(f"Dividend yield ~{info['dividendYield'] * 100:.2f}%.")
        if not fund_details:
            fund_details = ["Limited fundamental data available on the free feed."]
        fund_summary = (info.get("longBusinessSummary") or "")[:140] or "Fundamentals summary unavailable."

        events = []
        if dte_earn >= 0:
            events.append({"label": "Earnings", "daysOut": int(dte_earn), "impact": "high"})

        result = {
            "name": info.get("shortName") or info.get("longName") or ticker,
            "price": round(price, 2),
            "iv": round(float(atm_iv), 3),
            "ivRank": int(iv_rank),
            "trend": trend,
            "liquidity": liquidity,
            "daysToEarnings": int(dte_earn) if dte_earn >= 0 else 999,
            "technical": {"signal": trend, "summary": tech_summary, "details": tech_details},
            "fundamental": {"signal": "neutral", "summary": fund_summary, "details": fund_details},
            "unusual": [{
                "t": "Not available on free feed",
                "d": "Real-time options flow requires a paid source (Unusual Whales, FlashAlpha, etc.)",
                "tone": "neutral",
            }],
            "pattern": {
                "signal": "neutral",
                "summary": "Pattern detection not implemented",
                "details": ["Add a TA library (e.g., ta-lib) or your own pattern logic here."],
            },
            "news": parse_news(getattr(t, "news", None)),
            "events": events,
            "_source": "yfinance (delayed ~15 min)",
            "_fetchedAt": datetime.now(timezone.utc).isoformat(),
        }
        _cache_put(ticker, result)
        return result

    except HTTPException:
        raise
    except Exception as e:
        raise HTTPException(500, f"Fetch failed for {ticker}: {e}")


@app.get("/")
def root():
    return {"ok": True, "endpoints": ["/stock/{ticker}"], "cacheSeconds": _TTL_SECONDS}
