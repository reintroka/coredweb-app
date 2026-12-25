import UIKit
import WebKit
import Capacitor
import GoogleMobileAds

/// 본문 네이티브 광고 카드(아이폰) — 안드로이드 InlineAdPlugin과 같은 이름·같은 메서드. 2026-12-26.
/// 명리마스터·코어디웹·코어디랩 세 앱이 같은 파일을 쓴다(고치면 세 앱 모두 고칠 것).
///
/// 사이트가 비워 둔 칸의 좌표(CSS px)를 보내면 그 자리에 광고 카드를 올린다. 카드는 웹뷰의 스크롤 화면 안에 붙어서
/// 스크롤을 그대로 따라가고, 상단바 아래(clipTop)~하단 탭 위(clipBottom) 밖은 잘라낸다.
/// 새 페이지가 열리면 전부 치운다. 시험 빌드(DEBUG)는 항상 구글 시험 광고.
@objc(InlineAdPlugin)
class InlineAdPlugin: CAPPlugin, CAPBridgedPlugin, NativeAdLoaderDelegate {
    let identifier = "InlineAdPlugin"
    let jsName = "InlineAd"
    let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "prepare", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "show", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "update", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "hide", returnType: CAPPluginReturnPromise)
    ]

    private static let testUnit = "ca-app-pub-3940256099942544/3986624511"
    /// 칸 이름을 안 보내는 사이트(명리마스터)는 칸이 하나뿐이다
    private static let defaultSlot = "s"

    /// 칸 하나
    private final class Slot {
        let ad: NativeAd
        var holder: InlineAdHolder?
        var rect = CGRect.zero
        var hidden = false
        init(ad: NativeAd) { self.ad = ad }
    }

    private struct Pending {
        let loader: AdLoader
        let call: CAPPluginCall
        let slot: String
    }

    private var slots: [String: Slot] = [:]
    private var pending: [ObjectIdentifier: Pending] = [:]
    private var adsStarted = false
    private var clipTop: CGFloat = 0
    private var clipBottom: CGFloat = 0
    private var offsetObserver: NSKeyValueObservation?
    private var loadingObserver: NSKeyValueObservation?

    override func load() {
        // 추적 동의 창을 띄우지 않으므로 맞춤형 광고와 앱 자체 식별자를 끈다(앱스토어에 "추적 안 함"으로 신고, 2026-12-26 사장님 결정).
        // 앱 전체 설정이라 보상형 광고에도 적용된다.
        MobileAds.shared.requestConfiguration.publisherPrivacyPersonalizationState = .disabled
        MobileAds.shared.requestConfiguration.setPublisherFirstPartyIDEnabled(false)
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let web = self.bridge?.webView else { return }
            self.loadingObserver = web.observe(\.isLoading, options: [.old, .new]) { [weak self] _, change in
                guard change.oldValue == false, change.newValue == true else { return }
                self?.clearAll()
            }
        }
    }

    // MARK: - 사이트가 부르는 메서드

    /// {adUnitId, slot} — 그 칸의 광고를 받는다. {loaded:true}면 사이트가 칸을 펼치고 show()를 부른다.
    @objc func prepare(_ call: CAPPluginCall) {
        #if DEBUG
        let unit = Self.testUnit
        #else
        let unit = call.getString("adUnitId") ?? ""
        #endif
        let id = call.getString("slot") ?? Self.defaultSlot
        guard !unit.isEmpty else {
            call.reject("NO_AD_UNIT")
            return
        }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if self.slots[id] != nil {
                call.resolve(["loaded": true, "error": ""])
                return
            }
            if !self.adsStarted {
                self.adsStarted = true
                MobileAds.shared.start { _ in }
            }
            let loader = AdLoader(
                adUnitID: unit,
                rootViewController: self.bridge?.viewController,
                adTypes: [.native],
                options: nil
            )
            self.pending[ObjectIdentifier(loader)] = Pending(loader: loader, call: call, slot: id)
            loader.delegate = self
            loader.load(GoogleMobileAds.Request())
        }
    }

    /// {slot, rect, hidden, clipTop, clipBottom, adBadge} — 칸 위에 광고 카드를 올린다.
    @objc func show(_ call: CAPPluginCall) {
        let id = call.getString("slot") ?? Self.defaultSlot
        let badge = call.getString("adBadge") ?? "광고"
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let slot = self.slots[id], let web = self.bridge?.webView else {
                call.reject("NO_AD")
                return
            }
            self.readCommon(call)
            Self.read(call.getObject("rect"), hidden: call.getBool("hidden"), into: slot)
            if slot.holder == nil {
                let holder = InlineAdHolder(card: InlineAdCard(ad: slot.ad, badge: badge, size: slot.rect.size), web: web)
                web.scrollView.addSubview(holder)
                slot.holder = holder
                self.watchScroll(web)
            }
            self.repositionAll()
            call.resolve()
        }
    }

    /// {slots:[{slot, rect, hidden}], clipTop, clipBottom} 또는 칸이 하나면 {rect, hidden, clipTop, clipBottom}
    @objc func update(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.readCommon(call)
            if let list = call.getArray("slots") {
                for case let item as JSObject in list {
                    guard let slot = self.slots[item["slot"] as? String ?? Self.defaultSlot] else { continue }
                    Self.read(item["rect"] as? JSObject, hidden: item["hidden"] as? Bool, into: slot)
                }
            } else if let slot = self.slots[call.getString("slot") ?? Self.defaultSlot] {
                Self.read(call.getObject("rect"), hidden: call.getBool("hidden"), into: slot)
            }
            self.repositionAll()
            call.resolve()
        }
    }

    /// {slot}이면 그 칸만, 없으면 전부 치운다(광고도 버린다).
    @objc func hide(_ call: CAPPluginCall) {
        let id = call.getString("slot")
        DispatchQueue.main.async { [weak self] in
            if let id = id {
                self?.remove(id)
            } else {
                self?.clearAll()
            }
            call.resolve()
        }
    }

    // MARK: - 광고 받기

    func adLoader(_ adLoader: AdLoader, didReceive nativeAd: NativeAd) {
        guard let request = pending.removeValue(forKey: ObjectIdentifier(adLoader)) else { return }
        remove(request.slot)
        nativeAd.rootViewController = bridge?.viewController
        slots[request.slot] = Slot(ad: nativeAd)
        request.call.resolve(["loaded": true, "error": ""])
    }

    func adLoader(_ adLoader: AdLoader, didFailToReceiveAdWithError error: Error) {
        guard let request = pending.removeValue(forKey: ObjectIdentifier(adLoader)) else { return }
        request.call.resolve(["loaded": false, "error": error.localizedDescription])
    }

    // MARK: - 자리 맞추기

    private static func number(_ value: Any?) -> CGFloat? {
        (value as? NSNumber).map { CGFloat($0.doubleValue) }
    }

    private static func read(_ rect: JSObject?, hidden: Bool?, into slot: Slot) {
        if let rect = rect {
            slot.rect = CGRect(
                x: number(rect["x"]) ?? slot.rect.minX,
                y: number(rect["y"]) ?? slot.rect.minY,
                width: number(rect["width"]) ?? slot.rect.width,
                height: number(rect["height"]) ?? slot.rect.height
            )
        }
        if let hidden = hidden { slot.hidden = hidden }
    }

    private func readCommon(_ call: CAPPluginCall) {
        if let top = call.getDouble("clipTop") { clipTop = CGFloat(top) }
        if let bottom = call.getDouble("clipBottom") { clipBottom = CGFloat(bottom) }
    }

    private func watchScroll(_ web: WKWebView) {
        guard offsetObserver == nil else { return }
        offsetObserver = web.scrollView.observe(\.contentOffset) { [weak self] _, _ in
            self?.repositionAll()
        }
    }

    private func repositionAll() {
        guard let scroll = bridge?.webView?.scrollView else { return }
        let zoom = scroll.zoomScale
        let screenTop = scroll.contentOffset.y + scroll.adjustedContentInset.top
        let visibleTop = screenTop + clipTop * zoom
        let visibleBottom = clipBottom > 0 ? screenTop + clipBottom * zoom : scroll.contentOffset.y + scroll.bounds.height
        for slot in slots.values {
            guard let holder = slot.holder else { continue }
            let full = CGRect(
                x: slot.rect.minX * zoom,
                y: slot.rect.minY * zoom,
                width: slot.rect.width * zoom,
                height: slot.rect.height * zoom
            )
            let top = max(full.minY, visibleTop)
            let bottom = min(full.maxY, visibleBottom)
            guard !slot.hidden, full.width > 0, bottom - top >= 1 else {
                holder.isHidden = true
                continue
            }
            holder.frame = CGRect(x: full.minX, y: top, width: full.width, height: bottom - top)
            holder.card.frame = CGRect(x: 0, y: full.minY - top, width: full.width, height: full.height)
            holder.isHidden = false
        }
    }

    // MARK: - 치우기

    private func remove(_ id: String) {
        guard let slot = slots.removeValue(forKey: id) else { return }
        slot.holder?.card.nativeAd = nil
        slot.holder?.removeFromSuperview()
        if slots.isEmpty { offsetObserver = nil }
    }

    private func clearAll() {
        pending.removeAll()
        for id in Array(slots.keys) { remove(id) }
    }
}

/// 보이는 부분만큼의 틀. 잘린 부분은 터치도 받지 않는다.
/// 페이지 전체가 스크롤되는 사이트는 웹뷰가 광고 위 스크롤을 그대로 처리하고, 본문 상자만 스크롤되는 사이트(코어디랩)는
/// 광고 위에서 끈 만큼 그 상자를 직접 움직인다.
final class InlineAdHolder: UIView, UIGestureRecognizerDelegate {
    let card: InlineAdCard
    private weak var web: WKWebView?
    private weak var inner: UIScrollView?
    private var startOffset: CGFloat = 0
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(onPan(_:)))

    init(card: InlineAdCard, web: WKWebView) {
        self.card = card
        self.web = web
        super.init(frame: .zero)
        clipsToBounds = true
        addSubview(card)
        pan.delegate = self
        addGestureRecognizer(pan)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === pan else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        guard let outer = web?.scrollView, outer.contentSize.height <= outer.bounds.height + 1 else { return false }
        let velocity = pan.velocity(in: self)
        guard abs(velocity.y) > abs(velocity.x) else { return false }
        inner = innerScroll(in: outer, at: convert(CGPoint(x: bounds.midX, y: bounds.midY), to: nil))
        return inner != nil
    }

    /// 광고 뒤에 있는, 실제로 위아래로 움직일 수 있는 본문 상자
    private func innerScroll(in root: UIView, at windowPoint: CGPoint) -> UIScrollView? {
        for view in root.subviews.reversed() where view !== self && !view.isHidden && !(view is InlineAdHolder) {
            if let found = innerScroll(in: view, at: windowPoint) { return found }
            if let scroll = view as? UIScrollView,
               scroll.contentSize.height > scroll.bounds.height + 1,
               scroll.bounds.contains(scroll.convert(windowPoint, from: nil)) {
                return scroll
            }
        }
        return nil
    }

    @objc private func onPan(_ gesture: UIPanGestureRecognizer) {
        guard let scroll = inner else { return }
        let lowest = -scroll.adjustedContentInset.top
        let highest = max(lowest, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
        func clamp(_ y: CGFloat) -> CGPoint { CGPoint(x: scroll.contentOffset.x, y: min(max(y, lowest), highest)) }
        // 카드가 스크롤을 따라 움직이므로 창 기준으로 잰다
        let moved = gesture.translation(in: window).y
        switch gesture.state {
        case .began:
            startOffset = scroll.contentOffset.y
        case .changed:
            scroll.setContentOffset(clamp(startOffset - moved), animated: false)
        case .ended:
            let glide = gesture.velocity(in: window).y * 0.25
            if abs(glide) > 20 { scroll.setContentOffset(clamp(scroll.contentOffset.y - glide), animated: true) }
        default:
            break
        }
    }
}

/// 광고 카드(높이 144): [왼쪽] 그림 120×120(구글 최소 크기) / [오른쪽] [광고] 표시 · 제목 2줄 · 광고주 · 행동 버튼.
/// AdChoices 아이콘은 SDK가 오른쪽 위에 붙인다 — 가려지지 않게 카드를 모서리로 잘라내지 않는다.
final class InlineAdCard: NativeAdView {
    private static let gold = UIColor(red: 232 / 255, green: 194 / 255, blue: 122 / 255, alpha: 1)
    private static let goldLine = UIColor(red: 201 / 255, green: 164 / 255, blue: 106 / 255, alpha: 0.35)

    private let background = CAGradientLayer()
    private let media = MediaView()
    private let badgeLabel = UILabel()
    private let headlineLabel = UILabel()
    private let advertiserLabel = UILabel()
    private let actionLabel = UILabel()

    init(ad: NativeAd, badge: String, size: CGSize) {
        super.init(frame: CGRect(origin: .zero, size: size))

        background.colors = [
            UIColor(red: 28 / 255, green: 24 / 255, blue: 20 / 255, alpha: 1).cgColor,
            UIColor(red: 15 / 255, green: 13 / 255, blue: 11 / 255, alpha: 1).cgColor
        ]
        background.startPoint = .zero
        background.endPoint = CGPoint(x: 1, y: 1)
        background.cornerRadius = 18
        background.borderWidth = 1
        background.borderColor = Self.goldLine.cgColor
        layer.insertSublayer(background, at: 0)

        media.contentMode = .scaleAspectFit
        media.backgroundColor = UIColor(red: 11 / 255, green: 10 / 255, blue: 13 / 255, alpha: 1)
        media.layer.cornerRadius = 12
        media.clipsToBounds = true

        badgeLabel.text = badge
        badgeLabel.font = .boldSystemFont(ofSize: 11)
        badgeLabel.textColor = UIColor(red: 26 / 255, green: 20 / 255, blue: 12 / 255, alpha: 1)
        badgeLabel.backgroundColor = Self.gold
        badgeLabel.textAlignment = .center
        badgeLabel.layer.cornerRadius = 4
        badgeLabel.clipsToBounds = true

        headlineLabel.text = ad.headline
        headlineLabel.font = .boldSystemFont(ofSize: 14)
        headlineLabel.textColor = UIColor(red: 243 / 255, green: 237 / 255, blue: 226 / 255, alpha: 1)
        headlineLabel.numberOfLines = 2

        advertiserLabel.text = ad.advertiser
        advertiserLabel.font = .systemFont(ofSize: 12)
        advertiserLabel.textColor = UIColor(red: 154 / 255, green: 146 / 255, blue: 132 / 255, alpha: 1)
        advertiserLabel.isHidden = ad.advertiser == nil

        actionLabel.text = ad.callToAction
        actionLabel.font = .boldSystemFont(ofSize: 12)
        actionLabel.textColor = Self.gold
        actionLabel.textAlignment = .center
        actionLabel.backgroundColor = UIColor(red: 201 / 255, green: 164 / 255, blue: 106 / 255, alpha: 0.08)
        actionLabel.layer.cornerRadius = 10
        actionLabel.layer.borderWidth = 1
        actionLabel.layer.borderColor = Self.gold.cgColor
        actionLabel.clipsToBounds = true
        actionLabel.isHidden = ad.callToAction == nil

        [media, badgeLabel, headlineLabel, advertiserLabel, actionLabel].forEach(addSubview)

        mediaView = media
        headlineView = headlineLabel
        if !advertiserLabel.isHidden { advertiserView = advertiserLabel }
        if !actionLabel.isHidden { callToActionView = actionLabel }
        media.mediaContent = ad.mediaContent
        // 광고를 붙이는 순간 SDK가 자리와 크기를 검사하므로 먼저 배치를 끝낸다
        setNeedsLayout()
        layoutIfNeeded()
        nativeAd = ad
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        background.frame = bounds
        CATransaction.commit()

        media.frame = CGRect(x: 12, y: 12, width: 120, height: 120)
        let left: CGFloat = 144
        let width = max(0, bounds.width - left - 12)
        let badgeWidth = min(badgeLabel.intrinsicContentSize.width + 12, max(0, width - 24)) // 오른쪽 위 AdChoices 자리
        badgeLabel.frame = CGRect(x: left, y: 12, width: badgeWidth, height: 17)
        let headlineHeight = min(headlineLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height, 36)
        headlineLabel.frame = CGRect(x: left, y: 35, width: width, height: headlineHeight)
        advertiserLabel.frame = CGRect(x: left, y: headlineLabel.frame.maxY + 2, width: width, height: 16)
        let actionWidth = min(actionLabel.intrinsicContentSize.width + 28, width)
        actionLabel.frame = CGRect(x: left + width - actionWidth, y: 100, width: actionWidth, height: 32)
    }
}
