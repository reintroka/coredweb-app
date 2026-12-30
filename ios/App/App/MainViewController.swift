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
    private var intro: IntroView?
    private var loadWatch: NSKeyValueObservation?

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
        showIntro(on: box, web: web)
        if let url = Self.pendingURL {
            Self.pendingURL = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.webView?.load(URLRequest(url: url))
            }
        }
    }

    /// 켤 때 한 번: 시작 화면의 로고에서 이어지는 인트로를 덮었다가 첫 화면이 다 뜨면 걷는다
    private func showIntro(on box: UIView, web: WKWebView) {
        let cover = IntroView(frame: box.bounds)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        box.addSubview(cover)
        intro = cover
        loadWatch = web.observe(\.estimatedProgress, options: [.new]) { [weak self] _, change in
            guard (change.newValue ?? 0) >= 1 else { return }
            DispatchQueue.main.async { self?.hideIntro() }
        }
        // 인터넷이 느릴 때: 6초 뒤부터는 글자가 보이기 시작하면 걷고, 끊겨도 20초 넘게는 가리지 않는다
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.hideIntroWhenReady() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.hideIntro() }
    }

    private func hideIntroWhenReady() {
        guard intro != nil, let web = webView else { return }
        web.evaluateJavaScript("document.readyState !== 'loading' && !!document.body && document.body.innerText.trim().length > 0") { [weak self] ready, _ in
            if (ready as? Bool) == true {
                self?.hideIntro()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.hideIntroWhenReady() }
            }
        }
    }

    private func hideIntro() {
        loadWatch = nil
        guard let cover = intro else { return }
        intro = nil
        cover.dismiss()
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

/// 모션 인트로(안드로이드 IntroView와 같은 모양): 로고 뒤로 빛이 번지고, 선이 그어지고, 소개 한 줄이 올라온다.
final class IntroView: UIView {
    private static let minShow: TimeInterval = 2.2
    private let logo = UIImageView(image: UIImage(named: "Splash"))
    private let tagline = UIImageView(image: UIImage(named: "IntroTag"))
    private let halo = CAGradientLayer()
    private let line = CAGradientLayer()
    private var startedAt: Date?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 11 / 255, green: 12 / 255, blue: 14 / 255, alpha: 1)
        clipsToBounds = true
        accessibilityElementsHidden = true
        logo.contentMode = .scaleAspectFill
        addSubview(logo)
        let gold = UIColor(red: 242 / 255, green: 169 / 255, blue: 59 / 255, alpha: 1)
        halo.type = .radial
        halo.colors = [gold.withAlphaComponent(0.16).cgColor, gold.withAlphaComponent(0).cgColor]
        halo.startPoint = CGPoint(x: 0.5, y: 0.5)
        halo.endPoint = CGPoint(x: 1, y: 1)
        halo.opacity = 0
        layer.addSublayer(halo)
        line.colors = [gold.withAlphaComponent(0).cgColor, gold.cgColor, gold.withAlphaComponent(0).cgColor]
        line.startPoint = CGPoint(x: 0, y: 0.5)
        line.endPoint = CGPoint(x: 1, y: 0.5)
        line.opacity = 0
        layer.addSublayer(line)
        tagline.contentMode = .scaleAspectFit
        tagline.alpha = 0
        addSubview(tagline)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        logo.frame = bounds
        // 시작 화면 그림(2732px 정사각형, 화면을 꽉 채움) 안의 로고 아래쪽 끝에 맞춘다
        let long = max(bounds.width, bounds.height), unit = long / 2732
        let below = bounds.midY + 182 * unit
        let side = long * 0.5
        halo.frame = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        line.frame = CGRect(x: bounds.midX - 34, y: below + 26, width: 68, height: 1)
        let center = CGPoint(x: bounds.midX, y: below + 52)
        tagline.bounds = CGRect(x: 0, y: 0, width: 200, height: 40)
        tagline.center = center
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, startedAt == nil else { return }
        startedAt = Date()
        layoutIfNeeded()
        fade(halo, after: 0.1, for: 1.2)
        fade(line, after: 0.55, for: 0.6)
        if !UIAccessibility.isReduceMotionEnabled {
            let grow = CABasicAnimation(keyPath: "transform.scale.x")
            grow.fromValue = 0
            grow.toValue = 1
            grow.beginTime = CACurrentMediaTime() + 0.55
            grow.duration = 0.6
            grow.fillMode = .backwards
            grow.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            line.add(grow, forKey: "grow")
            tagline.transform = CGAffineTransform(translationX: 0, y: 8)
        }
        UIView.animate(withDuration: 0.7, delay: 0.85, options: [.curveEaseOut]) {
            self.tagline.alpha = 1
            self.tagline.transform = .identity
        }
    }

    private func fade(_ target: CALayer, after delay: TimeInterval, for duration: TimeInterval) {
        let show = CABasicAnimation(keyPath: "opacity")
        show.fromValue = 0
        show.toValue = 1
        show.beginTime = CACurrentMediaTime() + delay
        show.duration = duration
        show.fillMode = .backwards
        show.timingFunction = CAMediaTimingFunction(name: .easeOut)
        target.opacity = 1
        target.add(show, forKey: "fade")
    }

    func dismiss() {
        let shown = startedAt.map { Date().timeIntervalSince($0) } ?? 0
        UIView.animate(withDuration: 0.5, delay: max(0.3, Self.minShow - shown), options: [.curveEaseOut]) {
            self.alpha = 0
            if !UIAccessibility.isReduceMotionEnabled {
                self.transform = CGAffineTransform(scaleX: 1.04, y: 1.04)
            }
        } completion: { _ in self.removeFromSuperview() }
    }
}
