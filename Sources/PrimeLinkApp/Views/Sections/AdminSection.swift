import SwiftUI
import WebKit

/// Hosts the printer's own CentreWare interface.
///
/// Address book, network and security settings live behind a login in the
/// device's web interface. Reimplementing that badly would be worse than
/// showing the real thing, so this embeds it rather than guessing at it.
struct AdminSection: View {
    @Environment(AppModel.self) private var model
    @State private var reloadToken = 0

    var body: some View {
        VStack(spacing: 0) {
            CentreWareView(host: model.host, reloadToken: reloadToken)
            Divider()
            HStack(spacing: 12) {
                Text("This is the printer's own settings interface, served from \(model.host).")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button("Open in browser") {
                    if let url = URL(string: "http://\(model.host)/") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .font(.system(size: 11))
                Button {
                    reloadToken += 1
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("Reload")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
    }
}

private struct CentreWareView: NSViewRepresentable {
    let host: String
    let reloadToken: Int

    func makeNSView(context: Context) -> WKWebView {
        let webView = WKWebView()
        webView.setValue(false, forKey: "drawsBackground")
        load(webView, context: context)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        // Reload only when the address changes or the user asks, rather than on
        // every unrelated view update.
        if context.coordinator.host != host || context.coordinator.token != reloadToken {
            load(webView, context: context)
        }
    }

    private func load(_ webView: WKWebView, context: Context) {
        context.coordinator.host = host
        context.coordinator.token = reloadToken
        guard let url = URL(string: "http://\(host)/") else { return }
        webView.load(URLRequest(url: url))
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var host: String = ""
        var token: Int = -1
    }
}
