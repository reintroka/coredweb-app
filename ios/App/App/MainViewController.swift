import UIKit
import WebKit
import Capacitor

/// 코어디웹 아이폰 앱 본체(2026-12-14). 운영 사이트의 앱 첫 화면(coredweb.com/app/)을 띄우고
/// 네이티브 기능 플러그인(CoreDNative)·옆으로 밀어 뒤로가기·당겨서 새로고침·알림에서 바로 열기를 붙인다.
class MainViewController: CAPBridgeViewController {

    static weak var shared: MainViewController?
    /// 앱이 꺼져 있을 때 알림을 눌러 들어오면, 첫 화면이 뜬 뒤 이 주소로 간다
    static var pendingURL: URL?

    private let refresher = UIRefreshControl()

    override func capacitorDidLoad() {
        super.capacitorDidLoad()
        bridge?.registerPluginInstance(InlineAdPlugin())
        Self.shared = self
        bridge?.registerPluginInstance(CoreDNativePlugin())
        let night = UIColor(red: 11 / 255, green: 12 / 255, blue: 14 / 255, alpha: 1)
        view.backgroundColor = night
        guard let web = webView else { return }
        // 사이트가 상단 안전 영역(노치·상태바)을 처리하지 않는 쪽이 많다 → 안드로이드처럼 웹뷰를 상태바 아래에 둔다.
        // 아래쪽은 사이트가 env(safe-area-inset-bottom)으로 처리하므로 화면 끝까지 둔다.
        // (loadView는 final이라 여기서 웹뷰를 바탕 화면 안으로 옮긴다)
        let box = UIView(frame: web.frame)
        box.backgroundColor = night
        web.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(web)
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: box.safeAreaLayoutGuide.topAnchor),
            web.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: box.bottomAnchor)
        ])
        view = box
        web.isOpaque = false
        web.backgroundColor = night
        web.scrollView.backgroundColor = night
        web.allowsBackForwardNavigationGestures = true
        refresher.tintColor = UIColor(red: 155 / 255, green: 161 / 255, blue: 168 / 255, alpha: 1)
        refresher.addTarget(self, action: #selector(pullToRefresh), for: .valueChanged)
        web.scrollView.refreshControl = refresher
        if let url = Self.pendingURL {
            Self.pendingURL = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.webView?.load(URLRequest(url: url))
            }
        }
    }

    @objc private func pullToRefresh() {
        webView?.reload()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.refresher.endRefreshing()
        }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    /// 알림을 눌렀을 때: 우리 사이트 주소만 앱 안에서 연다
    static func open(_ url: URL) {
        guard CoreDNativePlugin.isOurs(url) else { return }
        if let vc = shared, let web = vc.webView {
            web.load(URLRequest(url: url))
        } else {
            pendingURL = url
        }
    }
}
