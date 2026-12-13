import Foundation
import UIKit
import Capacitor
import Photos
import UserNotifications

/// 코어디웹 아이폰 앱 네이티브 기능(2026-12-14). 사이트의 /ios-app.js가 부른다(Capacitor.nativePromise('CoreDNative', …)).
/// - saveImage: 그림관 배경화면을 사진 앱에 바로 저장(사진 '추가' 권한만 요청)
/// - getDaily / setDaily: 매일 아침 '오늘의 운세' 기기 안 알림 켜기·끄기(서버·푸시 없음)
@objc(CoreDNativePlugin)
public class CoreDNativePlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "CoreDNativePlugin"
    public let jsName = "CoreDNative"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "saveImage", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getDaily", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setDaily", returnType: CAPPluginReturnPromise)
    ]

    static let dailyId = "coredweb.daily.fortune"

    static func isOurs(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host else { return false }
        return host == "coredweb.com" || host.hasSuffix(".coredweb.com")
    }

    @objc func saveImage(_ call: CAPPluginCall) {
        guard let s = call.getString("url"), let url = URL(string: s), Self.isOurs(url) else {
            call.reject("bad url"); return
        }
        let save: () -> Void = {
            URLSession.shared.dataTask(with: url) { data, resp, _ in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                guard let data = data, code < 400, UIImage(data: data) != nil else {
                    call.reject("download failed"); return
                }
                PHPhotoLibrary.shared().performChanges({
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
                }) { ok, err in
                    if ok { call.resolve(["saved": true]) } else { call.reject(err?.localizedDescription ?? "save failed") }
                }
            }.resume()
        }
        switch PHPhotoLibrary.authorizationStatus(for: .addOnly) {
        case .authorized, .limited:
            save()
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { st in
                if st == .authorized || st == .limited { save() } else { call.reject("denied") }
            }
        default:
            call.reject("denied")
        }
    }

    @objc func getDaily(_ call: CAPPluginCall) {
        UNUserNotificationCenter.current().getPendingNotificationRequests { reqs in
            call.resolve(["on": reqs.contains { $0.identifier == Self.dailyId }])
        }
    }

    @objc func setDaily(_ call: CAPPluginCall) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.dailyId])
        guard call.getBool("on") ?? false else { call.resolve(["on": false]); return }
        let hour = min(max(call.getInt("hour") ?? 8, 0), 23)
        let minute = min(max(call.getInt("minute") ?? 0, 0), 59)
        var link = "https://coredweb.com/fortune/#today"
        if let s = call.getString("url"), let u = URL(string: s), Self.isOurs(u) { link = s }
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { call.resolve(["on": false]); return }
            let content = UNMutableNotificationContent()
            content.title = "오늘의 운세가 도착했어요"
            content.body = "띠별·별자리 오늘의 운세를 확인해 보세요."
            content.sound = .default
            content.userInfo = ["url": link]
            var when = DateComponents()
            when.hour = hour
            when.minute = minute
            let req = UNNotificationRequest(identifier: Self.dailyId, content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: true))
            center.add(req) { err in call.resolve(["on": err == nil]) }
        }
    }
}
