import SwiftUI
import WebKit

struct ConsoleEntry: Identifiable {
    let id = UUID()
    let level: String
    let text: String
}

final class RuntimeModel: ObservableObject {
    @Published var url: URL?
    @Published var error: String?
    @Published var entries: [ConsoleEntry] = []
    private var server: LocalServer?
    weak var webView: WKWebView?

    func start(root: URL, entry: String) {
        guard server == nil else { return }
        let instance = LocalServer(root: root)
        server = instance
        instance.start { [weak self, weak instance] result in
            guard let self, let instance, self.server === instance else { return }
            switch result {
            case .success(let base): self.url = base.appendingPathComponent(entry)
            case .failure(let error): self.error = error.localizedDescription
            }
        }
    }

    func stop() {
        server?.stop()
        server = nil
        url = nil
    }

    func log(_ level: String, _ message: String) {
        entries.append(ConsoleEntry(level: level, text: String(message.prefix(4000))))
        if entries.count > 300 { entries.removeFirst(entries.count - 300) }
    }
}

struct RuntimeView: View {
    let project: WebProject
    let root: URL
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = RuntimeModel()
    @State private var showConsole = false
    @State private var fullscreen = false

    var body: some View {
        VStack(spacing: 0) {
            if !fullscreen {
                HStack(spacing: 18) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(project.name).font(.headline).lineLimit(1)
                        Text("LOCAL").font(.caption2.monospaced()).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { model.webView?.reload() } label: { Image(systemName: "arrow.clockwise") }
                        .accessibilityLabel("Reload")
                    Button { showConsole = true } label: { Image(systemName: "terminal") }
                        .accessibilityLabel("Console")
                    Button { fullscreen = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                        .accessibilityLabel("Hide controls")
                }
                .padding()
                .background(.bar)
                Divider()
            }
            Group {
                if let url = model.url {
                    BrowserView(url: url, model: model)
                } else if let error = model.error {
                    ContentUnavailableView("Server error", systemImage: "exclamationmark.triangle", description: Text(error))
                } else {
                    ProgressView("Starting local server…").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                if fullscreen {
                    Button { fullscreen = false } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .padding(12).background(.regularMaterial, in: Circle())
                    }
                    .padding(10)
                    .accessibilityLabel("Show controls")
                }
            }
        }
        .onAppear { model.start(root: root, entry: project.entry) }
        .onDisappear { model.stop() }
        .sheet(isPresented: $showConsole) { ConsoleView(model: model) }
    }
}

struct ConsoleView: View {
    @ObservedObject var model: RuntimeModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if model.entries.isEmpty {
                    ContentUnavailableView("No messages", systemImage: "terminal")
                } else {
                    List(model.entries) { entry in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(entry.level.uppercased())
                                .font(.caption2.bold())
                                .foregroundStyle(entry.level == "error" ? Color.red : entry.level == "warn" ? Color.orange : Color.secondary)
                            Text(entry.text).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Console")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Clear") { model.entries.removeAll() } }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
    }
}

struct BrowserView: UIViewRepresentable {
    let url: URL
    let model: RuntimeModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model, url: url) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.userContentController.add(context.coordinator, name: "webletConsole")
        let script = """
        (() => {
          const send = (level, args) => {
            try {
              const text = Array.from(args).map(value => {
                if (typeof value === 'string') return value;
                if (value instanceof Error) return value.stack || String(value);
                try { return JSON.stringify(value) ?? String(value); }
                catch (_) { return String(value); }
              }).join(' ');
              window.webkit.messageHandlers.webletConsole.postMessage({level, text: text.slice(0, 4000)});
            } catch (_) {}
          };
          for (const level of ['log', 'info', 'warn', 'error', 'debug']) {
            const original = console[level].bind(console);
            console[level] = (...args) => { original(...args); send(level, args); };
          }
          window.addEventListener('error', event => send('error', [event.message || 'Resource load error']));
          window.addEventListener('unhandledrejection', event => send('error', [event.reason]));
        })();
        """
        configuration.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.allowsBackForwardNavigationGestures = true
        view.load(URLRequest(url: url))
        model.webView = view
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.stopLoading()
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "webletConsole")
        uiView.navigationDelegate = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var model: RuntimeModel?
        let url: URL
        init(model: RuntimeModel, url: URL) { self.model = model; self.url = url }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame,
                  let values = message.body as? [String: String],
                  let text = values["text"] else { return }
            let level = values["level"] ?? "log"
            model?.log(["log", "info", "warn", "error", "debug"].contains(level) ? level : "log", text)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let target = navigationAction.request.url,
                  target.scheme == "http", target.host == url.host, target.port == url.port else {
                decisionHandler(.cancel)
                return
            }
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
                decisionHandler(.cancel)
            } else { decisionHandler(.allow) }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            model?.log("error", error.localizedDescription)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            model?.log("error", error.localizedDescription)
        }
    }
}
