// AppSettings.swift: 설정값 저장과 읽기

import Cocoa
import SwiftUI
import Combine
import ServiceManagement

// MARK: - 설정값

final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    /// 설정이 바뀌면 보내는 알림(AppDelegate가 받아 음악 표시 등을 바로 고친다)
    static let changed = Notification.Name("NotchNotiSettingsChanged")

    private let d = UserDefaults.standard

    /// 카카오톡 프로필 사진
    @Published var kakaoPhoto: Bool { didSet { save(.kakaoPhoto, kakaoPhoto) } }
    /// 노치에 알림 표시(전체 스위치)
    @Published var notiOn: Bool {
        didSet {
            save(.notiOn, notiOn)
            if notiOn { AppNameIndex.shared.warm() }
        }
    }
    /// 알림 규칙: 전체 기본값과, 기본값을 따르지 않고 따로 설정한 앱(번들 ID 소문자). 새로 알림이 온 앱은 기본값을 따른다.
    @Published var defaultRule: NotiRule { didSet { saveRules() } }
    @Published var appRules: [String: NotiRule] { didSet { saveRules() } }
    /// 둘을 늘 함께 저장한다(하나만 저장하면 나머지를 예전 설정에서 다시 읽어 어긋난다)
    private func saveRules() {
        d.set(appRules.mapValues(\.stored), forKey: SettingKey.notiAppRules.rawValue)
        save(.notiDefaultRule, defaultRule.stored)
    }
    /// 알림이 온 그 밖의 앱(번들 ID, 처음 온 순서)
    @Published private(set) var seenApps: [String] = UserDefaults.standard.stringArray(forKey: SettingKey.notiSeenApps.rawValue) ?? []
    /// 디스코드 보이스 채널 표시와 제어(노치 인라인, 대시보드 카드)
    @Published var discordVoice: Bool { didSet { save(.discordVoice, discordVoice) } }
    /// 통화 파형: 통화 중에 디스코드 아이콘 대신 내 목소리와 상대 목소리의 세기를 보인다(Voice/VoiceWave.swift)
    @Published var voiceWave: Bool { didSet { save(.voiceWave, voiceWave) } }
    /// 스포티파이 음악 표시(인라인·대시보드 플레이어·파형)
    @Published var music: Bool { didSet { save(.featureMusic, music) } }
    /// 음악 파형 모양: "siri"(겹친 물결) 또는 "bars"(막대 다섯 개)
    @Published var waveStyle: String { didSet { save(.musicWave, waveStyle) } }
    /// 음악 앱별 켜기(스포티파이, Apple Music, YouTube Music 앱, 웹)
    @Published var musicSources: [MusicSource: Bool] = [:] {
        didSet {
            for (src, on) in musicSources where oldValue[src] != on { save(src.key, on) }
        }
    }
    /// 노치를 띄울 외장 모니터와 처음 연결한 모니터의 기본값(내장 화면은 늘 띄운다)
    @Published var displays: DisplayChoice {
        didSet {
            // 둘을 늘 함께 저장한다(하나만 저장하면 예전 설정에서 옮긴 값이 사라진다)
            d.set(displays.newOn, forKey: SettingKey.displayNewOn.rawValue)
            d.set(displays.external, forKey: SettingKey.displayExternal.rawValue)
            guard !remembering else { return }
            log("설정: 외장 모니터 \(displays.external.values.filter { $0 }.count)개 켬, 새 모니터 \(displays.newOn ? "켬" : "끔")")
            NotificationCenter.default.post(name: Self.changed, object: nil)
        }
    }
    /// 알림을 띄우지 않을 화면(ID). 고를 수 있는 화면은 디스플레이 설정에서 켠 화면이다.
    @Published var notiOffScreens: Set<String> { didSet { save(.notiOffScreens, notiOffScreens.sorted()) } }
    /// 알림을 살짝 펼쳐 띄울 화면
    @Published var notiPeekScreens: Set<String> { didSet { save(.notiPeekScreens, notiPeekScreens.sorted()) } }
    /// 지금 재생 중(음악, 웹, 통화)을 띄우지 않을 화면. 알림과 달리 모든 화면에서 끌 수 있다.
    @Published var playingOffScreens: Set<String> { didSet { save(.playingOffScreens, playingOffScreens.sorted()) } }
    /// 알림 미리보기가 떠 있는 시간
    @Published var notiStay: Double { didSet { save(.notiStay, NotiStay.text(notiStay)) } }
    static var storedNotiOffScreens: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: SettingKey.notiOffScreens.rawValue) ?? [])
    }
    private var remembering = false
    /// 처음 연결한 모니터를 지금의 "새 모니터에도 표시" 값으로 기억한다(나중에 그 설정을 바꿔도 이 모니터는 그대로)
    func rememberScreens() {
        guard !demoMode, DisplayChoice.forced == nil, LaunchOptions.settingsSnap.isEmpty else { return }   // 확인용 실행은 설정을 바꾸지 않는다
        var next = displays
        for s in ScreenInfo.connected where !s.builtin && next.external[s.id] == nil { next.external[s.id] = next.newOn }
        guard next != displays else { return }
        remembering = true
        displays = next
        remembering = false
    }
    /// 대시보드를 여는 방법: "hover"(노치에 마우스 올리기) 또는 "click"(노치 자리를 클릭)
    @Published var dashboardOpen: String { didSet { save(.dashboardOpen, dashboardOpen) } }
    /// 노치 없는 화면(아일랜드)이 비어 있을 때 보일 것: empty, date, time
    @Published var islandIdle: Island.IdleInfo { didSet { save(.islandIdle, islandIdle.rawValue) } }
    @Published var islandClock: Island.ClockFormat { didSet { save(.islandClock, islandClock.rawValue) } }
    /// 알림 센터(대시보드) 위쪽 줄: 왼쪽 위 날짜(2026-12-07 사용자 요청으로 켜고 끔)
    @Published var dashDate: Bool { didSet { save(.dashDate, dashDate) } }
    @Published var fullscreenHide: Bool { didSet { save(.displayFullscreenHide, fullscreenHide) } }
    /// 제어 센터의 버튼: 타이머, 스톱워치
    @Published var dashTimer: Bool { didSet { save(.dashTimer, dashTimer) } }
    @Published var dashStopwatch: Bool { didSet { save(.dashStopwatch, dashStopwatch) } }
    @Published var dashCalculator: Bool { didSet { save(.dashCalculator, dashCalculator) } }
    @Published var dashCapture: Bool { didSet { save(.dashCapture, dashCapture) } }
    @Published var dashClipboard: Bool {
        didSet {
            save(.dashClipboard, dashClipboard)
            if !dashClipboard { ScreenshotTargetSetting.restoreIfChanged() }
        }
    }
    @Published var clipboardLimit: Int { didSet { save(.clipboardLimit, clipboardLimit) } }
    /// 클립보드에 기록하지 않을 앱 번들 ID 목록(대소문자 구분 없이 비교)
    @Published var clipboardExcludedApps: [String] { didSet { save(.clipboardExcludedApps, clipboardExcludedApps) } }
    /// macOS 기본 스크린샷을 파일 대신 클립보드에만 저장할지
    @Published var clipboardScreenshotOnly: Bool {
        didSet {
            save(.clipboardScreenshotOnly, clipboardScreenshotOnly)
            if clipboardScreenshotOnly && dashClipboard {
                ScreenshotTargetSetting.setClipboardOnly()
            } else {
                ScreenshotTargetSetting.restoreIfChanged()
            }
        }
    }
    /// 클립보드 이미지 저장 폴더 경로(비어 있으면 macOS 스크린샷 기본 위치·데스크탑)
    @Published var clipboardSaveFolder: String { didSet { save(.clipboardSaveFolder, clipboardSaveFolder) } }
    /// 클립보드를 여는 전역 단축키(nil이면 쓰지 않음)
    @Published var clipboardShortcut: Shortcut? { didSet { save(.clipboardShortcut, clipboardShortcut?.stored ?? "") } }
    /// 알림 센터를 여는 전역 단축키(nil이면 쓰지 않음)
    @Published var dashboardShortcut: Shortcut? { didSet { save(.dashboardShortcut, dashboardShortcut?.stored ?? "") } }
    @Published var captureShortcut: Shortcut? { didSet { save(.captureShortcut, captureShortcut?.stored ?? "") } }
    /// 음악 카드의 소리 출력 기기 버튼(2026-12-30 알림 센터 위쪽 줄에서 옮김, 저장 이름은 예전 그대로)
    @Published var dashOutput: Bool { didSet { save(.dashOutput, dashOutput) } }
    /// 음악 연동 파형: 실제 소리에 맞춰 움직이기(끄면 소리를 받지 않고 일정하게 움직인다)
    @Published var liveWave: Bool { didSet { save(.musicLiveWave, liveWave) } }
    @Published var pauseKeep: PauseKeep { didSet { save(.musicPauseKeep, pauseKeep.rawValue) } }
    /// 웹 재생의 미리보기: 이름(제목)과 앨범 커버를 보일지(비공개면 제목을 빼고 커버 대신 브라우저 아이콘)
    @Published var webTitle: MessageMode { didSet { save(.musicWebTitle, webTitle.rawValue) } }
    @Published var webArt: MessageMode { didSet { save(.musicWebArt, webArt.rawValue) } }
    /// 시스템 OSD 기능별: 볼륨, 밝기, 입력 소스, 집중 모드
    @Published var osdVolume: Bool { didSet { save(.osdVolume, osdVolume) } }
    @Published var osdBrightness: Bool { didSet { save(.osdBrightness, osdBrightness) } }
    @Published var osdInput: Bool { didSet { save(.osdInput, osdInput) } }
    @Published var osdFocus: Bool { didSet { save(.osdFocus, osdFocus) } }
    /// fn(🌐) 키 이모지 패널
    @Published var emoji: Bool {
        didSet {
            save(.featureEmoji, emoji)
            if !emoji { FnKeySetting.restoreIfChanged() }   // 패널을 끄면 NotchNoti가 바꾼 fn 키 설정을 되돌린다
        }
    }
    /// 이모지 패널을 열 때 처음 보이는 탭("recents" 또는 분류 ID)
    @Published var emojiFirstTab: String { didSet { save(.emojiFirstTab, emojiFirstTab) } }

    /// 다른 스레드(배너 감시 등)에서 읽을 때 쓰는 값(UserDefaults는 어느 스레드에서 읽어도 안전하다)
    static func isOn(_ key: SettingKey, default def: Bool = true) -> Bool { UserDefaults.standard.object(forKey: key.rawValue) as? Bool ?? def }
    /// 스톱워치 버튼: 고른 적이 없으면 타이머 버튼을 따른다(v1.37까지는 한 버튼이어서, 껐던 사람에게 새로 나타나지 않게)
    static var stopwatchButtonOn: Bool { isOn(.dashStopwatch, default: isOn(.dashTimer)) }
    static var calculatorOn: Bool { isOn(.dashCalculator, default: false) }
    static var clipboardOn: Bool { isOn(.dashClipboard, default: true) }
    static var captureOn: Bool { isOn(.dashCapture, default: true) }
    static var clipboardLimit: Int {
        let v = UserDefaults.standard.integer(forKey: SettingKey.clipboardLimit.rawValue)
        return [50, 100, 200].contains(v) ? v : 100
    }
    static var clipboardExcludedApps: Set<String> {
        Set((UserDefaults.standard.stringArray(forKey: SettingKey.clipboardExcludedApps.rawValue) ?? []).map { $0.lowercased() })
    }
    static var clipboardSaveFolder: String {
        UserDefaults.standard.string(forKey: SettingKey.clipboardSaveFolder.rawValue) ?? ""
    }
    static var clipboardShortcut: Shortcut? { shortcut(.clipboardShortcut, .clipboardDefault) }
    static var dashboardShortcut: Shortcut? { shortcut(.dashboardShortcut, .dashboardDefault) }
    static var captureShortcut: Shortcut? { shortcut(.captureShortcut, .captureDefault) }
    /// 스크롤 캡처에서 마지막에 쓴 범위
    static var captureMode: CaptureMode {
        get { UserDefaults.standard.string(forKey: SettingKey.captureMode.rawValue).flatMap(CaptureMode.init) ?? .window }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: SettingKey.captureMode.rawValue) }
    }
    private static func shortcut(_ key: SettingKey, _ def: Shortcut) -> Shortcut? {
        guard let s = UserDefaults.standard.string(forKey: key.rawValue) else { return def }
        return s.isEmpty ? nil : Shortcut(stored: s) ?? def
    }
    /// 클립보드 패널을 마지막으로 닫은 때
    static var clipboardSeenAt: Date? {
        get { UserDefaults.standard.object(forKey: SettingKey.clipboardSeenAt.rawValue) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: SettingKey.clipboardSeenAt.rawValue) }
    }
    func addClipboardExcludedApp(_ bundleID: String) {
        let key = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        guard !clipboardExcludedApps.contains(where: { $0.lowercased() == key.lowercased() }) else { return }
        clipboardExcludedApps = (clipboardExcludedApps + [key]).sorted {
            NotiSources.settingsName($0).localizedStandardCompare(NotiSources.settingsName($1)) == .orderedAscending
        }
    }
    func removeClipboardExcludedApp(_ bundleID: String) {
        clipboardExcludedApps.removeAll { $0.lowercased() == bundleID.lowercased() }
    }
    static func string(_ key: SettingKey, _ def: String) -> String { UserDefaults.standard.string(forKey: key.rawValue) ?? def }
    /// 앱 번들 ID → 설정 이름("kakao", "discord"). 그 밖의 앱(개발용 --target 포함)은 "other"
    static func appKey(_ bundle: String) -> String {
        switch bundle.lowercased() {
        case "com.kakao.kakaotalkmac": return "kakao"
        case "com.hnc.discord": return "discord"
        default: return "other"
        }
    }
    /// 알림이 온 그 밖의 앱을 앱 목록에 더한다(메인 스레드)
    func addSeenApp(_ bundle: String) {
        guard !seenApps.contains(where: { $0.lowercased() == bundle.lowercased() }) else { return }
        seenApps.append(bundle)
        d.set(seenApps, forKey: SettingKey.notiSeenApps.rawValue)
        log("그 밖의 앱 목록에 더함: \(bundle)")
    }

    // MARK: 알림 규칙

    /// 화면에서 쓰는 값: 따로 설정했으면 그 값, 아니면 전체 기본값(bundle이 비면 전체 기본값)
    func rule(for bundle: String) -> NotiRule { appRules[bundle.lowercased()] ?? defaultRule }
    /// 규칙을 바꾼다. 기본값을 따르던 앱은 이때부터 따로 설정한 앱이 된다.
    func changeRule(_ bundle: String, _ change: (inout NotiRule) -> Void) {
        var r = rule(for: bundle)
        change(&r)
        if bundle.isEmpty { defaultRule = r } else { appRules[bundle.lowercased()] = r }
    }

    /// 저장된 규칙(다른 스레드에서도 읽는다)
    static func rule(_ bundle: String) -> NotiRule {
        let r = storedRules
        return r.apps[bundle.lowercased()] ?? r.base
    }
    static var storedRules: (base: NotiRule, apps: [String: NotiRule]) { rules { UserDefaults.standard.object(forKey: $0) } }

    /// 저장된 규칙. 아직 없으면(v1.30까지에서 올라옴, 새로 설치) 예전 설정에서 만든다. 받는 방식과 가린 것이 이어지게,
    /// 전체 기본값과 다른 앱은 "따로 설정"으로 둔다. 예전 설정의 저장 이름은 여기에서만 쓴다.
    static func rules(_ read: (String) -> Any?) -> (base: NotiRule, apps: [String: NotiRule]) {
        if let base = read(SettingKey.notiDefaultRule.rawValue) as? [String: String] {
            let apps = read(SettingKey.notiAppRules.rawValue) as? [String: Any] ?? [:]
            return (NotiRule(base), apps.reduce(into: [:]) { out, e in
                if let v = e.value as? [String: String] { out[e.key.lowercased()] = NotiRule(v) }
            })
        }
        func masks(_ key: String, message: String = "show") -> [String: String] {
            ["sender": read("\(key).sender") as? String ?? "full", "message": read("\(key).message") as? String ?? message,
             "scope": read("\(key).scope") as? String ?? "all"]
        }
        func list(_ key: String) -> Set<String> { Set((read(key) as? [String] ?? []).map { $0.lowercased() }) }
        let allApps = read("noti.allApps") as? Bool ?? false
        let off = list("noti.disabledApps"), quiet = list("noti.quietApps"), other = masks("other")
        let ownMasks = read("noti.appPrivacy") as? [String: Any]   // v1.30
        func make(_ masks: [String: String], on: Bool, quiet: Bool) -> NotiRule {
            // 예전 "끔"은 원래 배너로 떴다. 예전 "조용히"는 미리보기로도 떴지만, 이제 이름대로 알림 센터에만 보인다(2026-12-28 상우님).
            var r = NotiRule(masks)
            if !on { r.banner = true } else if quiet { r.mode = .quiet }
            return r
        }
        let base = make(other, on: allApps, quiet: false)
        var apps: [String: NotiRule] = [:]
        for (b, key, message) in [("com.kakao.kakaotalkmac", "kakao", "show"), ("com.hnc.discord", "discord", "hide")] {
            let m = ownMasks.map { $0[b] as? [String: String] ?? other } ?? masks(key, message: message)
            apps[b] = make(m, on: read("\(key).on") as? Bool ?? true, quiet: quiet.contains(b))
        }
        for b in off.union(quiet).union(list("noti.seenApps")).union((ownMasks ?? [:]).keys.map { $0.lowercased() }) where apps[b] == nil {
            apps[b] = make(ownMasks?[b] as? [String: String] ?? other, on: allApps && !off.contains(b), quiet: quiet.contains(b))
        }
        return (base, apps.filter { $0.value != base })
    }
    static var musicOn: Bool { isOn(.featureMusic) }
    static var emojiOn: Bool { isOn(.featureEmoji) }

    /// 시스템 오디오 녹음 권한은 확인하는 공개 방법이 없어, 파형용 소리를 실제로 받아 본 적이 있는지로 판단한다.
    /// 한 번 받으면 기억해 둔다(2026-12-07: 예전엔 앱을 다시 켤 때마다 잊어 허용해 둬도 설정에 물음표로 보였다).
    /// 음악이 재생 중인데 소리가 오래 0만 오면 권한이 꺼진 것으로 보고 잊는다(main.swift의 파형 받기).
    @Published var heardAudio = UserDefaults.standard.bool(forKey: SettingKey.audioHeard.rawValue) {
        didSet {
            guard heardAudio != oldValue else { return }
            UserDefaults.standard.set(heardAudio, forKey: SettingKey.audioHeard.rawValue)
            log("권한: 시스템 오디오 녹음 \(heardAudio ? "확인됨(소리를 받음)" : "알 수 없음(소리가 계속 0)")")
        }
    }

    private init() {
        waveStyle = Self.string(.musicWave, "bars")
        displays = DisplayChoice.current
        notiOffScreens = Self.storedNotiOffScreens
        notiPeekScreens = Set(UserDefaults.standard.stringArray(forKey: SettingKey.notiPeekScreens.rawValue) ?? [])
        playingOffScreens = Set(UserDefaults.standard.stringArray(forKey: SettingKey.playingOffScreens.rawValue) ?? [])
        notiStay = NotiStay.current
        dashboardOpen = Self.string(.dashboardOpen, "hover")
        islandIdle = Island.IdleInfo.current
        islandClock = Island.clock
        dashDate = Self.isOn(.dashDate)
        fullscreenHide = Self.isOn(.displayFullscreenHide)
        dashTimer = Self.isOn(.dashTimer)
        dashStopwatch = Self.stopwatchButtonOn
        dashCalculator = Self.calculatorOn
        dashClipboard = Self.clipboardOn
        dashCapture = Self.captureOn
        clipboardLimit = Self.clipboardLimit
        clipboardExcludedApps = UserDefaults.standard.stringArray(forKey: SettingKey.clipboardExcludedApps.rawValue) ?? []
        clipboardScreenshotOnly = Self.isOn(.clipboardScreenshotOnly, default: false)
        clipboardSaveFolder = Self.clipboardSaveFolder
        clipboardShortcut = Self.clipboardShortcut
        dashboardShortcut = Self.dashboardShortcut
        captureShortcut = Self.captureShortcut
        dashOutput = Self.isOn(.dashOutput)
        musicSources = Dictionary(uniqueKeysWithValues: MusicSource.allCases.map { ($0, $0.isOn) })
        kakaoPhoto = Self.isOn(.kakaoPhoto)
        discordVoice = Self.isOn(.discordVoice)
        voiceWave = Self.isOn(.voiceWave)
        notiOn = NotiSources.notiOn
        let rules = Self.storedRules
        defaultRule = rules.base
        appRules = rules.apps
        music = Self.isOn(.featureMusic)
        liveWave = Self.isOn(.musicLiveWave)
        pauseKeep = PauseKeep.current
        webTitle = MessageMode(rawValue: Self.string(.musicWebTitle, "show")) ?? .show
        webArt = MessageMode(rawValue: Self.string(.musicWebArt, "show")) ?? .show
        osdVolume = Self.isOn(.osdVolume)
        osdBrightness = Self.isOn(.osdBrightness)
        osdInput = Self.isOn(.osdInput)
        osdFocus = Self.isOn(.osdFocus)
        emoji = Self.isOn(.featureEmoji)
        emojiFirstTab = EmojiData.firstTab
    }

    private func save(_ key: SettingKey, _ v: Any) {
        d.set(v, forKey: key.rawValue)
        log("설정: \(key.rawValue) = \(v)")
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }
}
