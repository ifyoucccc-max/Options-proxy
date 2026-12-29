# Desktop Browser for iPhone

A web browser that always asks for the desktop version of a site. There is no
mobile view and no switch to turn one on.

It has an address/search bar, back, forward, reload, tabs and bookmarks.

## How desktop mode is forced

- Identifies itself as Safari on a Mac.
- Asks WebKit for desktop content.
- Replaces each page's viewport with a 1280px-wide one, so responsive sites
  pick their desktop layout.
- Reports a 1280x800 screen with no touch points to page scripts.
- Turns off link previews and keeps web links from opening phone apps.

Pinch to zoom in. Turning the phone sideways gives a larger view.

Limits: iPhone browsers must use Apple's WebKit engine, so this behaves like
desktop Safari, not desktop Chrome. A site that detects touch some other way
may still adapt, and some sign-in pages reject in-app browsers.

## Install on your iPhone

Apple does not let an app be installed from a web link. Pick one:

### A. With a Mac (free)

1. Install Xcode 16 or newer and open `DesktopBrowser.xcodeproj`.
2. Under *Signing & Capabilities*, choose your Apple ID as the team and change
   the bundle identifier to something unique.
3. Plug in the iPhone, select it and press Run.
4. If asked, turn on Settings > Privacy & Security > Developer Mode, and trust
   your Apple ID under Settings > General > VPN & Device Management.

### B. With a Windows PC or Mac, without Xcode (free)

1. On GitHub open **Actions > Desktop Browser (iPhone)**, pick the latest
   successful run and download **DesktopBrowser-ipa**. Unzip it.
2. Install the `.ipa` with [Sideloadly](https://sideloadly.io) or
   [AltStore](https://altstore.io), which sign it with your Apple ID.

With a free Apple ID the app stops opening after 7 days and has to be installed
again. A paid Apple Developer account ($99 a year) extends this to a year and
allows TestFlight.
