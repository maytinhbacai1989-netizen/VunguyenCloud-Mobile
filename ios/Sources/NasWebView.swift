import SwiftUI
import WebKit

struct NasWebView: UIViewRepresentable {
    let urlString: String
    let audioEngine: NativeAudioEngine
    let onAuthUpdate: (String, String, String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(audioEngine: audioEngine, onAuthUpdate: onAuthUpdate)
    }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.websiteDataStore = .default()
        cfg.userContentController.add(context.coordinator, name: "vunguyenNative")

        let webView = WKWebView(frame: .zero, configuration: cfg)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.bounces = true
        webView.isOpaque = false
        webView.backgroundColor = UIColor.systemBackground

        let refresh = UIRefreshControl()
        refresh.addTarget(context.coordinator, action: #selector(Coordinator.handleRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        context.coordinator.webView = webView
        context.coordinator.bindAudioCallbacks()

        if let url = URL(string: urlString) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if let target = URL(string: urlString),
           uiView.url?.host != target.host {
            uiView.load(URLRequest(url: target))
        }
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        weak var webView: WKWebView?
        let audioEngine: NativeAudioEngine
        let onAuthUpdate: (String, String, String) -> Void

        init(audioEngine: NativeAudioEngine, onAuthUpdate: @escaping (String, String, String) -> Void) {
            self.audioEngine = audioEngine
            self.onAuthUpdate = onAuthUpdate
        }

        func bindAudioCallbacks() {
            Task { @MainActor in
                audioEngine.onStateUpdate = { [weak self] playing, cur, dur in
                    let js = "window.__vunguyenNativeAudioState && window.__vunguyenNativeAudioState({playing:\(playing ? "true" : "false"),currentTime:\(cur),duration:\(dur)});"
                    self?.webView?.evaluateJavaScript(js, completionHandler: nil)
                }
                audioEngine.onCommand = { [weak self] cmd in
                    let js = "window.__vunguyenNativeCmd && window.__vunguyenNativeCmd('\(cmd)');"
                    self?.webView?.evaluateJavaScript(js, completionHandler: nil)
                }
            }
        }

        @objc func handleRefresh(_ sender: UIRefreshControl) {
            webView?.reload()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                sender.endRefreshing()
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "vunguyenNative",
                  let dict = message.body as? [String: Any],
                  let action = dict["action"] as? String else { return }

            Task { @MainActor in
                switch action {
                case "auth":
                    let token = dict["token"] as? String ?? ""
                    let username = dict["username"] as? String ?? ""
                    let baseUrl = dict["baseUrl"] as? String ?? "https://nas.vustudio.ap.vn"
                    onAuthUpdate(token, username, baseUrl)
                case "logout":
                    onAuthUpdate("", "", "https://nas.vustudio.ap.vn")
                    audioEngine.stop()
                case "audio_play":
                    audioEngine.play(
                        urlString: dict["url"] as? String ?? "",
                        title: dict["title"] as? String ?? "VunguyenCloud Music",
                        artist: dict["artist"] as? String ?? "VunguyenCloud",
                        album: dict["album"] as? String ?? "Lossless",
                        coverUrl: dict["coverUrl"] as? String,
                        seekSec: dict["seekSec"] as? Double ?? 0
                    )
                case "audio_pause":
                    audioEngine.pause()
                case "audio_resume":
                    audioEngine.resume()
                case "audio_seek":
                    audioEngine.seek(to: dict["sec"] as? Double ?? 0)
                case "audio_stop":
                    audioEngine.stop()
                default:
                    break
                }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
