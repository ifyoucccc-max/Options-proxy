import SwiftUI
import WebKit

struct BrowserView: View {
    @ObservedObject var model: BrowserModel

    var body: some View {
        if let tab = model.selected {
            TabScreen(model: model, tab: tab)
                .id(tab.id)
        }
    }
}

private struct TabScreen: View {
    @ObservedObject var model: BrowserModel
    @ObservedObject var tab: Tab

    @State private var address = ""
    @FocusState private var editing: Bool
    @State private var showTabs = false
    @State private var showBookmarks = false

    var body: some View {
        VStack(spacing: 0) {
            addressBar
            ZStack(alignment: .top) {
                WebViewContainer(webView: tab.webView)
                if tab.isLoading {
                    ProgressView(value: tab.progress).progressViewStyle(.linear)
                }
                if let message = tab.errorMessage {
                    Text(message)
                        .padding()
                        .frame(maxWidth: .infinity)
                        .background(.thinMaterial)
                }
            }
            toolbar
        }
        .onAppear { address = tab.url?.absoluteString ?? "" }
        .onChange(of: tab.url) { url in
            if !editing { address = url?.absoluteString ?? "" }
        }
        .sheet(isPresented: $showTabs) { TabList(model: model) }
        .sheet(isPresented: $showBookmarks) { BookmarkList(model: model) }
    }

    private var addressBar: some View {
        HStack {
            TextField("Search or enter address", text: $address)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.webSearch)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($editing)
                .onSubmit {
                    if let url = BrowserModel.url(from: address) { tab.load(url) }
                }
            Button {
                if tab.isLoading { tab.webView.stopLoading() } else { tab.webView.reload() }
            } label: {
                Image(systemName: tab.isLoading ? "xmark" : "arrow.clockwise")
            }
            .accessibilityLabel(tab.isLoading ? "Stop" : "Reload")
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
    }

    private var toolbar: some View {
        HStack {
            button("chevron.left", "Back") { tab.webView.goBack() }
                .disabled(!tab.canGoBack)
            button("chevron.right", "Forward") { tab.webView.goForward() }
                .disabled(!tab.canGoForward)
            button(model.isBookmarked(tab.url) ? "star.fill" : "star", "Bookmark this page") {
                if let url = tab.url { model.toggleBookmark(title: tab.title, url: url) }
            }
            button("book", "Bookmarks") { showBookmarks = true }
            button("square.on.square", "Tabs") { showTabs = true }
        }
        .padding(.vertical, 8)
    }

    private func button(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).frame(maxWidth: .infinity, minHeight: 30)
        }
        .accessibilityLabel(label)
    }
}

/// Shows the tab's existing web view, so switching tabs does not reload it.
private struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

private struct TabList: View {
    @ObservedObject var model: BrowserModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.tabs) { tab in
                    Button {
                        model.selectedID = tab.id
                        dismiss()
                    } label: {
                        TabRow(tab: tab, selected: tab.id == model.selectedID)
                    }
                }
                .onDelete { offsets in
                    offsets.map { model.tabs[$0] }.forEach(model.close)
                }
            }
            .navigationTitle("Tabs")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        model.newTab()
                        dismiss()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New tab")
                }
            }
        }
    }
}

private struct TabRow: View {
    @ObservedObject var tab: Tab
    let selected: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(tab.title.isEmpty ? "New tab" : tab.title).lineLimit(1)
                Text(tab.url?.host ?? "").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if selected { Image(systemName: "checkmark") }
        }
    }
}

private struct BookmarkList: View {
    @ObservedObject var model: BrowserModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.bookmarks) { bookmark in
                    Button {
                        model.selected?.load(bookmark.url)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading) {
                            Text(bookmark.title).lineLimit(1)
                            Text(bookmark.url.absoluteString)
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .onDelete(perform: model.removeBookmarks)
            }
            .overlay {
                if model.bookmarks.isEmpty {
                    Text("Tap the star to save a page.").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Bookmarks")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
