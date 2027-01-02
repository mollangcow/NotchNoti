// NotchNoti: 카카오톡과 디스코드의 macOS 알림을 노치 위치의 창에 띄운다.
//
// 기본 방식(배너 읽기): 두 앱의 배너를 켜 둔 채 손쉬운 사용 API로 배너를 읽는다. 읽자마자 배너가 든
//   알림 센터 창을 화면 밖으로 옮겨 가리고 '닫기' 동작으로 끝낸다. 손쉬운 사용 권한이 필요하다.
// --db 방식(알림 기록): 두 앱의 배너를 끄고(알림 센터에는 남김), macOS 알림 센터 기록
//   (~/Library/Group Containers/group.com.apple.usernoted/db2/db)에 새로 들어오는 알림을 읽는다.
//   전체 디스크 접근 권한이 필요하다. macOS가 기록을 약 5초 늦게 써서 노치에도 그만큼 늦게 뜬다.
//
// 실행 옵션
//   --db                  알림 기록 방식으로 실행한다.
//   --trace-db            (알림 기록 방식) 기록 파일이 바뀐 시각을 로그에 남긴다.
//   --dismiss-method <방법> (배너 읽기 방식, 진단) 닫는 방법 하나만 시험한다. none, close, close-late, cancel, move-window
//   --target-bundle <ID>  테스트용 대상 앱을 번들 ID로 추가한다(알림 기록 방식). 예: com.apple.ScriptEditor2
//   --target <앱 이름>    테스트용 대상 앱을 배너의 앱 이름으로 추가한다(배너 읽기 방식).
//   --probe-db            알림 기록의 구조를 로그에 적고 끝낸다(내용은 적지 않음).
//   --demo                권한 없이 가짜 알림 두 개로 노치 화면만 확인한다.
//   --snap <폴더>         데모에서 인라인 모습과 마우스를 올려 펼친 모습을 PNG로 저장한다.
//   --no-dismiss          (배너 읽기 방식) 원래 배너를 숨기지 않는다(비교용).
//   --close-banner        (배너 읽기 방식) 원래 배너에 '닫기'도 보낸다. 빨리 사라지지만 알림 센터에서도 지워진다.
//   --log <경로>          로그 파일 위치. 기본값 ~/Library/Logs/NotchNoti/notchnoti.log
// 진단, 확인용 옵션(--probe-*, --settings-snap 등)은 Diagnostics.swift, 데모(--demo, --frames-*)는 Demo.swift에 있다.

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

// MARK: - 실행

final class AppDelegate: NSObject, NSApplicationDelegate {
    let notch = NotchHub()   // 화면마다 노치를 두고 내용을 함께 보낸다(NotchHub.swift)
    let settingsController = SettingsController()
    // 기능(Feature.swift). 새 기능은 여기, init, features에 한 줄씩 넣는다.
    let musicFeature: MusicFeature
    let voice: VoiceFeature
    let osd: OSDFeature
    let notifications: NotificationFeature
    let timer: TimerFeature
    let calculator: CalculatorFeature
    let clipboard: ClipboardFeature
    let capture: CaptureFeature
    private var features: [Feature] { [musicFeature, voice, osd, notifications, timer, calculator, clipboard, capture] }

    override init() {
        musicFeature = MusicFeature(notch: notch)
        voice = VoiceFeature(notch: notch)
        osd = OSDFeature(notch: notch)
        notifications = NotificationFeature(notch: notch)
        timer = TimerFeature { [notch] in notch.updateTimer($0) }
        calculator = CalculatorFeature(ready: { [notch] in notch.setCalculatorReady($0) }, closed: { [notch] in notch.calculatorClosed() }, openSettings: { [settingsController] in
            SettingsNav.shared.page = .notificationCenter
            SettingsNav.shared.row = .calculator
            settingsController.openSettings()
        })
        clipboard = ClipboardFeature(notch: notch)
        capture = CaptureFeature(notch: notch, output: clipboard.captureOutput, openSettings: { [settingsController] in
            SettingsNav.shared.page = .notificationCenter
            SettingsNav.shared.row = .capture
            settingsController.openSettings()
        })
        super.init()
    }

    /// 설정이 바뀌면 바로 반영해야 하는 것들(나머지 기능은 쓸 때마다 설정을 읽는다)
    private func applySettings() {
        voice.applySettings()
        musicFeature.applySettings()
        notch.refresh()     // 파형 모양 같은 화면 설정을 바로 다시 그린다
        notch.configure()   // 노치를 띄울 화면 설정
        notch.checkFullscreen()   // "전체 화면에서 숨기기"를 바꾸면 바로 반영
        GlobalHotKey.dashboard.set(AppSettings.dashboardShortcut)
        osd.applySettings()
        calculator.applySettings()
        clipboard.applySettings()
        capture.applySettings()
    }

    // MARK: 노치가 알리는 일

    /// 노치가 알린 일(NotchActions.swift)을 그 일을 맡은 기능에 넘긴다. 설정 열기는 여기서 처리한다.
    /// (데모와 진단 실행에서는 startFeatures를 거치지 않아 연결되지 않는다)
    private func handle(_ event: NotchEvent) {
        if case .openSettings = event { settingsController.openSettings(); return }
        for f in features where f.handle(event) { return }
    }

    /// 음악, 화면 표시(OSD), 알림 기능을 시작한다(통화 기능은 메뉴 막대와 함께 먼저 시작한다).
    private func startFeatures() {
        notch.onEvent = { [weak self] in self?.handle($0) }
        notifications.focusOn = { [weak self] in self?.osd.focusWatcher.isOn ?? false }
        GlobalHotKey.dashboard.action = { [weak self] in self?.notch.toggleDashboard() }
        GlobalHotKey.dashboardEscape.action = { [weak self] in self?.notch.closeKeyDashboard() }
        GlobalHotKey.dashboard.set(AppSettings.dashboardShortcut)
        musicFeature.start()
        osd.start()
        notifications.start()
        timer.start()
        calculator.start()
        clipboard.start()
        capture.start()
    }

    /// Dock 아이콘을 누르면 다른 창 뒤에 있던 설정 창을 앞으로 가져온다
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !demoMode { settingsController.openSettings() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        features.forEach { $0.stop() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 응용 프로그램 폴더 밖에서 처음 켰으면 옮길지 먼저 묻는다(옮기면 옮긴 앱을 다시 켜고 이 앱은 끝난다)
        if !demoMode, AppMover.offerMoveIfNeeded() { return }
        _ = AvatarStore.shared   // 시작할 때 기억해 둔 프로필 사진 목록을 읽고 잘못된 것을 정리한다
        if !demoMode {
            settingsController.start()   // 메뉴 막대 아이콘(설정…, 업데이트 확인…, 종료)
            voice.start()   // 디스코드 보이스 채널: 상태를 노치에 보이고, 노치의 통화 버튼을 디스코드로 보낸다
            if LaunchOptions.voiceCycle { voiceCycleCheck() }
            UpdateChecker.shared.checkDailyInBackground()
            NotificationCenter.default.addObserver(forName: AppSettings.changed, object: nil, queue: .main) { [weak self] _ in
                self?.applySettings()
            }
            if LaunchOptions.openSettings { settingsController.openSettings() }
            // 업데이트로 버전이 바뀐 뒤 처음 켜지면 설정 창(일반: 버전이 보이는 곳)을 연다(2026-12-07 상우님 요청).
            // 업데이트 기능이 다시 켤 때 따로 알리지 않고, 지난번 켠 버전과 비교한다. 그래서 이 기능이 없던 이전 버전의
            // 업데이트 기능으로 올라와도 열리고, 처음 설치해 켰을 때도 열린다(권한을 바로 볼 수 있다).
            // 개발용 빌드(NotchNoti(Dev))는 기록하지도 비교하지도 않는다(배포판과 설정을 같이 써서, 개발용이 버전을 먼저
            // 적어 두면 배포판 업데이트 뒤에 열리지 않게 된다).
            if Bundle.main.infoDictionary?["CFBundleName"] as? String == "NotchNoti" {
                let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
                let last = UserDefaults.standard.string(forKey: SettingKey.appLastVersion.rawValue)
                if last != ver {
                    UserDefaults.standard.set(ver, forKey: SettingKey.appLastVersion.rawValue)
                    log("버전 바뀜: \(last ?? "처음") → \(ver), 설정 창을 엶")
                    SettingsNav.shared.page = .general
                    settingsController.openSettings()
                }
            }
            // 확인용: --settings-snap <파일>이면 설정 창을 열어 찍고 끝낸다(Diagnostics.swift)
            if let path = LaunchOptions.settingsSnap.first { snapSettings(to: path) }
        }
        log("NotchNoti 시작 (방식=\(axMode ? "배너 읽기" : "알림 기록"), demo=\(demoMode)). 로그: \(Log.shared.path)")
        logEnvironment()
        if runDiagnosticOption() { return }
        notch.start()
        if demoMode {
            runDemo()
            return
        }
        startFeatures()
        if axMode, LaunchOptions.openNcTest { openNCTest() }   // 배너 읽기 방식에서만
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

