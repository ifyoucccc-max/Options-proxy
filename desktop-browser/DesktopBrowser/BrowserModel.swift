import SwiftUI
import WebKit

struct Bookmark: Codable, Identifiable, Equatable {
    var title: String
    var url: URL
    var id: URL { url }
}

/// The open tabs and saved bookmarks.
final class BrowserModel: ObservableObject {
    @Published private(set) var tabs: [Tab] = []
    @Published var selectedID: UUID?
    @Published private(set) var bookmarks: [Bookmark] = [] {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(bookmarks), forKey: "bookmarks")
        }
    }

    static let homePage = URL(string: "https://www.google.com")!

    var selected: Tab? { tabs.first { $0.id == selectedID } }

    init() {
        if let data = UserDefaults.standard.data(forKey: "bookmarks"),
           let saved = try? JSONDecoder().decode([Bookmark].self, from: data) {
            bookmarks = saved
        }
        // "-startURL <address>" as a launch argument overrides the home page.
        let start = UserDefaults.standard.string(forKey: "startURL").flatMap { Self.url(from: $0) }
        newTab(start ?? Self.homePage)
    }

    func newTab(_ url: URL = BrowserModel.homePage) {
        add(Tab()).load(url)
    }

    @discardableResult
    private func add(_ tab: Tab) -> Tab {
        tab.openInNewTab = { [weak self] configuration in
            let child = Tab(configuration: configuration)
            self?.add(child)
            return child.webView
        }
        tab.closeRequested = { [weak self, weak tab] in
            if let tab { self?.close(tab) }
        }
        tabs.append(tab)
        selectedID = tab.id
        return tab
    }

    func close(_ tab: Tab) {
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        tabs.remove(at: index)
        if tabs.isEmpty {
            newTab()
        } else if selectedID == tab.id {
            selectedID = tabs[min(index, tabs.count - 1)].id
        }
    }

    func isBookmarked(_ url: URL?) -> Bool {
        bookmarks.contains { $0.url == url }
    }

    func toggleBookmark(title: String, url: URL) {
        if isBookmarked(url) {
            bookmarks.removeAll { $0.url == url }
        } else {
            bookmarks.append(Bookmark(title: title.isEmpty ? url.absoluteString : title, url: url))
        }
    }

    func removeBookmarks(at offsets: IndexSet) {
        bookmarks.remove(atOffsets: offsets)
    }

    /// Turn what was typed in the address bar into a web address or a search.
    static func url(from input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }

        let lower = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return URL(string: text)
        }
        let looksLikeAddress = !text.contains(" ") && (text.contains(".") || lower.hasPrefix("localhost"))
        if looksLikeAddress, let url = URL(string: "https://" + text) {
            return url
        }
        var search = URLComponents(string: "https://www.google.com/search")!
        search.queryItems = [URLQueryItem(name: "q", value: text)]
        return search.url
    }
}
