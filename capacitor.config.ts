import type { CapacitorConfig } from '@capacitor/cli';

// 코어디웹 안드로이드 앱 (2026-12-08). 코어디커머스·명리마스터 앱과 같은 구조.
// 앱은 운영 사이트의 앱 첫 화면(coredweb.com/app/, 아이콘 홈)을 띄운다. 사이트를 고치면 앱도 바로 바뀐다(스토어 재심사 불필요).
// 사이트 site.js가 사용자 에이전트의 CoreDWebApp/을 보고 '홈' 버튼을 /app/으로 바꾼다.
// coredweb.com 밖의 주소(명리마스터·크몽 등)는 Capacitor가 바깥 브라우저로 연다. 카톡 상담 intent://는 MainActivity가 처리.
const config: CapacitorConfig = {
  appId: 'com.coredweb.app',
  appName: '코어디웹',
  webDir: 'app-shell',
  appendUserAgent: 'CoreDWebApp/1.0',
  backgroundColor: '#0b0c0e',
  server: {
    url: 'https://coredweb.com/app/',
    allowNavigation: ['coredweb.com', 'www.coredweb.com'],
    errorPath: 'offline.html',
  },
  ios: {
    // 12/14 아이폰: 사이트가 "Store/appstore"를 보고 아이폰 전용 스크립트(/ios-app.js)를 붙인다(심사 기준 차이·사진 저장·운세 알림).
    appendUserAgent: 'CoreDWebApp/1.0 Store/appstore',
    // 웹뷰는 MainViewController가 상태바 아래에 둔다 — 여기서 또 여백을 주면 이중이 된다.
    contentInset: 'never',
    allowsLinkPreview: false,
  },
  android: {
    allowMixedContent: false,
    webContentsDebuggingEnabled: false,
  },
  plugins: {
    SplashScreen: {
      launchAutoHide: true,
      launchShowDuration: 0,
      launchFadeOutDuration: 0,
      backgroundColor: '#0b0c0e',
      showSpinner: false,
    },
    SystemBars: {
      insetsHandling: 'disable',
    },
  },
};

export default config;
