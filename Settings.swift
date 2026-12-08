// Settings.swift: 배포용 설정. 메뉴 막대 아이콘(설정…, 업데이트 확인…, 종료), 설정 창(일반, 기능, 권한), 업데이트 확인.
//
// 기능 켜기·끄기는 UserDefaults에 저장하고, 각 기능은 일이 생길 때마다(키를 누를 때, 배너가 뜰 때 등) 값을 읽어서
// 바꾸는 즉시 반영된다. 개발용 명령줄 옵션(--no-emoji 등)은 그대로 남아 있고, 있으면 설정보다 우선한다.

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

    /// 앱별 알림 설정(카카오톡, 디스코드): 켜기, 보낸 사람 표시, 메시지 표시, (카카오톡) 프로필 사진
    @Published var kakaoOn: Bool { didSet { save("kakao.on", kakaoOn) } }
    @Published var kakaoSender: SenderMode { didSet { save("kakao.sender", kakaoSender.rawValue) } }
    @Published var kakaoMessage: MessageMode { didSet { save("kakao.message", kakaoMessage.rawValue) } }
    @Published var kakaoScope: MaskScope { didSet { save("kakao.scope", kakaoScope.rawValue) } }
    @Published var kakaoPhoto: Bool { didSet { save("kakao.photo", kakaoPhoto) } }
    @Published var discordOn: Bool { didSet { save("discord.on", discordOn) } }
    @Published var discordSender: SenderMode { didSet { save("discord.sender", discordSender.rawValue) } }
    @Published var discordMessage: MessageMode { didSet { save("discord.message", discordMessage.rawValue) } }
    @Published var discordScope: MaskScope { didSet { save("discord.scope", discordScope.rawValue) } }
    /// 디스코드 보이스 채널 표시와 제어(노치 인라인, 대시보드 카드)
    @Published var discordVoice: Bool { didSet { save("discord.voice", discordVoice) } }
    /// 스포티파이 음악 표시(인라인·대시보드 플레이어·파형)
    @Published var music: Bool { didSet { save("feature.music", music) } }
    /// 음악 파형 모양: "siri"(겹친 물결) 또는 "bars"(막대 다섯 개)
    @Published var waveStyle: String { didSet { save("music.wave", waveStyle) } }
    /// 음악 앱별 켜기(스포티파이, Apple Music, YouTube Music 앱, 웹)
    @Published var musicSources: [MusicSource: Bool] = [:] {
        didSet {
            for (src, on) in musicSources where oldValue[src] != on { save(src.key, on) }
        }
    }
    /// 노치를 띄울 화면: 표시 방식과 (고른 화면 방식일 때) 그 화면의 ID
    @Published var displayMode: DisplayMode { didSet { save("display.mode", displayMode.rawValue) } }
    @Published var displayScreen: String { didSet { save("display.screen", displayScreen) } }
    /// 대시보드를 여는 방법: "hover"(노치에 마우스 올리기) 또는 "click"(노치 자리를 클릭)
    @Published var dashboardOpen: String { didSet { save("dashboard.open", dashboardOpen) } }
    /// 노치 없는 화면(아일랜드)이 비어 있을 때 보일 것: empty, date, time
    @Published var islandIdle: Island.IdleInfo { didSet { save("island.idle", islandIdle.rawValue) } }
    @Published var islandShape: Island.Shape { didSet { save("island.shape", islandShape.rawValue) } }
    @Published var islandClock: Island.ClockFormat { didSet { save("island.clock", islandClock.rawValue) } }
    /// 알림 센터(대시보드) 위쪽 줄: 왼쪽 위 날짜, 오른쪽 위 소리 출력 기기(2026-12-07 사용자 요청으로 켜고 끔)
    @Published var dashDate: Bool { didSet { save("dash.date", dashDate) } }
    @Published var fullscreenHide: Bool { didSet { save("display.fullscreenHide", fullscreenHide) } }
    @Published var dashOutput: Bool { didSet { save("dash.output", dashOutput) } }
    /// 음악 연동 파형: 실제 소리에 맞춰 움직이기(끄면 소리를 받지 않고 일정하게 움직인다)
    @Published var liveWave: Bool { didSet { save("music.liveWave", liveWave) } }
    @Published var pauseKeep: PauseKeep { didSet { save("music.pauseKeep", pauseKeep.rawValue) } }
    /// 시스템 OSD 기능별: 볼륨, 밝기, 입력 소스, 집중 모드
    @Published var osdVolume: Bool { didSet { save("osd.volume", osdVolume) } }
    @Published var osdBrightness: Bool { didSet { save("osd.brightness", osdBrightness) } }
    @Published var osdInput: Bool { didSet { save("osd.input", osdInput) } }
    @Published var osdFocus: Bool { didSet { save("osd.focus", osdFocus) } }
    /// fn(🌐) 키 이모지 패널
    @Published var emoji: Bool {
        didSet {
            save("feature.emoji", emoji)
            if !emoji { FnKeySetting.restoreIfChanged() }   // 패널을 끄면 NotchNoti가 바꾼 fn 키 설정을 되돌린다
        }
    }
    /// 이모지 패널을 열 때 처음 보이는 탭("recents" 또는 분류 ID)
    @Published var emojiFirstTab: String { didSet { save("emoji.firstTab", emojiFirstTab) } }

    /// 다른 스레드(배너 감시 등)에서 읽을 때 쓰는 값(UserDefaults는 어느 스레드에서 읽어도 안전하다)
    static func isOn(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
    static func string(_ key: String, _ def: String) -> String { UserDefaults.standard.string(forKey: key) ?? def }
    /// 앱 번들 ID → 설정 이름("kakao", "discord"). 그 밖의 앱(개발용 --target)은 nil
    static func appKey(_ bundle: String) -> String? {
        switch bundle.lowercased() {
        case "com.kakao.kakaotalkmac": return "kakao"
        case "com.hnc.discord": return "discord"
        default: return nil
        }
    }
    /// 이 앱의 알림을 노치에 띄울지(설정에 없는 앱은 띄운다)
    static func appEnabled(_ bundle: String) -> Bool { appKey(bundle).map { isOn("\($0).on") } ?? true }
    /// "첫 글자"(first)는 2026-12-07 사용자 요청으로 뺐다. 예전에 고른 값(디스코드 기본값이던 first)은 "그대로"로 읽는다.
    static func senderMode(_ key: String) -> SenderMode {
        SenderMode(rawValue: string("\(key).sender", "full")) ?? .full
    }
    /// 보낸 사람, 메시지 가리기를 적용할 곳(기본: 인라인과 대시보드)
    static func maskScope(_ key: String) -> MaskScope {
        MaskScope(rawValue: string("\(key).scope", "all")) ?? .all
    }
    static func messageMode(_ key: String) -> MessageMode {
        MessageMode(rawValue: string("\(key).message", key == "discord" ? "hide" : "show")) ?? .show
    }
    static var musicOn: Bool { isOn("feature.music") }
    static var emojiOn: Bool { isOn("feature.emoji") }

    /// 시스템 오디오 녹음 권한은 확인하는 공개 방법이 없어, 파형용 소리를 실제로 받아 본 적이 있는지로 판단한다.
    /// 한 번 받으면 기억해 둔다(2026-12-07: 예전엔 앱을 다시 켤 때마다 잊어 허용해 둬도 설정에 물음표로 보였다).
    /// 음악이 재생 중인데 소리가 오래 0만 오면 권한이 꺼진 것으로 보고 잊는다(main.swift의 파형 받기).
    @Published var heardAudio = UserDefaults.standard.bool(forKey: "audio.heard") {
        didSet {
            guard heardAudio != oldValue else { return }
            UserDefaults.standard.set(heardAudio, forKey: "audio.heard")
            log("권한: 시스템 오디오 녹음 \(heardAudio ? "확인됨(소리를 받음)" : "알 수 없음(소리가 계속 0)")")
        }
    }

    private init() {
        waveStyle = Self.string("music.wave", "bars")
        displayMode = DisplayMode.current
        displayScreen = Self.string("display.screen", "")
        dashboardOpen = Self.string("dashboard.open", "hover")
        islandIdle = Island.IdleInfo.current
        islandShape = Island.shape
        islandClock = Island.clock
        dashDate = Self.isOn("dash.date")
        fullscreenHide = Self.isOn("display.fullscreenHide")
        dashOutput = Self.isOn("dash.output")
        musicSources = Dictionary(uniqueKeysWithValues: MusicSource.allCases.map { ($0, $0.isOn) })
        kakaoOn = Self.isOn("kakao.on")
        kakaoSender = Self.senderMode("kakao")
        kakaoMessage = Self.messageMode("kakao")
        kakaoScope = Self.maskScope("kakao")
        kakaoPhoto = Self.isOn("kakao.photo")
        discordOn = Self.isOn("discord.on")
        discordSender = Self.senderMode("discord")
        discordMessage = Self.messageMode("discord")
        discordScope = Self.maskScope("discord")
        discordVoice = Self.isOn("discord.voice")
        music = Self.isOn("feature.music")
        liveWave = Self.isOn("music.liveWave")
        pauseKeep = PauseKeep.current
        osdVolume = Self.isOn("osd.volume")
        osdBrightness = Self.isOn("osd.brightness")
        osdInput = Self.isOn("osd.input")
        osdFocus = Self.isOn("osd.focus")
        emoji = Self.isOn("feature.emoji")
        emojiFirstTab = EmojiData.firstTab
    }

    private func save(_ key: String, _ v: Any) {
        d.set(v, forKey: key)
        log("설정: \(key) = \(v)")
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }
}

// MARK: - 알림 표시 방식(앱별)

/// 보낸 사람 표시: 그대로, 숨김
enum SenderMode: String, CaseIterable, Identifiable {
    case full, hidden
    var id: Self { self }
    var label: String { self == .full ? "표시" : "비공개" }
}

/// 세그먼티드 선택지에 보일 이름이 있는 값
protocol LabeledChoice { var label: String { get } }
extension SenderMode: LabeledChoice {}
extension MessageMode: LabeledChoice {}
extension MaskScope: LabeledChoice {}

/// 비공개 적용 범위: 미리보기(노치, 아일랜드에 뜨는 알림)만, 미리보기와 알림 센터(펼친 목록)(2026-12-07 사용자 요청)
enum MaskScope: String, CaseIterable, Identifiable {
    case inline, all
    var id: Self { self }
    var label: String { self == .inline ? "미리보기" : "미리보기와 알림 센터" }
}

/// 메시지 표시: 그대로, 숨김("새로운 메시지")
enum MessageMode: String, CaseIterable, Identifiable {
    case show, hide
    var id: Self { self }
    var label: String { self == .show ? "표시" : "비공개" }
}

/// 앱별 설정에 따라 알림의 보낸 사람, 메시지, 프로필 사진을 바꾼 사본을 만든다(인라인과 대시보드 목록에 같이 쓴다).
enum NotiPrivacy {
    /// 카카오톡 보낸 사람 이름을 인라인에 보여 줄 최대 글자 수(더 길면 "…")
    static let kakaoInlineLimit = 7

    static func apply(_ item: NotiItem, inline: Bool) -> NotiItem {
        guard let key = AppSettings.appKey(item.bundleID) else { return item }
        // 가릴 곳이 "인라인만"이면 대시보드 목록에는 보낸 사람과 메시지를 그대로 보인다
        let mask = inline || AppSettings.maskScope(key) == .all
        var title: String
        switch mask ? AppSettings.senderMode(key) : .full {
        case .full:
            title = item.title
            if inline, key == "kakao", title.count > kakaoInlineLimit {
                title = String(title.prefix(kakaoInlineLimit)) + "…"
            }
        case .hidden:
            title = inline ? "" : item.appName   // 목록에서는 빈 줄 대신 앱 이름
        }
        let emojiOnly = isEmojiOnly(item.body)
        let body: String
        switch mask ? AppSettings.messageMode(key) : .show {
        case .show: body = (key == "discord" && emojiOnly) ? "새로운 이모티콘" : item.body   // ":이름:" 꼴은 그대로 두면 읽기 어렵다
        case .hide: body = emojiOnly ? "새로운 이모티콘" : "새로운 메시지"
        }
        let avatar = (key == "kakao" && !AppSettings.isOn("kakao.photo")) ? nil : item.avatar
        return NotiItem(id: item.id, appName: item.appName, bundleID: item.bundleID, title: title,
                        subtitle: item.subtitle, body: body, icon: item.icon, avatar: avatar, date: item.date)
    }
}

// MARK: - 음악 앱

/// 노치에 음악을 보여 줄 앱. 설정(음악 탭)에서 여러 개를 고를 수 있고, 기본은 스포티파이만.
enum MusicSource: String, CaseIterable, Identifiable {
    case spotify, appleMusic, youtubeMusicApp, web
    var id: Self { self }

    var title: String {
        switch self {
        case .spotify: return "스포티파이"
        case .appleMusic: return "Apple Music"
        case .youtubeMusicApp: return "YouTube Music 앱"
        case .web: return "웹 (YouTube, YouTube Music)"
        }
    }

    var note: String {
        switch self {
        case .spotify: return "Spotify 앱"
        case .appleMusic: return "macOS 음악 앱"
        case .youtubeMusicApp: return "데스크톱 앱과 Chrome에 설치한 YouTube Music 앱"
        case .web: return "Safari, Chrome, Arc 같은 브라우저에서 재생 (다른 사이트의 재생도 표시될 수 있음)"
        }
    }

    /// 지금 재생 정보에 실려 오는 앱 번들 ID(앞부분이 같으면 같은 앱으로 본다)
    var bundles: [String] {
        switch self {
        case .spotify: return ["com.spotify.client"]
        case .appleMusic: return ["com.apple.Music"]
        case .youtubeMusicApp:
            return ["com.github.th-ch.youtube-music",                            // YouTube Music 데스크톱(th-ch)
                    "com.google.Chrome.app.cinhimbnkkaeohfgghhklpknlkffjgod"]    // Chrome에 설치한 YouTube Music
        case .web:
            return ["com.apple.Safari", "com.apple.WebKit", "com.google.Chrome", "company.thebrowser.Browser",
                    "com.microsoft.edgemac", "org.mozilla.firefox", "com.brave.Browser", "com.operasoftware.Opera",
                    "com.vivaldi.Vivaldi", "app.zen-browser.zen", "com.kagi.kagimacOS"]
        }
    }

    var key: String { "music.source.\(rawValue)" }
    var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? (self == .spotify) }

    /// 이 번들 ID의 재생 정보를 노치에 보여 줄지(설정에서 켠 앱만)
    static func accepts(_ bundle: String) -> Bool { source(of: bundle)?.isOn ?? false }

    /// 번들 ID가 어느 음악 앱인지. YouTube Music 앱(Chrome 앱)이 웹(Chrome)보다 먼저 맞도록 앱을 먼저 본다.
    static func source(of bundle: String) -> MusicSource? {
        guard !bundle.isEmpty else { return nil }
        let order: [MusicSource] = [.youtubeMusicApp, .spotify, .appleMusic, .web]
        return order.first { s in s.bundles.contains { bundle == $0 || bundle.hasPrefix($0 + ".") } }
    }
}

/// 일시정지한 음악을 노치·아일랜드(인라인)에 남겨 두는 시간(2026-12-08 상우님 요청). 알림 센터의 플레이어는 이와 상관없다.
/// 웹 브라우저 재생(MusicSource.web)은 이 설정과 상관없이, 일시정지한 뒤 웹 브라우저가 아닌 앱이 맨 앞에 오면 내린다.
enum PauseKeep: String, CaseIterable, Identifiable, LabeledChoice {
    case off, m1, m5, forever
    var id: Self { self }
    var label: String { ["안 함", "1분", "5분", "계속"][Self.allCases.firstIndex(of: self)!] }
    /// 남겨 두는 시간(초). nil이면 계속.
    var seconds: TimeInterval? {
        switch self {
        case .off: return 0
        case .m1: return 60
        case .m5: return 300
        case .forever: return nil
        }
    }
    /// 기본 5분(예전엔 설정 없이 10분)
    static var current: PauseKeep { PauseKeep(rawValue: AppSettings.string("music.pauseKeep", "m5")) ?? .m5 }
}

// MARK: - 시스템 fn(🌐) 키 동작

/// 시스템 설정 → 키보드 → "🌐 키를 누르면". 이모지 패널을 쓰려면 "동작 안 함"이어야 시스템 이모지 창이 같이 뜨지 않는다.
/// 값(com.apple.HIToolbox의 AppleFnUsageType): 0 동작 안 함, 1 입력 소스 변경, 2 이모지 및 기호 보기, 3 받아쓰기 시작.
/// 값이 없으면 기본값(이모지 및 기호 보기)으로 동작한다.
enum FnKeySetting {
    private static let domain = "com.apple.HIToolbox" as CFString
    private static let key = "AppleFnUsageType" as CFString
    /// NotchNoti가 바꾸기 전 값(이모지 패널을 끄면 되돌린다). -1이면 원래 값이 없었다.
    private static let prevKey = "emoji.prevFnUsage"

    static var current: Int? {
        CFPreferencesAppSynchronize(domain)
        return (CFPreferencesCopyAppValue(key, domain) as? NSNumber)?.intValue
    }

    static func label(_ v: Int?) -> String {
        switch v {
        case 0: return "동작 안 함"
        case 1: return "입력 소스 변경"
        case 3: return "받아쓰기 시작"
        case 2: return "이모지 및 기호 보기"
        default: return "이모지 및 기호 보기 (기본값)"
        }
    }

    /// "동작 안 함"으로 바꾼다(바꾸기 전 값을 기억해 둔다)
    static func setDoNothing() {
        if UserDefaults.standard.object(forKey: prevKey) == nil {
            UserDefaults.standard.set(current ?? -1, forKey: prevKey)
        }
        write(0)
        log("fn 키: 시스템 동작을 '동작 안 함'으로 바꿈")
    }

    /// NotchNoti가 바꿨던 값이면 원래대로 되돌린다
    static func restoreIfChanged() {
        guard let prev = UserDefaults.standard.object(forKey: prevKey) as? Int else { return }
        write(prev < 0 ? nil : prev)
        UserDefaults.standard.removeObject(forKey: prevKey)
        log("fn 키: 시스템 동작을 원래대로 되돌림(\(label(prev < 0 ? nil : prev)))")
    }

    private static func write(_ v: Int?) {
        CFPreferencesSetAppValue(key, v.map { NSNumber(value: $0) }, domain)
        CFPreferencesAppSynchronize(domain)
        // 키보드 설정이 바뀐 것을 시스템에 알린다(시스템 설정 앱이 바꿀 때처럼 바로 반영되게)
        DistributedNotificationCenter.default().postNotificationName(
            NSNotification.Name("com.apple.HIToolbox.fnUsageTypeChanged"), object: nil, userInfo: nil, deliverImmediately: true)
    }

    static let keyboardSettingsURL = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!
}

// MARK: - 권한

enum Permission: CaseIterable, Identifiable {
    case accessibility, fullDisk, audio
    var id: Self { self }

    var title: String {
        switch self {
        case .accessibility: return "손쉬운 사용"
        case .fullDisk: return "전체 디스크 접근"
        case .audio: return "시스템 오디오 녹음"
        }
    }

    /// 이 권한이 쓰이는 곳
    var purpose: String {
        switch self {
        case .accessibility: return "알림 배너 읽기와 숨기기, 볼륨과 밝기, fn 키 처리"
        case .fullDisk: return "알림 목록과 카카오톡 프로필 사진 읽기"
        case .audio: return "음악 파형 표시"
        }
    }

    /// 시스템 설정의 해당 개인정보 보호 항목
    var settingsURL: URL {
        let anchor: String
        switch self {
        case .accessibility: anchor = "Privacy_Accessibility"
        case .fullDisk: anchor = "Privacy_AllFiles"
        case .audio: anchor = "Privacy_AudioCapture"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }

    /// 허용됐는지. nil이면 지금은 알 수 없음(오디오: 소리를 받아 본 적이 없을 때)
    @MainActor var granted: Bool? {
        switch self {
        case .accessibility:
            return AXIsProcessTrusted()
        case .fullDisk:
            // 알림 기록 파일을 실제로 열어 본다(권한이 없으면 열리지 않는다)
            return FileHandle(forReadingAtPath: usernotedDir + "/db2/db") != nil
        case .audio:
            // macOS는 이 권한 상태를 앱에 알려 주지 않는다. 권한 기록(사용자 TCC.db)도 macOS 27에서는 전체 디스크 접근
            // 권한으로도 열리지 않았다(2026-12-07 확인). 그래서 파형용 소리를 실제로 받아 본 적이 있는지로만 판단한다.
            return AppSettings.shared.heardAudio ? true : nil
        }
    }
}

// MARK: - 설정 화면(탭별)

/// 디스플레이: 화면(알림 센터 여는 방법, 표시 화면, 아일랜드 대기 표시)과 알림 센터 위쪽 줄
/// (2026-12-07 사용자 요청으로 일반에서 나눔)
struct DisplaySettingsView: View {
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        Form {
            Section("화면") {
                Picker("알림 센터 열기", selection: $settings.dashboardOpen) {
                    Text("마우스 오버").tag("hover")
                    Text("클릭").tag("click")
                }
                .pickerStyle(.segmented)
                .buttonBorderShape(.capsule)
                OpenModePreview(mode: settings.dashboardOpen)
                Picker("표시 화면", selection: $settings.displayMode) {
                    ForEach(DisplayMode.allCases) { m in Text(m.label).tag(m) }
                }
                .pickerStyle(.segmented)
                .buttonBorderShape(.capsule)
                if settings.displayMode == .selected {
                    Picker("화면", selection: $settings.displayScreen) {
                        if !ScreenInfo.all.contains(where: { $0.id == settings.displayScreen }) {
                            Text("선택").tag(settings.displayScreen)
                        }
                        ForEach(ScreenInfo.all, id: \.id) { s in Text(s.name).tag(s.id) }
                    }
                }
                // 고른 화면이 내장 화면인지(이름에 "(내장)"이 붙는다). 아직 안 골랐으면 외장 모니터로 보인다.
                DisplayModePreview(mode: settings.displayMode,
                                   selectedBuiltin: ScreenInfo.all.first { $0.id == settings.displayScreen }?.name.hasSuffix("(내장)") ?? false)
                // 노치 없는 화면(외장 모니터)의 아일랜드가 비어 있을 때 보일 것
                Picker(selection: $settings.islandIdle) {
                    ForEach(Island.IdleInfo.allCases) { i in Text(i.label).tag(i) }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("아일랜드 대기 표시")
                        Text("노치 없는 화면의 기본 상태").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .pickerStyle(.segmented)
                .buttonBorderShape(.capsule)
                if settings.islandIdle == .time {
                    Picker("시계 표기", selection: $settings.islandClock) {
                        ForEach(Island.ClockFormat.allCases) { c in Text(c.label).tag(c) }
                    }
                    .pickerStyle(.segmented)
                    .buttonBorderShape(.capsule)
                }
                IdlePreview(info: settings.islandIdle, shape: settings.islandShape, clock: settings.islandClock)
                // 노치 없는 화면의 알약 모양(2026-12-07 상우님: 캡슐 기본, 예전 모양은 스쿼클로 고를 수 있게)
                Picker(selection: $settings.islandShape) {
                    ForEach(Island.Shape.allCases) { s in Text(s.label).tag(s) }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("아일랜드 모양")
                        Text("캡슐은 끝이 둥근 알약, 스쿼클은 끝이 조금 각진 모양").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .pickerStyle(.segmented)
                .buttonBorderShape(.capsule)
                // 전체 화면 앱 위에서는 기본 표시를 숨긴다(2026-12-07 상우님 요청)
                featureToggle("전체 화면에서 숨기기", "전체 화면 앱 위에서는 빈 노치와 아일랜드, 음악, 통화 표시를 숨기고 알림과 OSD만 표시",
                              $settings.fullscreenHide)
            }
            Section("알림 센터") {
                featureToggle("날짜", "왼쪽 위에 오늘 날짜", $settings.dashDate)
                featureToggle("소리 출력", "오른쪽 위에 지금 출력 기기 기호, 눌러서 바꾸기", $settings.dashOutput)
            }
        }
        .settingsForm()
    }
}

/// 일반: 로그인할 때 자동 실행, 버전과 업데이트 확인, 권한
struct GeneralSettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var updater = UpdateChecker.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    /// 권한 상태를 다시 읽게 하는 신호(창이 열려 있는 동안 2초마다)
    @State private var tick = 0
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                Toggle("로그인할 때 자동 실행", isOn: Binding(get: { launchAtLogin }, set: { setLaunchAtLogin($0) }))
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("버전 \(updater.currentVersion)")
                        if !updater.status.isEmpty {
                            Text(updater.status).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button(updater.installing ? "설치 중…" : (updater.checking ? "확인 중…" : "업데이트 확인")) {
                        updater.check(userInitiated: true)
                    }
                    .disabled(updater.checking || updater.installing)
                }
            }
            Section("권한") {
                let _ = tick   // 2초마다 다시 그려 상태를 새로 읽는다
                ForEach(Permission.allCases) { p in PermissionRow(permission: p) }
            }
        }
        .settingsForm()
        .onReceive(timer) { _ in
            tick += 1
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "바꾸지 못했어요: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
        if SMAppService.mainApp.status == .requiresApproval {
            loginError = "시스템 설정 → 일반 → 로그인 항목에서 NotchNoti를 허용해 주세요."
        }
        log("설정: 로그인할 때 자동 실행 = \(launchAtLogin)")
    }
}

/// 알림: 카카오톡, 디스코드별 표시 방식
struct NotificationSettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    /// 위쪽 탭: 카카오톡, 디스코드(2026-12-07 사용자 요청으로 한 화면에 이어 두던 것을 나눔).
    /// (--settings-noti-app discord: 확인용으로 디스코드 탭부터 연다)
    @State private var app: PreviewApp = optionValues("--settings-noti-app").first == "discord" ? .discord : .kakao

    var body: some View {
        VStack(spacing: 0) {
            Picker("앱", selection: $app) {
                Text("카카오톡").tag(PreviewApp.kakao)
                Text("디스코드").tag(PreviewApp.discord)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .buttonBorderShape(.capsule)
            .fixedSize()
            .padding(.top, 14)
            .padding(.bottom, 2)
            Form {
                if app == .kakao { kakao } else { discord }
            }
            .settingsForm()
            .id(app)   // 탭을 바꾸면 스크롤을 맨 위부터
        }
    }

    @ViewBuilder
    private var kakao: some View {
        Section {
            Toggle("알림 표시", isOn: $settings.kakaoOn)
            Group {
                preview(.kakao, sender: settings.kakaoSender, message: settings.kakaoMessage, scope: settings.kakaoScope)
                segmented("보낸 사람", $settings.kakaoSender)
                segmented("메시지", $settings.kakaoMessage)
                scopePicker($settings.kakaoScope, active: settings.kakaoSender != .full || settings.kakaoMessage != .show)
                Toggle("프로필 사진", isOn: $settings.kakaoPhoto)
            }
            .disabled(!settings.kakaoOn)
            .opacity(settings.kakaoOn ? 1 : 0.5)
        }
        NotiCheckSection(app: .kakao)
    }

    @ViewBuilder
    private var discord: some View {
        Section {
            Toggle("알림 표시", isOn: $settings.discordOn)
            Group {
                preview(.discord, sender: settings.discordSender, message: settings.discordMessage, scope: settings.discordScope)
                segmented("보낸 사람", $settings.discordSender)
                segmented("메시지", $settings.discordMessage)
                scopePicker($settings.discordScope, active: settings.discordSender != .full || settings.discordMessage != .show)
            }
            .disabled(!settings.discordOn)
            .opacity(settings.discordOn ? 1 : 0.5)
        }
        NotiCheckSection(app: .discord)
        Section("음성 채널") {
            featureToggle("음성 채널 표시와 제어", "보이스 채널 연결 상태, 마이크와 헤드셋 켜고 끄기, 연결 끊기", $settings.discordVoice)
        }
    }

    /// 지금 고른 설정으로 본 알림: 미리보기(알약)와 알림 센터(카드)에 각각 어떻게 뜨는지
    private func preview(_ app: PreviewApp, sender: SenderMode, message: MessageMode, scope: MaskScope) -> some View {
        NotiPreview(app: app, sender: sender, message: message, scope: scope)
    }

    private func segmented<T: CaseIterable & Hashable & Identifiable>(_ title: String, _ value: Binding<T>) -> some View
        where T.AllCases: RandomAccessCollection, T: LabeledChoice {
        Picker(title, selection: value) {
            ForEach(T.allCases) { v in Text(v.label).tag(v) }
        }
        .pickerStyle(.segmented)
                .buttonBorderShape(.capsule)
    }

    /// 비공개 적용 범위: 보낸 사람이나 메시지가 비공개일 때만 의미가 있어, 둘 다 표시면 흐리게 둔다
    private func scopePicker(_ value: Binding<MaskScope>, active: Bool) -> some View {
        segmented("비공개 적용 범위", value)
            .disabled(!active)
            .opacity(active ? 1 : 0.5)
    }
}

/// 권한 한 줄: 허용됨(초록 체크), 꺼짐(주황 느낌표), 알 수 없음(물음표, 시스템 오디오 녹음만)과 설정 열기 버튼.
/// 일반 → 권한, 음악 → 음악 연동 파형 아래에서 같이 쓴다.
struct PermissionRow: View {
    let permission: Permission
    /// 시스템 오디오 녹음 상태(heardAudio)가 바뀌면 바로 다시 그린다
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        let p = permission
        let state = p.granted
        HStack(spacing: 10) {
            // 아직 모를 때(시스템 오디오 녹음, 소리를 받아 보기 전)는 물음표 대신 파형 기호로 보인다.
            // 물음표는 허용하지 않은 것처럼 보였다(2026-12-07 상우님).
            Image(systemName: state == true ? "checkmark.circle.fill" : (state == false ? "exclamationmark.circle.fill" : "waveform.circle"))
                .foregroundStyle(state == true ? Color.green : (state == false ? Color.orange : Color.secondary))
                .font(.system(size: 15))
            VStack(alignment: .leading, spacing: 2) {
                Text(p.title)
                Text(state == nil ? "음악을 재생하면 확인됨 (macOS가 상태를 알려 주지 않음)" : p.purpose)
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if state == false {
                Button("설정 열기") { NSWorkspace.shared.open(p.settingsURL) }
            } else if state == nil {
                Button("확인하기") { NSWorkspace.shared.open(p.settingsURL) }
            }
        }
    }
}

/// 음악
struct MusicSettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    var body: some View {
        Form {
            Section {
                featureToggle("음악 표시", "재생 정보와 앨범 커버, 파형 표시", $settings.music)
                featureToggle("음악 연동 파형", "실제 소리에 맞춰 파형이 움직임 (시스템 오디오 녹음 권한 필요)", $settings.liveWave)
                    .disabled(!settings.music)
                // 음악 연동 파형을 켜 두면 그 권한 상태를 바로 아래에 보인다(2026-12-07 사용자 요청)
                if settings.music && settings.liveWave {
                    PermissionRow(permission: .audio)
                }
                // 일시정지한 음악을 노치·아일랜드에 얼마나 남겨 둘지(2026-12-08 상우님 요청)
                Picker(selection: $settings.pauseKeep) {
                    ForEach(PauseKeep.allCases) { k in Text(k.label).tag(k) }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("일시정지 후 표시")
                        Text("웹 브라우저 재생은 일시정지 후 다른 앱으로 넘어가면 사라짐").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .pickerStyle(.segmented)
                .buttonBorderShape(.capsule)
                .disabled(!settings.music)
            }
            Section("음악 앱") {
                ForEach(MusicSource.allCases) { src in
                    featureToggle(src.title, src.note, Binding(
                        get: { settings.musicSources[src] ?? src.isOn },
                        set: { settings.musicSources[src] = $0 }))
                }
            }
            .disabled(!settings.music)
            .opacity(settings.music ? 1 : 0.5)
            Section {
                WavePreview(style: settings.waveStyle)
                Picker("파형 모양", selection: $settings.waveStyle) {
                    Text("물결").tag("siri")
                    Text("막대").tag("bars")
                }
                .pickerStyle(.segmented)
                .buttonBorderShape(.capsule)
            }
            .disabled(!settings.music)
            .opacity(settings.music ? 1 : 0.5)
        }
        .settingsForm()
    }
}

/// 시스템 OSD
struct OSDSettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    var body: some View {
        Form {
            // 표시마다 켜기와 그 미리보기를 한 묶음으로 둔다(2026-12-07 사용자 요청)
            Section {
                featureToggle("볼륨", "볼륨 키와 음소거 키를 누를 때 표시", $settings.osdVolume)
                OSDPreview(kind: .volume, on: settings.osdVolume)
            }
            Section {
                featureToggle("밝기", "밝기 키를 누를 때 표시", $settings.osdBrightness)
                OSDPreview(kind: .brightness, on: settings.osdBrightness)
            }
            Section {
                featureToggle("입력 소스", "한/영 전환할 때 표시", $settings.osdInput)
                OSDPreview(kind: .input, on: settings.osdInput)
            }
            Section {
                featureToggle("집중 모드", "집중 모드를 켜고 끌 때 표시하고 시스템 표시는 숨김", $settings.osdFocus)
                OSDPreview(kind: .focus, on: settings.osdFocus)
            }
        }
        .settingsForm()
    }
}

/// 이모지: 패널 켜기와 시스템 fn 키 동작(동작 안 함이어야 시스템 이모지 창이 같이 뜨지 않는다)
struct EmojiSettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @State private var fn = FnKeySetting.current
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                featureToggle("이모지 패널", "fn 키로 이모지 패널 열기", $settings.emoji)
                EmojiPreview(on: settings.emoji, firstTab: settings.emojiFirstTab)
                // 패널을 열 때 처음 보이는 탭(2026-12-07 상우님 요청. 기본 얼굴, 최근 사용도 고를 수 있다)
                Picker("처음 여는 탭", selection: $settings.emojiFirstTab) {
                    Label("최근 사용", systemImage: "clock").tag("recents")
                    ForEach(EmojiData.categories, id: \.id) { c in Label(c.title, systemImage: c.symbol).tag(c.id) }
                }
                .disabled(!settings.emoji)
            }
            Section("fn 키 시스템 동작") {
                let ok = fn == 0
                HStack(spacing: 10) {
                    Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(ok ? Color.green : Color.orange)
                        .font(.system(size: 15))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(FnKeySetting.label(fn))
                        Text(ok ? "노치 이모지 패널만 뜸" : "시스템 이모지 창도 같이 뜸")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !ok {
                        Button("동작 안 함으로 바꾸기") {
                            FnKeySetting.setDoNothing()
                            fn = FnKeySetting.current
                        }
                    }
                }
                HStack {
                    Text("이모지 패널을 끄면 원래 설정으로 되돌림")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("키보드 설정 열기") { NSWorkspace.shared.open(FnKeySetting.keyboardSettingsURL) }
                        .controlSize(.small)
                }
            }
            .disabled(!settings.emoji)
            .opacity(settings.emoji ? 1 : 0.5)
        }
        .settingsForm()
        .onReceive(timer) { _ in fn = FnKeySetting.current }
    }
}

/// 설정 창 왼쪽 목록
enum SettingsPage: String, CaseIterable, Identifiable {
    case general, display, notifications, music, osd, emoji
    var id: Self { self }
    var title: String {
        switch self {
        case .general: return "일반"
        case .display: return "디스플레이"
        case .notifications: return "알림"
        case .music: return "음악"
        case .osd: return "시스템 OSD"
        case .emoji: return "이모지"
        }
    }
    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .display: return "display"
        case .notifications: return "bell.badge"
        case .music: return "music.note"
        case .osd: return "speaker.wave.2"
        case .emoji: return "face.smiling"
        }
    }
}

final class SettingsNav: ObservableObject {
    static let shared = SettingsNav()
    @Published var page: SettingsPage = .general
}

/// 설정 창: 왼쪽 사이드바(일반, 디스플레이, 알림, 음악, 시스템 OSD, 이모지)와 오른쪽 내용. 창 크기는 고정이고 내용은 스크롤한다.
struct SettingsRootView: View {
    @ObservedObject var nav = SettingsNav.shared

    var body: some View {
        NavigationSplitView {
            List(SettingsPage.allCases, selection: Binding(get: { nav.page }, set: { if let p = $0 { nav.page = p } })) { p in
                Label(p.title, systemImage: p.symbol).tag(p)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 170, max: 170)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch nav.page {
                case .general: GeneralSettingsView()
                case .display: DisplaySettingsView()
                case .notifications: NotificationSettingsView()
                case .music: MusicSettingsView()
                case .osd: OSDSettingsView()
                case .emoji: EmojiSettingsView()
                }
            }
            .navigationTitle(nav.page.title)
        }
        .frame(width: SettingsController.size.width, height: SettingsController.size.height)
    }
}

/// 기능 이름과 한 줄 설명(개조식)이 붙은 스위치
func featureToggle(_ title: String, _ note: String, _ on: Binding<Bool>) -> some View {
    Toggle(isOn: on) {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
    }
}

enum PreviewApp { case kakao, discord }

// MARK: - 알림 점검(시스템 알림 설정, 앱 자체 설정 안내)

/// macOS가 앱별로 기억하는 알림 설정(시스템 설정 → 알림)을 읽는다(2026-12-07 사용자 요청).
/// macOS 27은 알림 시스템 폴더 안의 설정 파일(group.com.apple.usernoted.plist)의 "apps" 목록에 앱마다 flags(비트 묶음)와
/// content_visibility(미리보기 보기)를 둔다. (~/Library/Preferences/com.apple.ncprefs.plist는 예전 위치로,
/// 이 Mac에서는 2026년 3월 이후 갱신되지 않은 옛 값이었다.)
/// flags 비트 뜻은 Kolide의 분석(kolide.com/blog/are-your-employees-slack-messages-leaking-while-their-screen-is-locked)을 따랐고
/// 카카오톡, 디스코드의 실제 동작과 맞는 것을 확인했다: 25 알림 허용, 3 배너, 4 알림(사라지지 않음).
/// 미리보기 보기는 기본 설정, 항상, 잠금 해제 시면 되고 안 함만 아니면 된다(상우님). 0은 기본 설정으로 확인했지만
/// 다른 값(항상, 잠금 해제 시, 안 함)이 각각 어떤 숫자인지는 확인하지 못해, 0이 아니면 직접 확인하게 한다.
/// 전체 디스크 접근 권한이 있어야 읽힌다.
struct SystemNotiStatus: Equatable {
    enum Style { case banner, alert, none }
    var allowed: Bool
    var style: Style
    /// 미리보기 보기가 기본 설정(0)인지. 아니면 항상, 잠금 해제 시, 안 함 중 하나인데 어느 것인지는 모른다.
    var previewDefault = true

    static func decode(_ flags: Int, contentVisibility: Int = 0) -> SystemNotiStatus {
        SystemNotiStatus(allowed: (flags >> 25) & 1 == 1,
                         style: (flags >> 3) & 1 == 1 ? .banner : ((flags >> 4) & 1 == 1 ? .alert : .none),
                         previewDefault: contentVisibility == 0)
    }

    enum Reading: Equatable { case ok(SystemNotiStatus), notListed, unreadable }

    static func read(_ bundleID: String) -> Reading {
        let path = usernotedDir + "/Library/Preferences/group.com.apple.usernoted.plist"
        guard let data = FileManager.default.contents(atPath: path),
              let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let apps = root["apps"] as? [[String: Any]] else { return .unreadable }
        guard let app = apps.first(where: { ($0["bundle-id"] as? String)?.lowercased() == bundleID.lowercased() }),
              let flags = (app["flags"] as? NSNumber)?.intValue else { return .notListed }
        return .ok(decode(flags, contentVisibility: (app["content_visibility"] as? NSNumber)?.intValue ?? 0))
    }

    /// 시스템 설정에서 그 앱의 알림 화면을 바로 여는 주소(macOS 27에서 카카오톡, 디스코드 화면이 열리는 것을 확인)
    static func settingsURL(_ bundleID: String) -> URL {
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(bundleID)")!
    }
}

/// 알림 점검 묶음(카카오톡, 디스코드 탭 아래). 무엇부터 할지 보이게 번호 붙은 단계로 나눈다(2026-12-07 상우님 요청).
/// 1단계 macOS 알림 설정은 NotchNoti가 읽어 상태를 보이고(2초마다 다시 읽음), 그다음 단계(앱 자체 설정)는
/// 그 앱의 보호된 폴더에 있어 읽지 않고 어디서 무엇으로 맞출지 안내한다. 단계마다 그 화면을 여는 버튼을 둔다.
struct NotiCheckSection: View {
    let app: PreviewApp
    @State private var reading: SystemNotiStatus.Reading?
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    private var bundleID: String { app == .kakao ? "com.kakao.KakaoTalkMac" : "com.hnc.Discord" }
    /// 시스템 설정의 알림 목록에 보이는 이름
    private var systemName: String { app == .kakao ? "KakaoTalk" : "Discord" }
    private var name: String { app == .kakao ? "카카오톡" : "디스코드" }

    /// 앱 자체 설정 단계: 제목, 가는 길, 맞출 항목(이름, 맞출 값)
    private var appSteps: [(title: String, path: String, items: [(String, String)])] {
        if app == .kakao {
            return [("카카오톡 알림 설정", "카카오톡 → 설정 → 알림",
                     [("알림창", "켬"), ("알림 내용", "보낸 사람 + 메시지")])]
        }
        return [("디스코드 알림 설정", "디스코드 → 사용자 설정(톱니바퀴) → 알림",
                 [("데스크톱 알림 활성화", "켬")]),
                ("서버마다 알림 설정", "알림을 받을 서버 이름 → 알림 설정",
                 [("서버 알림 설정", "모든 메시지"), ("모바일 푸시 알림", "켬")])]
    }

    /// 앱 자체 설정 단계를 줄 목록으로: 단계 머리(item nil), 그 단계의 항목들
    private var appRows: [(id: String, step: Int, item: (String, String)?)] {
        appSteps.enumerated().flatMap { i, step in
            [("s\(i)", i, nil)] + step.items.enumerated().map { j, item in ("s\(i)-\(j)", i, item) }
        }
    }

    var body: some View {
        Section {
            stepHeader(1, "macOS 알림 설정", "시스템 설정 → 알림 → \(systemName)", button: "알림 설정 열기") {
                NSWorkspace.shared.open(SystemNotiStatus.settingsURL(bundleID))
            }
            systemRows
            // 단계 머리와 항목을 한 줄 목록으로 펴서 줄마다 다른 이름(id)을 준다. 단계마다 ForEach를 겹치면 항목 번호(0, 1)가
            // 단계끼리 겹쳐 다른 단계의 항목이 대신 보였다(디스코드 2단계에 3단계 항목이 보임).
            ForEach(appRows, id: \.id) { row in
                if let item = row.item {
                    itemRow(.manual, item.0, item.1)
                } else {
                    stepHeader(row.step + 2, appSteps[row.step].title, appSteps[row.step].path,
                               button: row.step == 0 ? "\(name) 열기" : nil) { openApp() }
                }
            }
        } header: {
            Text("알림 점검")
        } footer: {
            HStack(spacing: 14) {
                legend(.good, "확인됨"); legend(.bad, "바꿔야 함"); legend(.manual, "직접 확인")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .onAppear { check(log: true) }
        .onReceive(timer) { _ in check(log: false) }
    }

    private func openApp() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func check(log shouldLog: Bool) {
        let r = SystemNotiStatus.read(bundleID)
        if shouldLog || r != reading { log("알림 점검(\(name)): \(String(describing: r))") }
        reading = r
    }

    @ViewBuilder
    private var systemRows: some View {
        switch reading {
        case .ok(let st):
            itemRow(st.allowed ? .good : .bad, "알림 허용", st.allowed ? "켬" : "꺼짐, 켜기")
            switch st.style {
            case .banner: itemRow(.good, "알림 스타일", "배너")
            case .alert: itemRow(.bad, "알림 스타일", "알림, 배너로 바꾸기")
            case .none: itemRow(.bad, "알림 스타일", "없음, 배너로 바꾸기")
            }
            if st.previewDefault {
                itemRow(.good, "미리보기 보기", "기본 설정")
            } else {
                itemRow(.manual, "미리보기 보기", "안 함만 아니면 됨")
            }
        case .notListed:
            itemRow(.bad, "알림 목록에 \(systemName)\(app == .kakao ? "이" : "가") 없음", "\(name)\(app == .kakao ? "을" : "를") 켜고 알림을 한 번 받기")
        case .unreadable:
            itemRow(.unknown, "macOS 알림 설정을 읽지 못함", "전체 디스크 접근 권한 필요")
        case nil:
            EmptyView()
        }
    }

    private enum Mark { case good, bad, unknown, manual }

    private func icon(_ mark: Mark) -> some View {
        let symbol: String, color: Color
        switch mark {
        case .good: symbol = "checkmark.circle.fill"; color = .green
        case .bad: symbol = "exclamationmark.circle.fill"; color = .orange
        case .unknown: symbol = "questionmark.circle"; color = .secondary
        case .manual: symbol = "circle.dashed"; color = .secondary
        }
        return Image(systemName: symbol).foregroundStyle(color)
    }

    private func legend(_ mark: Mark, _ text: String) -> some View {
        HStack(spacing: 4) { icon(mark); Text(text) }
    }

    /// 단계 머리: 번호, 제목, 가는 길, 그 화면을 여는 버튼
    private func stepHeader(_ n: Int, _ title: String, _ path: String, button: String?, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Text("\(n)")
                .font(.system(size: 12, weight: .bold).monospacedDigit())
                .foregroundStyle(Color.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.accentColor))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(path).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let button { Button(button, action: action) }
        }
        .padding(.top, n == 1 ? 0 : 6)
    }

    /// 단계 안 항목: 상태 기호, 이름, 오른쪽에 지금 값(자동) 또는 맞출 값(직접 확인)
    private func itemRow(_ mark: Mark, _ title: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            icon(mark).font(.system(size: 14)).frame(width: 22)
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(mark == .bad ? Color.orange : (mark == .manual ? Color.primary : Color.secondary))
                .fontWeight(mark == .manual ? .semibold : .regular)
        }
    }
}

// 알림, 음악, 시스템 OSD 미리보기(움직이는 알약)는 SettingsPreviews.swift에 있다.

extension View {
    /// 설정 항목 공통 모양: 묶음 목록, 좌우 여백 24. 창 크기는 고정이고 넘치면 스크롤한다.
    /// 버튼은 테두리 있는 캡슐(2026-12-07). 처음엔 macOS 27 글래스 버튼(.glass)을 썼는데, 밝은 묶음 목록 위에서는
    /// 바탕이 거의 보이지 않아 글자처럼 보였다(상우님: "설정 열기가 버튼처럼 안 보여").
    func settingsForm() -> some View {
        self.formStyle(.grouped)
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .contentMargins(.horizontal, 4, for: .scrollContent)   // 기본 여백(20)에 더해 모든 항목에서 좌우 24pt
            .contentMargins(.vertical, 12, for: .scrollContent)
    }
}

// MARK: - 메뉴 막대 아이콘과 설정 창

final class SettingsController: NSObject {
    private var statusItem: NSStatusItem?
    private var visibleWatch: NSKeyValueObservation?
    private var window: NSWindow?

    func start() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.notchIcon()
        let menu = NSMenu()
        // 메뉴 항목 앞에 기호를 붙인다(macOS 26부터의 메뉴 모양)
        func menuItem(_ title: String, _ symbol: String, _ action: Selector, _ key: String) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.target = self
            i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            return i
        }
        menu.addItem(menuItem("설정…", "gearshape", #selector(openSettings), ","))
        menu.addItem(menuItem("업데이트 확인…", "arrow.down.circle", #selector(checkUpdates), ""))
        menu.addItem(.separator())
        menu.addItem(menuItem("NotchNoti 종료", "power", #selector(quit), "q"))
        item.menu = menu
        statusItem = item
        // 시스템 설정(메뉴 막대 → 메뉴 막대에서 허용)에서 아이콘을 끄고 켜는 것을 기록한다(아일랜드 위치 문제 점검용)
        visibleWatch = item.observe(\.isVisible, options: [.initial, .new]) { _, change in
            log("메뉴 막대 아이콘: \(change.newValue == true ? "보임" : "숨김")")
            NotificationCenter.default.post(name: AppSettings.changed, object: nil)   // 노치 배치를 다시 계산
        }
    }

    /// 설정 창 크기(고정)
    /// 창 크기(고정). --settings-height <pt>: 확인용 스냅숏에서 아래쪽 항목까지 보이게 창을 높인다
    static let size = NSSize(width: 700, height: optionValues("--settings-height").first.flatMap(Double.init).map { CGFloat($0) } ?? 520)

    /// 설정 창: 왼쪽 사이드바와 오른쪽 내용(스크롤). 창 크기는 바뀌지 않는다.
    @objc func openSettings() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsRootView())
            host.sizingOptions = []
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: Self.size),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.contentViewController = host
            w.setContentSize(Self.size)
            w.toolbarStyle = .unified   // 창 제목은 고른 항목 이름(일반, 알림 …)을 따른다
            // (제목 막대 아래까지 내용을 펼치면(fullSizeContentView) 창 제목이 첫 머리글과 겹쳐 쓰지 않는다.
            //  사이드바 글래스는 NavigationSplitView가 macOS 27에서 알아서 그린다.)
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        // Dock 아이콘이 없는 앱이라 창을 앞으로 가져오려면 앱을 먼저 활성화한다
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func checkUpdates() { UpdateChecker.shared.check(userInitiated: true) }

    /// 메뉴 막대 아이콘: 둥근 사각형(화면) 테두리 안쪽 위 가운데에 노치가 붙어 있는 모양.
    /// 템플릿 이미지라 메뉴 막대가 밝은지 어두운지에 맞춰 색이 바뀐다.
    static func notchIcon() -> NSImage {
        // 화면 테두리: 옆 메뉴 막대 앱(SplitBar)과 같은 박스 19×15.5pt, 모서리 반지름 4pt, 선 1.25pt
        // (2026-12-07 사용자 스크린숏에서, 크기를 아는 예전 NotchNoti 아이콘(16pt rectangle 기호, 18.5×14.5pt)과 견줘 잼.
        //  SF Symbol 크기로는 같은 박스와 모서리가 나오지 않아 직접 그린다)
        let size = NSSize(width: 23, height: 18)
        let box = CGRect(x: 2, y: 1.25, width: 19, height: 15.5)
        // 반지름은 상우님 요청으로 4.5 → 4 → 3.5(2026-12-07) → 4(2026-12-08)
        let line: CGFloat = 1.25, radius: CGFloat = 4
        let img = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.setLineWidth(line)
            let frame = box.insetBy(dx: line / 2, dy: line / 2)
            ctx.addPath(CGPath(roundedRect: frame, cornerWidth: radius - line / 2, cornerHeight: radius - line / 2, transform: nil))
            ctx.strokePath()
            // 노치: 박스 폭의 60%, 높이 3.5pt(2026-12-07: 더 낮고 넓게). 테두리 안쪽 윗변에 붙어 아래로 내려오고,
            // 양 끝은 테두리와 오목하게 이어진다
            let w = (box.width * 0.6).rounded(), h: CGFloat = 3.5
            let notch = CGRect(x: box.midX - w / 2, y: box.minY + line - 0.3, width: w, height: h)
            ctx.addPath(NotchShape(top: 1.1, bottom: 1.6).path(in: notch).cgPath)
            ctx.fillPath()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "NotchNoti"
        return img
    }

    /// 확인용: 설정 창의 몇 번째 탭을 보인다
    func selectTab(_ i: Int) { SettingsNav.shared.page = SettingsPage.allCases[min(max(i, 0), SettingsPage.allCases.count - 1)] }

    /// 확인용: 설정 창 모습을 PNG로 저장한다
    func snapshot(to path: String) {
        // 제목 막대와 도구 막대 탭까지 찍으려고 창 테두리 뷰(contentView의 부모)를 찍는다
        guard let v = window?.contentView?.superview ?? window?.contentView,
              let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

// MARK: - 업데이트 확인과 설치

/// 새 버전이 있는지 확인하고, 있으면 내려받아 앱을 바꿔 끼운 뒤 다시 켠다.
/// 확인 주소는 Info.plist의 NNUpdateFeedURL(build.sh에서 넣는다). 응답은 두 가지 모양을 받는다:
/// - GitHub 최신 릴리스 API(https://api.github.com/repos/<계정>/<저장소>/releases/latest): tag_name, html_url, assets
/// - 직접 둔 JSON: {"version": "0.2", "url": "릴리스 페이지", "zip": "앱 zip 주소"}
/// 앱을 켜면 하루에 한 번 조용히 확인하고(새 버전이 있을 때만 묻는다), 메뉴나 설정에서 직접 확인할 수 있다.
///
/// 설치 순서: zip 내려받기 → 압축 풀기 → 확인(번들 ID가 같은지, 버전이 더 높은지, 서명이 깨지지 않았는지)
/// → 지금 앱 자리에 바꿔 끼우기 → 이 앱이 끝나면 새 앱 켜기. 하나라도 실패하면 지금 앱은 그대로 두고 릴리스 페이지를 연다.
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()
    @Published var checking = false
    @Published var installing = false
    /// 마지막 확인 결과나 설치 진행 상황(설정 창에 보인다)
    @Published var status = ""

    struct Release {
        let version: String
        let page: URL?
        let zip: URL?
    }

    var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    /// 개발용 --update-feed <주소>가 있으면 그 주소를 쓴다(설치 확인용, file:// 허용)
    private var feedOverride: URL? { optionValues("--update-feed").first.flatMap(URL.init(string:)) }
    private var feedURL: URL? {
        if let o = feedOverride { return o }
        guard let s = Bundle.main.infoDictionary?["NNUpdateFeedURL"] as? String, !s.isEmpty else { return nil }
        return URL(string: s)
    }
    private let lastCheckKey = "update.lastCheck"
    private var progressObservation: NSKeyValueObservation?

    /// 앱을 켤 때: 하루가 지났으면 조용히 확인한다(개발용 --update-now: 바로 확인하고 묻지 않고 설치)
    func checkDailyInBackground() {
        if args.contains("--update-now") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.check(userInitiated: false, autoInstall: true) }
            return
        }
        let last = UserDefaults.standard.object(forKey: lastCheckKey) as? Date ?? .distantPast
        guard feedURL != nil, Date().timeIntervalSince(last) > 24 * 3600 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { self.check(userInitiated: false) }
    }

    func check(userInitiated: Bool, autoInstall: Bool = false) {
        guard !checking, !installing else { return }
        guard let url = feedURL else {
            status = "업데이트 주소가 설정되지 않음"
            if userInitiated { alert("업데이트 주소가 설정되지 않았어요.") }
            return
        }
        checking = true
        status = "확인 중"
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("NotchNoti", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, error in
            DispatchQueue.main.async {
                self.checking = false
                UserDefaults.standard.set(Date(), forKey: self.lastCheckKey)
                guard error == nil, let data, let rel = Self.parse(data) else {
                    self.status = "확인하지 못함"
                    log("업데이트 확인 실패: \(error?.localizedDescription ?? "응답을 읽지 못함")")
                    if userInitiated { self.alert("업데이트를 확인하지 못했어요.") }
                    return
                }
                log("업데이트 확인: 지금 \(self.currentVersion), 최신 \(rel.version), zip \(rel.zip != nil)")
                guard Self.isNewer(rel.version, than: self.currentVersion) else {
                    self.status = "최신 버전"
                    if userInitiated { self.alert("최신 버전이에요. (\(self.currentVersion))") }
                    return
                }
                self.status = "새 버전 \(rel.version) 있음"
                if autoInstall { self.install(rel); return }
                self.offer(rel)
            }
        }.resume()
    }

    /// 새 버전이 있다고 알리고, 설치할지 묻는다
    private func offer(_ rel: Release) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "새 버전 \(rel.version)이 있어요. (지금 \(currentVersion))"
        if rel.zip != nil {
            a.informativeText = "내려받아 설치한 뒤 NotchNoti를 다시 켭니다.\n설치 뒤 손쉬운 사용 같은 권한을 다시 켜야 할 수 있어요."
            a.addButton(withTitle: "설치")
            a.addButton(withTitle: "나중에")
            if rel.page != nil { a.addButton(withTitle: "변경 사항 보기") }
            switch a.runModal() {
            case .alertFirstButtonReturn: install(rel)
            case .alertThirdButtonReturn: if let p = rel.page { NSWorkspace.shared.open(p) }
            default: break
            }
        } else {
            // 내려받을 앱 파일이 릴리스에 없으면 예전처럼 릴리스 페이지를 연다
            a.addButton(withTitle: "다운로드 페이지 열기")
            a.addButton(withTitle: "나중에")
            if a.runModal() == .alertFirstButtonReturn, let p = rel.page { NSWorkspace.shared.open(p) }
        }
    }

    // MARK: 설치

    private func install(_ rel: Release) {
        guard let zip = rel.zip, allowed(zip) else { fail("내려받을 주소가 올바르지 않아요.", rel); return }
        // 바꿔 끼울 자리: 격리 실행 중이면 원래 자리, 아니면 지금 앱 자리
        let appURL = Self.installLocation()
        log("업데이트 설치: 앱 자리 \(Self.locationKind(appURL))")
        installing = true
        status = "내려받는 중"
        log("업데이트 설치: \(rel.version) 내려받기 시작")
        var req = URLRequest(url: zip, timeoutInterval: 60)
        req.setValue("NotchNoti", forHTTPHeaderField: "User-Agent")
        let task = URLSession.shared.downloadTask(with: req) { tmp, response, error in
            // 임시 파일은 이 블록이 끝나면 지워지므로 바로 옮겨 둔다
            var work: URL?
            var zipFile: URL?
            if let tmp, error == nil, (response as? HTTPURLResponse).map({ $0.statusCode == 200 }) ?? true {
                // 같은 볼륨의 임시 폴더(바꿔 끼우기가 빠르고 안전하다). 만들 수 없으면 일반 임시 폴더.
                work = (try? FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                     appropriateFor: appURL, create: true))
                    ?? {
                        let d = FileManager.default.temporaryDirectory.appendingPathComponent("NotchNotiUpdate-\(UUID().uuidString)")
                        return (try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)) != nil ? d : nil
                    }()
                if let work {
                    let dst = work.appendingPathComponent("update.zip")
                    if (try? FileManager.default.moveItem(at: tmp, to: dst)) != nil { zipFile = dst }
                }
            }
            DispatchQueue.main.async {
                self.progressObservation = nil
                guard let work, let zipFile else {
                    log("업데이트 설치: 내려받기 실패 \(error?.localizedDescription ?? "응답 오류")")
                    self.finishFailed("내려받지 못했어요.", rel, work); return
                }
                self.status = "설치 중"
                DispatchQueue.global(qos: .userInitiated).async {
                    let result = Self.prepare(zipFile, in: work, expect: rel.version)
                    DispatchQueue.main.async {
                        switch result {
                        case .failure(let why):
                            log("업데이트 설치: 확인 실패 \(why.text)")
                            self.finishFailed(why.text, rel, work)
                        case .success(let newApp):
                            self.swapAndRelaunch(newApp, work: work, rel: rel)
                        }
                    }
                }
            }
        }
        progressObservation = task.progress.observe(\.fractionCompleted) { [weak self] p, _ in
            let pct = Int(p.fractionCompleted * 100)
            DispatchQueue.main.async {
                guard let self, self.installing, self.status.hasPrefix("내려받는 중") else { return }
                self.status = "내려받는 중 \(pct)%"
            }
        }
        task.resume()
    }

    struct Failure: Error { let text: String }

    /// 압축을 풀고 새 앱이 맞는지 확인한다(백그라운드)
    private static func prepare(_ zip: URL, in work: URL, expect version: String) -> Result<URL, Failure> {
        let out = work.appendingPathComponent("unzipped")
        guard run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path]) == 0 else { return .failure(Failure(text: "압축을 풀지 못했어요.")) }
        let items = (try? FileManager.default.contentsOfDirectory(at: out, includingPropertiesForKeys: nil)) ?? []
        guard let app = items.first(where: { $0.pathExtension == "app" }),
              let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) else {
            return .failure(Failure(text: "내려받은 파일에 앱이 없어요."))
        }
        guard info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else {
            return .failure(Failure(text: "내려받은 앱이 NotchNoti가 아니에요."))
        }
        let v = info["CFBundleShortVersionString"] as? String ?? "0"
        guard v == version, isNewer(v, than: shared.currentVersion) else {
            return .failure(Failure(text: "내려받은 앱의 버전(\(v))이 맞지 않아요."))
        }
        // 새 버전이 이 Mac의 macOS에서 켜지는지(최소 버전을 올린 버전을 낮은 macOS에 설치하면 켜지지 않는다)
        if let need = info["LSMinimumSystemVersion"] as? String, !osSatisfies(need) {
            let os = ProcessInfo.processInfo.operatingSystemVersion
            return .failure(Failure(text: "새 버전은 macOS \(need) 이상이 필요해요(이 Mac은 \(os.majorVersion).\(os.minorVersion))."))
        }
        // 서명이 깨지지 않았는지(내려받는 동안 바뀌거나 망가지지 않았는지)
        guard run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]) == 0 else {
            return .failure(Failure(text: "내려받은 앱의 서명을 확인하지 못했어요."))
        }
        // 인터넷에서 받은 표시가 붙어 있으면 지운다(붙어 있으면 다시 켤 때 확인 창이 뜬다)
        _ = run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", app.path])
        return .success(app)
    }

    /// 지금 앱 자리에 새 앱을 넣고, 이 앱이 끝나면 새 앱을 켠다
    private func swapAndRelaunch(_ newApp: URL, work: URL, rel: Release) {
        let appURL = Self.installLocation()
        let fm = FileManager.default
        if fm.isWritableFile(atPath: appURL.deletingLastPathComponent().path), fm.isWritableFile(atPath: appURL.path) {
            do {
                // 같은 볼륨 안에서 바꿔 끼운다(이전 앱은 지워진다). 실행 중인 프로그램은 이미 메모리에 올라와 있어 계속 돈다.
                _ = try fm.replaceItemAt(appURL, withItemAt: newApp)
            } catch {
                log("업데이트 설치: 바꿔 끼우기 실패 \(error.localizedDescription)")
                finishFailed("앱을 바꿔 끼우지 못했어요.", rel, work); return
            }
        } else {
            // 앱이 있는 폴더에 쓸 수 없으면(응용 프로그램 폴더에 관리자만 쓸 수 있는 계정 등) macOS 관리자 암호 창을 띄워 바꿔 끼운다
            status = "관리자 암호 기다리는 중"
            switch Self.adminReplace(newApp, at: appURL) {
            case .success: break
            case .failure(let why):
                log("업데이트 설치: 관리자 권한 바꿔 끼우기 실패 \(why.text)")
                finishFailed(why.text, rel, work); return
            }
        }
        try? FileManager.default.removeItem(at: work)
        log("업데이트 설치: \(rel.version) 설치 완료, 다시 켬")
        status = "다시 켜는 중"
        guard Self.relaunch(appURL) else {
            installing = false
            alert("설치했어요. NotchNoti를 직접 다시 켜 주세요.")
            return
        }
    }

    /// 이 앱이 완전히 끝난 뒤 그 자리의 앱을 켜는 작은 셸을 띄우고(이 앱이 끝나도 남아 있다) 이 앱을 끝낸다
    @discardableResult
    static func relaunch(_ appURL: URL) -> Bool {
        let pid = ProcessInfo.processInfo.processIdentifier
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while /bin/kill -0 \(pid) 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$0\"", appURL.path]
        do { try p.run() } catch {
            log("다시 켜기 준비 실패 \(error.localizedDescription)")
            return false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
        return true
    }

    /// 바꿔 끼울 앱 자리. 내려받은 앱을 다운로드 폴더 등에서 바로 열면 macOS가 읽기 전용 임시 위치로 옮겨 실행하는데
    /// (격리 실행, App Translocation), 그때는 그 임시 위치가 아니라 원래 자리를 바꾼다.
    static func installLocation() -> URL {
        let url = Bundle.main.bundleURL
        guard url.path.contains("/AppTranslocation/"), let original = translocatedOriginal(url) else { return url }
        return original
    }

    /// 격리 실행 중인 앱의 원래 자리(Security 프레임워크의 SecTranslocateCreateOriginalPathForURL, 헤더에 없어 이름으로 찾는다)
    static func translocatedOriginal(_ url: URL) -> URL? {
        guard let h = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
              let sym = dlsym(h, "SecTranslocateCreateOriginalPathForURL") else { return nil }
        typealias Fn = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        let f = unsafeBitCast(sym, to: Fn.self)
        return f(url as CFURL, nil)?.takeRetainedValue() as URL?
    }

    /// 로그용 앱 자리 종류(경로에는 사용자 이름이 들어 있어 남기지 않는다)
    static func locationKind(_ target: URL) -> String {
        let fm = FileManager.default
        let translocated = Bundle.main.bundleURL.path.contains("/AppTranslocation/")
        let writable = fm.isWritableFile(atPath: target.deletingLastPathComponent().path) && fm.isWritableFile(atPath: target.path)
        let place = target.path.hasPrefix("/Applications/") ? "응용 프로그램 폴더" : "그 밖의 폴더"
        return "\(place), 격리 실행 \(translocated ? "예" : "아니오"), 쓰기 \(writable ? "가능" : "불가")"
    }

    /// 관리자 권한으로 앱을 바꿔 끼운다(macOS 암호 창). 새 앱을 옆에 복사한 뒤 이전 앱과 바꾸고, 소유자를 이 사용자로 돌려 둔다.
    static func adminReplace(_ newApp: URL, at target: URL) -> Result<Void, Failure> {
        func lit(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        let staging = target.path + ".update"
        let script = """
        set src to \(lit(newApp.path))
        set dst to \(lit(target.path))
        set stg to \(lit(staging))
        do shell script "/bin/rm -rf " & quoted form of stg & " && /usr/bin/ditto " & quoted form of src & " " & quoted form of stg & " && /usr/sbin/chown -R \(getuid()) " & quoted form of stg & " && /bin/rm -rf " & quoted form of dst & " && /bin/mv " & quoted form of stg & " " & quoted form of dst with administrator privileges
        """
        var err: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&err)
        guard let err else { return .success(()) }
        let code = (err[NSAppleScript.errorNumber] as? Int) ?? 0
        return .failure(Failure(text: code == -128 ? "관리자 암호 입력을 취소했어요." : "관리자 권한으로 앱을 바꿔 끼우지 못했어요."))
    }

    private func finishFailed(_ text: String, _ rel: Release, _ work: URL?) {
        if let work { try? FileManager.default.removeItem(at: work) }
        installing = false
        fail(text, rel)
    }

    /// 자동 설치에 실패하면 지금 앱은 그대로 두고, 릴리스 페이지에서 직접 받을 수 있게 안내한다
    private func fail(_ text: String, _ rel: Release) {
        status = "설치하지 못함"
        if args.contains("--update-now") { log("업데이트 설치 실패: \(text)"); return }
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "업데이트를 설치하지 못했어요."
        a.informativeText = text + "\n릴리스 페이지에서 직접 받을 수 있어요."
        a.addButton(withTitle: "다운로드 페이지 열기")
        a.addButton(withTitle: "닫기")
        if a.runModal() == .alertFirstButtonReturn, let p = rel.page { NSWorkspace.shared.open(p) }
    }

    /// 내려받을 주소는 GitHub(https)만 받는다. 개발용 --update-feed를 쓸 때만 내 Mac의 파일(file://)도 받는다.
    private func allowed(_ url: URL) -> Bool {
        if url.isFileURL { return feedOverride != nil }
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return host == "github.com" || host.hasSuffix(".githubusercontent.com")
    }

    @discardableResult
    private static func run(_ tool: String, _ arguments: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    // MARK: 응답 읽기

    private static func parse(_ data: Data) -> Release? {
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let tag = j["tag_name"] as? String {
            let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            // 릴리스 첨부 파일 중 NotchNoti로 시작하는 zip
            let assets = j["assets"] as? [[String: Any]] ?? []
            let zip = assets.first { a in
                let name = a["name"] as? String ?? ""
                return name.hasPrefix("NotchNoti") && name.hasSuffix(".zip")
            }?["browser_download_url"] as? String
            return Release(version: v, page: (j["html_url"] as? String).flatMap(URL.init(string:)),
                           zip: zip.flatMap(URL.init(string:)))
        }
        if let v = j["version"] as? String {
            return Release(version: v, page: (j["url"] as? String).flatMap(URL.init(string:)),
                           zip: (j["zip"] as? String).flatMap(URL.init(string:)))
        }
        return nil
    }

    /// "0.10" > "0.9"처럼 점으로 나눈 숫자를 앞에서부터 비교한다
    /// 이 Mac의 macOS가 "27.0" 같은 최소 버전 이상인지
    static func osSatisfies(_ minimum: String) -> Bool {
        let p = minimum.split(separator: ".").map { Int($0) ?? 0 }
        let v = OperatingSystemVersion(majorVersion: p.count > 0 ? p[0] : 0, minorVersion: p.count > 1 ? p[1] : 0,
                                       patchVersion: p.count > 2 ? p[2] : 0)
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(v)
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    private func alert(_ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = text
        a.addButton(withTitle: "확인")
        a.runModal()
    }
}

// MARK: - 응용 프로그램 폴더로 옮기기

/// 처음 켰을 때 앱이 응용 프로그램 폴더 밖(다운로드 폴더 등)에 있으면 옮길지 묻는다.
/// 다운로드 폴더에서 바로 연 앱은 macOS가 읽기 전용 임시 위치에서 실행해(격리 실행) 앱 안 업데이트가 앱을 바꿔 끼울 수 없고,
/// 권한 목록에도 임시 위치의 앱으로 올라가 헷갈린다. 옮기면 원래 자리의 앱은 휴지통으로 보내고 응용 프로그램 폴더의 앱을 다시 켠다.
/// 개발용: --no-move(묻지 않음), --move-to <폴더>(응용 프로그램 폴더 대신), --move-yes(묻지 않고 옮김)
enum AppMover {
    private static let dontAskKey = "move.dontAsk"

    /// 옮기기로 해서 이 앱을 끝낼 참이면 true(앱 시작을 더 진행하지 않는다)
    static func offerMoveIfNeeded() -> Bool {
        let source = UpdateChecker.installLocation()   // 격리 실행 중이면 원래 자리
        let destDir = optionValues("--move-to").first ?? "/Applications"
        let inApps = source.path.hasPrefix(destDir + "/") || source.path.hasPrefix(NSHomeDirectory() + "/Applications/")
        if inApps || args.contains("--no-move") || UserDefaults.standard.bool(forKey: dontAskKey) { return false }
        // 개발 빌드(저장소의 build 폴더 안, 위쪽 폴더에 build.sh가 있음)는 묻지 않는다
        var dir = source.deletingLastPathComponent()
        for _ in 0..<3 {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("build.sh").path) { return false }
            dir = dir.deletingLastPathComponent()
        }
        if !args.contains("--move-yes") {
            NSApp.activate(ignoringOtherApps: true)
            let a = NSAlert()
            a.messageText = "NotchNoti를 응용 프로그램 폴더로 옮길까요?"
            a.informativeText = "응용 프로그램 폴더에 있어야 업데이트를 자동으로 설치할 수 있어요."
            a.addButton(withTitle: "옮기기")
            a.addButton(withTitle: "나중에")
            a.showsSuppressionButton = true
            a.suppressionButton?.title = "다시 묻지 않기"
            let answer = a.runModal()
            if a.suppressionButton?.state == .on { UserDefaults.standard.set(true, forKey: dontAskKey) }
            guard answer == .alertFirstButtonReturn else { return false }
        }
        let dest = URL(fileURLWithPath: destDir).appendingPathComponent("NotchNoti.app")
        log("앱 옮기기: \(UpdateChecker.locationKind(source)) → \(destDir == "/Applications" ? "응용 프로그램 폴더" : "지정 폴더")")
        let fm = FileManager.default
        if fm.isWritableFile(atPath: destDir), !fm.fileExists(atPath: dest.path) || fm.isWritableFile(atPath: dest.path) {
            do {
                if fm.fileExists(atPath: dest.path) { try fm.trashItem(at: dest, resultingItemURL: nil) }   // 이전 버전은 휴지통으로
                try fm.copyItem(at: source, to: dest)
            } catch {
                log("앱 옮기기 실패: \(error.localizedDescription)")
                failAlert("응용 프로그램 폴더로 옮기지 못했어요."); return false
            }
        } else {
            // 응용 프로그램 폴더에 쓸 수 없는 계정이면 macOS 관리자 암호 창으로 옮긴다
            if case .failure(let why) = UpdateChecker.adminReplace(source, at: dest) {
                log("앱 옮기기 실패(관리자 권한): \(why.text)")
                failAlert(why.text); return false
            }
        }
        // 이미 이 앱을 열기로 허락했으므로 인터넷에서 받은 표시를 지워, 옮긴 앱이 다시 격리 실행되지 않게 한다
        let x = Process()
        x.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        x.arguments = ["-dr", "com.apple.quarantine", dest.path]
        try? x.run(); x.waitUntilExit()
        // 원래 자리의 앱은 휴지통으로(못 보내도 옮긴 앱은 그대로 쓴다)
        try? fm.trashItem(at: source, resultingItemURL: nil)
        log("앱 옮기기 완료, 옮긴 앱을 켬")
        return UpdateChecker.relaunch(dest)
    }

    private static func failAlert(_ text: String) {
        if args.contains("--move-yes") { return }
        let a = NSAlert()
        a.messageText = text
        a.informativeText = "Finder에서 NotchNoti를 응용 프로그램 폴더로 끌어다 놓아 주세요."
        a.addButton(withTitle: "확인")
        a.runModal()
    }
}
