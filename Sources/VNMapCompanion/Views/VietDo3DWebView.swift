import SwiftUI
import WebKit

/// Lớp hiển thị Bản đồ 3D Bản sắc Việt & Vệ tinh Copernicus 2026 siêu nét chạy trên nền WebGL Cloud Run
/// Tự động cấp quyền định vị GPS (Geolocation API), hỗ trợ cử chỉ xoay/nghiêng 3D mượt mà và nạp PWA offline.
public struct VietDo3DWebView: UIViewRepresentable {
    public let url: URL
    @Binding public var isLoading: Bool
    @Binding public var loadFailed: Bool
    public var reloadTrigger: Int

    public init(
        url: URL = URL(string: "https://vietdo-map.cloud.run?app=ios")!,
        isLoading: Binding<Bool> = .constant(false),
        loadFailed: Binding<Bool> = .constant(false),
        reloadTrigger: Int = 0
    ) {
        self.url = url
        self._isLoading = isLoading
        self._loadFailed = loadFailed
        self.reloadTrigger = reloadTrigger
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    public func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []

        // Cấu hình Web Preferences & JavaScript
        let preferences = WKWebpagePreferences()
        preferences.allowsContentJavaScript = true
        configuration.defaultWebpagePreferences = preferences

        // Tiêm mã báo hiệu cho Web PWA biết đang chạy trong ứng dụng iPhone native
        let nativeScript = WKUserScript(
            source: "window.__VIETDO_NATIVE_APP__ = true;",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        configuration.userContentController.addUserScript(nativeScript)

        // Bật lưu trữ cache WebKit cho PWA Service Worker & PMTiles
        let websiteDataStore = WKWebsiteDataStore.default()
        configuration.websiteDataStore = websiteDataStore

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 VietDoNative/8.2.3"
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.08, green: 0.10, blue: 0.14, alpha: 1.0)
        webView.scrollView.backgroundColor = webView.backgroundColor
        webView.scrollView.bounces = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = false

        context.coordinator.targetWebView = webView

        var request = URLRequest(url: url)
        request.cachePolicy = .useProtocolCachePolicy
        request.timeoutInterval = 25.0
        webView.load(request)

        return webView
    }

    public func updateUIView(_ uiView: WKWebView, context: Context) {
        // Kiểm tra nếu cần reload khi reloadTrigger thay đổi
        if context.coordinator.lastReloadTrigger != reloadTrigger {
            context.coordinator.lastReloadTrigger = reloadTrigger
            uiView.reload()
        }
    }

    public class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: VietDo3DWebView
        weak var targetWebView: WKWebView?
        var lastReloadTrigger: Int = 0

        init(_ parent: VietDo3DWebView) {
            self.parent = parent
            self.lastReloadTrigger = parent.reloadTrigger
        }

        // MARK: - WKNavigationDelegate

        public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.parent.isLoading = true
                self.parent.loadFailed = false
            }
        }

        public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.parent.isLoading = false
                self.parent.loadFailed = false
            }
        }

        public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async {
                self.parent.isLoading = false
                if (error as NSError).code != NSURLErrorCancelled {
                    self.parent.loadFailed = true
                }
            }
        }

        public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async {
                self.parent.isLoading = false
                if (error as NSError).code != NSURLErrorCancelled {
                    self.parent.loadFailed = true
                }
            }
        }

        // MARK: - WKUIDelegate (Tự động cấp quyền định vị GPS cho WebGL Map)

        public func webView(
            _ webView: WKWebView,
            requestGeolocationPermissionFor origin: WKSecurityOrigin,
            initiatedByFrame frame: WKFrameInfo,
            decisionHandler: @escaping (WKPermissionDecision) -> Void
        ) {
            // Tự động cấp quyền truy cập GPS cho ứng dụng bản đồ nội bộ Cloud Run
            decisionHandler(.grant)
        }

        public func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            // Nếu bấm link ngoài có target="_blank", nạp trực tiếp trong cùng webview
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
            return nil
        }
    }
}
