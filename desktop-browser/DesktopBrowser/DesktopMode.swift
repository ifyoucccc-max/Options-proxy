import WebKit

/// Everything that makes a website treat this browser as a desktop computer.
/// There is deliberately no mobile mode and no setting to switch this off.
enum DesktopMode {
    static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 " +
        "(KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    static let width = 1280
    static let height = 800

    static func makeConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.preferredContentMode = .desktop
        configuration.ignoresViewportScaleLimits = true
        configuration.allowsInlineMediaPlayback = true

        let controller = configuration.userContentController
        controller.addUserScript(WKUserScript(source: identityScript,
                                              injectionTime: .atDocumentStart,
                                              forMainFrameOnly: false))
        controller.addUserScript(WKUserScript(source: viewportScript,
                                              injectionTime: .atDocumentStart,
                                              forMainFrameOnly: true))
        return configuration
    }

    /// Hide the signs of a phone that scripts commonly check.
    private static let identityScript = """
    (() => {
      const define = (object, name, value) => {
        try { Object.defineProperty(object, name, { get: () => value, configurable: true }); } catch (e) {}
      };
      define(Navigator.prototype, 'platform', 'MacIntel');
      define(Navigator.prototype, 'maxTouchPoints', 0);
      define(Screen.prototype, 'width', \(width));
      define(Screen.prototype, 'height', \(height));
      define(Screen.prototype, 'availWidth', \(width));
      define(Screen.prototype, 'availHeight', \(height));
    })();
    """

    /// Replace whatever viewport the page asks for (usually "device-width",
    /// which triggers the phone layout) with a desktop-wide one.
    private static let viewportScript = """
    (() => {
      const content = 'width=\(width)';
      const enforce = () => {
        const metas = document.querySelectorAll('meta[name="viewport" i]');
        metas.forEach(meta => {
          if (meta.getAttribute('content') !== content) meta.setAttribute('content', content);
        });
        if (metas.length === 0 && document.head) {
          const meta = document.createElement('meta');
          meta.name = 'viewport';
          meta.content = content;
          document.head.appendChild(meta);
        }
      };
      new MutationObserver(enforce).observe(document, {
        subtree: true, childList: true, attributes: true, attributeFilter: ['content', 'name']
      });
      enforce();
    })();
    """
}
