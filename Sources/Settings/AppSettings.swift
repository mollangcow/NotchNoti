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

    /// 카카오톡, 디스코드 받기와 카카오톡 프로필 사진
    @Published var kakaoOn: Bool { didSet { save(.kakaoOn, kakaoOn) } }
    @Published var kakaoPhoto: Bool { didSet { save(.kakaoPhoto, kakaoPhoto) } }
    @Published var discordOn: Bool { didSet { save(.discordOn, discordOn) } }
    /// 모든 앱 알림 받기
    @Published var allApps: Bool {
        didSet {
            save(.notiAllApps, allApps)
            if allApps { AppNameIndex.shared.warm() }
        }
    }
    /// 보낸 사람·메시지 가리기의 전체 기본값과, 따로 설정한 앱(번들 ID 소문자)의 값(2026-12-28 상우님 요청으로 앱마다 나눔)
    @Published var defaultPrivacy: AppPrivacy {
        didSet {
            // 예전 저장에서 읽은 앱별 값은 기본값을 바꾸기 전에 굳혀 둔다
            if d.object(forKey: SettingKey.notiAppPrivacy.rawValue) == nil { saveAppPrivacy() }
            save(.otherSender, defaultPrivacy.sender.rawValue)
            save(.otherMessage, defaultPrivacy.message.rawValue)
            save(.otherScope, defaultPrivacy.scope.rawValue)
        }
    }
    @Published var appPrivacy: [String: AppPrivacy] { didSet { saveAppPrivacy() } }
    private func saveAppPrivacy() { save(.notiAppPrivacy, appPrivacy.mapValues(\.stored)) }
    /// 알림이 온 그 밖의 앱(번들 ID, 처음 온 순서)과 그 가운데 끈 앱(번들 ID 소문자)
    @Published private(set) var seenApps: [String] = UserDefaults.standard.stringArray(forKey: SettingKey.notiSeenApps.rawValue) ?? []
    @Published var disabledApps: Set<String> { didSet { save(.notiDisabledApps, disabledApps.sorted()) } }
    @Published var quietApps: Set<String> { didSet { save(.notiQuietApps, quietApps.sorted()) } }
    /// 디스코드 보이스 채널 표시와 제어(노치 인라인, 대시보드 카드)
    @Published var discordVoice: Bool { didSet { save(.discordVoice, discordVoice) } }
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
    /// 노치를 띄울 화면: 표시 방식과 (고른 화면 방식일 때) 그 화면의 ID
    @Published var displayMode: DisplayMode { didSet { save(.displayMode, displayMode.rawValue) } }
    @Published var displayScreen: String { didSet { save(.displayScreen, displayScreen) } }
    /// 대시보드를 여는 방법: "hover"(노치에 마우스 올리기) 또는 "click"(노치 자리를 클릭)
    @Published var dashboardOpen: String { didSet { save(.dashboardOpen, dashboardOpen) } }
    /// 노치 없는 화면(아일랜드)이 비어 있을 때 보일 것: empty, date, time
    @Published var islandIdle: Island.IdleInfo { didSet { save(.islandIdle, islandIdle.rawValue) } }
    @Published var islandClock: Island.ClockFormat { didSet { save(.islandClock, islandClock.rawValue) } }
    /// 알림 센터(대시보드) 위쪽 줄: 왼쪽 위 날짜, 오른쪽 위 소리 출력 기기(2026-12-07 사용자 요청으로 켜고 끔)
    @Published var dashDate: Bool { didSet { save(.dashDate, dashDate) } }
    @Published var fullscreenHide: Bool { didSet { save(.displayFullscreenHide, fullscreenHide) } }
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
    static func string(_ key: SettingKey, _ def: String) -> String { UserDefaults.standard.string(forKey: key.rawValue) ?? def }
    /// 앱 번들 ID → 설정 이름("kakao", "discord"). 그 밖의 앱(개발용 --target 포함)은 "other"
    static func appKey(_ bundle: String) -> String {
        switch bundle.lowercased() {
        case "com.kakao.kakaotalkmac": return "kakao"
        case "com.hnc.discord": return "discord"
        default: return "other"
        }
    }
    /// 이 앱의 알림을 노치에 띄울지(NotiSources.accepts)
    static func appEnabled(_ bundle: String) -> Bool { NotiSources.accepts(bundle) }

    /// 알림이 온 그 밖의 앱을 앱 목록에 더한다(메인 스레드)
    func addSeenApp(_ bundle: String) {
        guard !seenApps.contains(where: { $0.lowercased() == bundle.lowercased() }) else { return }
        seenApps.append(bundle)
        d.set(seenApps, forKey: SettingKey.notiSeenApps.rawValue)
        log("그 밖의 앱 목록에 더함: \(bundle)")
    }
    /// 앱 하나의 알림 방식. 카카오톡과 디스코드의 끔은 예전부터 쓰던 켜기 값에 둔다.
    func appMode(_ bundle: String) -> AppNotiMode {
        let b = bundle.lowercased()
        let off: Bool
        switch Self.appKey(b) {
        case "kakao": off = !kakaoOn
        case "discord": off = !discordOn
        default: off = disabledApps.contains(b)
        }
        return off ? .off : (quietApps.contains(b) ? .quiet : .show)
    }
    func setAppMode(_ bundle: String, _ mode: AppNotiMode) {
        let b = bundle.lowercased()
        switch Self.appKey(b) {
        case "kakao": kakaoOn = mode != .off
        case "discord": discordOn = mode != .off
        default: if mode == .off { disabledApps.insert(b) } else { disabledApps.remove(b) }
        }
        if mode == .quiet { quietApps.insert(b) } else { quietApps.remove(b) }
    }

    // MARK: 보낸 사람, 메시지 가리기

    /// 이 앱에 적용할 값: 따로 설정했으면 그 값, 아니면 전체 기본값
    static func privacy(_ bundle: String) -> AppPrivacy {
        storedAppPrivacy[bundle.lowercased()] ?? storedDefaultPrivacy
    }
    static var storedDefaultPrivacy: AppPrivacy {
        AppPrivacy(sender: string(.otherSender, ""), message: string(.otherMessage, ""), scope: string(.otherScope, ""))
    }
    static var storedAppPrivacy: [String: AppPrivacy] {
        let ud = UserDefaults.standard
        return appPrivacy(stored: ud.dictionary(forKey: SettingKey.notiAppPrivacy.rawValue),
                          legacy: { ud.string(forKey: $0) }, fallback: storedDefaultPrivacy)
    }
    /// 저장된 앱별 값. 아직 없으면(v1.29에서 올라옴, 새로 설치) 예전 카카오톡, 디스코드 값에서 만든다. 가려 둔 것이 드러나지 않게,
    /// 전체 기본값과 다른 값은 "따로 설정"으로 둔다(디스코드 메시지는 예전부터 비공개가 기본이라 새로 설치해도 따로 설정이다).
    static func appPrivacy(stored: [String: Any]?, legacy: (String) -> String?, fallback: AppPrivacy) -> [String: AppPrivacy] {
        if let stored {
            return stored.reduce(into: [:]) { out, e in
                guard let v = e.value as? [String: String] else { return }
                out[e.key.lowercased()] = AppPrivacy(sender: v["sender"] ?? "", message: v["message"] ?? "", scope: v["scope"] ?? "")
            }
        }
        var out: [String: AppPrivacy] = [:]
        for (bundle, key, message) in [("com.kakao.kakaotalkmac", "kakao", "show"), ("com.hnc.discord", "discord", "hide")] {
            let old = AppPrivacy(sender: legacy("\(key).sender") ?? "", message: legacy("\(key).message") ?? message, scope: legacy("\(key).scope") ?? "")
            if old != fallback { out[bundle] = old }
        }
        return out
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
        displayMode = DisplayMode.current
        displayScreen = Self.string(.displayScreen, "")
        dashboardOpen = Self.string(.dashboardOpen, "hover")
        islandIdle = Island.IdleInfo.current
        islandClock = Island.clock
        dashDate = Self.isOn(.dashDate)
        fullscreenHide = Self.isOn(.displayFullscreenHide)
        dashOutput = Self.isOn(.dashOutput)
        musicSources = Dictionary(uniqueKeysWithValues: MusicSource.allCases.map { ($0, $0.isOn) })
        kakaoOn = Self.isOn(.kakaoOn)
        kakaoPhoto = Self.isOn(.kakaoPhoto)
        discordOn = Self.isOn(.discordOn)
        discordVoice = Self.isOn(.discordVoice)
        allApps = Self.isOn(.notiAllApps, default: false)
        defaultPrivacy = Self.storedDefaultPrivacy
        appPrivacy = Self.storedAppPrivacy
        disabledApps = NotiSources.disabledApps
        quietApps = NotiSources.quietApps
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
