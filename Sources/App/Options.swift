// Options.swift: 실행 옵션(args)과 알림을 받을 대상 앱

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

// MARK: - 설정

struct TargetApp {
    let names: [String]      // 배너 설명 맨 앞에 오는 앱 이름
    let bundleID: String
}

let args = CommandLine.arguments

/// 같은 옵션을 여러 번 줄 수 있다. 예: --target "스크립트 편집기"
func optionValues(_ name: String) -> [String] {
    args.indices.compactMap { i in args[i] == name && i + 1 < args.count ? args[i + 1] : nil }
}

/// 테스트용: --target <앱 이름>으로 대상 앱을 더 넣을 수 있다.
let targets = [
    TargetApp(names: ["카카오톡", "KakaoTalk"], bundleID: "com.kakao.KakaoTalkMac"),   // 번역 안 함: 앱 이름 맞추기
    TargetApp(names: ["Discord", "디스코드"], bundleID: "com.hnc.Discord"),   // 번역 안 함: 앱 이름 맞추기
] + optionValues("--target").map { TargetApp(names: [$0], bundleID: "") }
  // 확인용 --target-pair "<배너의 앱 이름>=<번들 ID>": 배너와 알림 기록 양쪽에서 알아보는 대상
  + optionValues("--target-pair").compactMap { v in
      let p = v.split(separator: "=", maxSplits: 1).map(String.init)
      return p.count == 2 ? TargetApp(names: [p[0]], bundleID: p[1]) : nil
  }
  + optionValues("--target-bundle").map { id in
      let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
          .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id
      return TargetApp(names: [name], bundleID: id)
  }

let axMode = !args.contains("--db")


/// 노치에 음악을 보여 줄 앱(번들 ID). 다른 앱(Chrome 영상 등)이 재생 중이면 음악 표시를 하지 않는다.
// 음악을 보여 줄 앱은 설정(음악 탭)에서 고른다: MusicSource(Settings/SettingOptions.swift)

let ncBundleID = "com.apple.notificationcenterui"
let demoMode = args.contains("--demo")
let dismissOriginal = !args.contains("--no-dismiss")

// MARK: - 실행 옵션 모음

/// 앱 코드가 읽는 실행 옵션(개발, 확인, 진단용). 앱 코드는 args를 직접 보지 않고 여기서만 읽는다
/// (자체 점검의 정적 규칙이 Sources/App/Options.swift와 Dev/ 밖에서 args를 직접 읽는 곳을 찾는다).
/// 새 옵션은 여기에 한 줄을 넣는다. 켜고 끄는 옵션은 Bool, 값을 받는 옵션은 준 값 목록([String])이다.
enum LaunchOptions {
    static let closeBanner = args.contains("--close-banner")
    static let demoExpand = args.contains("--demo-expand")
    /// 재생 막대에 마우스를 1초마다 올렸다 뺀 것처럼 바꾼다
    static let demoHoverBar = args.contains("--demo-hover-bar")
    static let demoHoverControls = args.contains("--demo-hover-controls")
    static let demoHoverRows = args.contains("--demo-hover-rows")
    static let fakeNoNotch = args.contains("--fake-no-notch")
    static let keepFocusHud = args.contains("--keep-focus-hud")
    static let logToFile = args.contains("--log")
    static let moveYes = args.contains("--move-yes")
    static let noBannerRead = args.contains("--no-banner-read")
    static let noEmoji = args.contains("--no-emoji")
    static let noFocusHud = args.contains("--no-focus-hud")
    static let noHud = args.contains("--no-hud")
    static let noInputHud = args.contains("--no-input-hud")
    static let noMove = args.contains("--no-move")
    static let noMusic = args.contains("--no-music")
    static let noVoice = args.contains("--no-voice")
    static let noWave = args.contains("--no-wave")
    static let openNcTest = args.contains("--open-nc-test")
    static let openSettings = args.contains("--open-settings")
    static let traceDb = args.contains("--trace-db")
    static let traceEmojiScroll = args.contains("--trace-emoji-scroll")
    static let traceFocusHud = args.contains("--trace-focus-hud")
    static let traceNc = args.contains("--trace-nc")
    static let traceWave = args.contains("--trace-wave")
    static let updateNow = args.contains("--update-now")
    static let voiceCycle = args.contains("--voice-cycle")
    static let dismissMethod = optionValues("--dismiss-method")
    /// 점검용 --demo-slot <0~3>: 동시에 띄운 데모 창들이 겹치지 않게 놓는 자리(왼쪽 위, 오른쪽 위, 왼쪽 아래, 오른쪽 아래)
    static let demoSlot = optionValues("--demo-slot").first.flatMap(Int.init)
    /// 점검용: 파형과 재생 위치를 멈춰 둔다(찍을 때마다 달라지지 않아, 변경 전후 그림을 픽셀까지 견줄 수 있다)
    /// 데모의 알림을 살짝 펼쳐 띄운다
    static let notiPeek = args.contains("--noti-peek")
    /// 확인용 --calc-snap <화면 그림>: 그 그림으로 계산기를 띄워 단계마다 --snap 폴더에 찍고 끝낸다(화면 녹화 권한 없이)
    static let calcSnap = optionValues("--calc-snap")
    /// 확인용 --capture-snap <window|area|screen>,<창 번호>[,other]: 그 창이 있는 화면(other는 다른 화면에서 시작해 그 화면으로 넘어감)에서 스크롤 캡처를 끝까지 해 보고 단계마다 --snap 폴더에 찍는다(클립보드에는 넣지 않음)
    static let captureSnap = optionValues("--capture-snap")
    static let demoStill = args.contains("--demo-still")
    static let displayMode = optionValues("--display-mode")
    static let emojiTab = optionValues("--emoji-tab")
    static let fakeMenubar = optionValues("--fake-menubar")
    /// 확인용: 아일랜드가 쓸 수 있는 자리(화면 가운데에서 왼쪽,오른쪽 pt)
    static let fakeBarRoom: BarRoom? = {
        let v = (optionValues("--fake-bar-room").first ?? "").split(separator: ",").compactMap { Double($0) }
        return v.count == 2 ? BarRoom(left: v[0], right: v[1]) : nil
    }()
    static let islandCapsulePad = optionValues("--island-capsule-pad")
    static let islandIdle = optionValues("--island-idle")
    static let islandClock = optionValues("--island-clock")   // 확인용: 빈 알약 시계 h24, h12(설정보다 우선)
    static let moveTo = optionValues("--move-to")
    static let settingsHeight = optionValues("--settings-height")
    static let settingsNotiNav = args.contains("--settings-noti-nav")
    static let settingsNotiApp = optionValues("--settings-noti-app")
    static let settingsPlaying = optionValues("--settings-playing")   // 지금 재생 중 탭의 음악(music), 웹(web), 통화(call)
    /// 확인용: 설정 창을 열 때 업데이트 내역도 연다
    static let settingsHistory = args.contains("--settings-history")
    static let settingsSnap = optionValues("--settings-snap")
    static let slow = optionValues("--slow")
    static let snapTop = optionValues("--snap-top")
    static let updateFeed = optionValues("--update-feed")
    static let waveStyle = optionValues("--wave-style")
}
