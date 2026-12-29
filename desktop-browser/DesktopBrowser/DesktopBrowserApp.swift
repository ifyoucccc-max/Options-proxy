import SwiftUI

@main
struct DesktopBrowserApp: App {
    @StateObject private var model = BrowserModel()

    var body: some Scene {
        WindowGroup {
            BrowserView(model: model)
        }
    }
}
