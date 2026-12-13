# 코어디웹 앱 (Core:D Web) — iOS 빌드

운영 사이트의 앱 첫 화면(https://coredweb.com/app/)을 띄우는 Capacitor 앱입니다.
이 저장소에는 아이폰 빌드에 필요한 파일만 있습니다. 맥이 없어서 GitHub Actions의 macOS 러너로 빌드합니다.

- `ios/App/App/CoreDNative.swift` — 배경화면 사진 저장, 매일 아침 운세 알림(기기 안 알림)
- `ios/App/App/MainViewController.swift` — 웹뷰 배치, 밀어서 뒤로가기, 당겨서 새로고침, 알림에서 열기
- `.github/workflows/ios-sim.yml` — 시뮬레이터 빌드(서명 없음, 수동 실행)
- `.github/workflows/ios-release.yml` — 서명·App Store Connect(TestFlight) 업로드(수동 실행)

비밀값은 저장소에 없고 GitHub Secrets에만 있습니다.
