// Settings.swift: 배포용 설정. 메뉴 막대 아이콘(설정…, 업데이트 확인…, 종료), 설정 창(일반, 기능, 권한), 업데이트 확인.
//
// 기능 켜기·끄기는 UserDefaults에 저장하고, 각 기능은 일이 생길 때마다(키를 누를 때, 배너가 뜰 때 등) 값을 읽어서
// 바꾸는 즉시 반영된다. 개발용 명령줄 옵션(--no-emoji 등)은 그대로 남아 있고, 있으면 설정보다 우선한다.

import Cocoa
import SwiftUI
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
    @Published var kakaoPhoto: Bool { didSet { save("kakao.photo", kakaoPhoto) } }
    @Published var discordOn: Bool { didSet { save("discord.on", discordOn) } }
    @Published var discordSender: SenderMode { didSet { save("discord.sender", discordSender.rawValue) } }
    @Published var discordMessage: MessageMode { didSet { save("discord.message", discordMessage.rawValue) } }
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
    /// 음악 연동 파형: 실제 소리에 맞춰 움직이기(끄면 소리를 받지 않고 일정하게 움직인다)
    @Published var liveWave: Bool { didSet { save("music.liveWave", liveWave) } }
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
    static func senderMode(_ key: String) -> SenderMode {
        SenderMode(rawValue: string("\(key).sender", key == "discord" ? "first" : "full")) ?? .full
    }
    static func messageMode(_ key: String) -> MessageMode {
        MessageMode(rawValue: string("\(key).message", key == "discord" ? "hide" : "show")) ?? .show
    }
    static var musicOn: Bool { isOn("feature.music") }
    static var emojiOn: Bool { isOn("feature.emoji") }

    /// 시스템 오디오 녹음 권한은 확인하는 공개 방법이 없어, 파형용 소리를 실제로 받아 본 적이 있는지로 판단한다
    @Published var heardAudio = false

    private init() {
        waveStyle = Self.string("music.wave", "siri")
        displayMode = DisplayMode.current
        displayScreen = Self.string("display.screen", "")
        dashboardOpen = Self.string("dashboard.open", "hover")
        musicSources = Dictionary(uniqueKeysWithValues: MusicSource.allCases.map { ($0, $0.isOn) })
        kakaoOn = Self.isOn("kakao.on")
        kakaoSender = Self.senderMode("kakao")
        kakaoMessage = Self.messageMode("kakao")
        kakaoPhoto = Self.isOn("kakao.photo")
        discordOn = Self.isOn("discord.on")
        discordSender = Self.senderMode("discord")
        discordMessage = Self.messageMode("discord")
        discordVoice = Self.isOn("discord.voice")
        music = Self.isOn("feature.music")
        liveWave = Self.isOn("music.liveWave")
        osdVolume = Self.isOn("osd.volume")
        osdBrightness = Self.isOn("osd.brightness")
        osdInput = Self.isOn("osd.input")
        osdFocus = Self.isOn("osd.focus")
        emoji = Self.isOn("feature.emoji")
    }

    private func save(_ key: String, _ v: Any) {
        d.set(v, forKey: key)
        log("설정: \(key) = \(v)")
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }
}

// MARK: - 알림 표시 방식(앱별)

/// 보낸 사람 표시: 그대로, 첫 글자만, 숨김
enum SenderMode: String, CaseIterable, Identifiable {
    case full, first, hidden
    var id: Self { self }
    var label: String {
        switch self { case .full: return "그대로"; case .first: return "첫 글자"; case .hidden: return "숨김" }
    }
}

/// 메시지 표시: 그대로, 숨김("새로운 메시지")
enum MessageMode: String, CaseIterable, Identifiable {
    case show, hide
    var id: Self { self }
    var label: String { self == .show ? "그대로" : "숨김" }
}

/// 앱별 설정에 따라 알림의 보낸 사람, 메시지, 프로필 사진을 바꾼 사본을 만든다(인라인과 대시보드 목록에 같이 쓴다).
enum NotiPrivacy {
    /// 카카오톡 보낸 사람 이름을 인라인에 보여 줄 최대 글자 수(더 길면 "…")
    static let kakaoInlineLimit = 7

    static func apply(_ item: NotiItem, inline: Bool) -> NotiItem {
        guard let key = AppSettings.appKey(item.bundleID) else { return item }
        // 디스코드 제목은 "보낸 사람 (#채널, 서버)" 형태라 보낸 사람 이름만 떼어 첫 글자를 쓴다
        let sender = key == "discord" ? (item.title.components(separatedBy: " (").first ?? item.title) : item.title
        var title: String
        switch AppSettings.senderMode(key) {
        case .full:
            title = item.title
            if inline, key == "kakao", title.count > kakaoInlineLimit {
                title = String(title.prefix(kakaoInlineLimit)) + "…"
            }
        case .first:
            title = sender.first.map(String.init) ?? ""
        case .hidden:
            title = inline ? "" : item.appName   // 목록에서는 빈 줄 대신 앱 이름
        }
        let emojiOnly = isEmojiOnly(item.body)
        let body: String
        switch AppSettings.messageMode(key) {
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
            return AppSettings.shared.heardAudio ? true : nil
        }
    }
}

// MARK: - 설정 화면(탭별)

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
                    Button(updater.checking ? "확인 중…" : "업데이트 확인") { updater.check(userInitiated: true) }
                        .disabled(updater.checking)
                }
            }
            Section("화면") {
                Picker("대시보드 열기", selection: $settings.dashboardOpen) {
                    Text("노치에 마우스 올리기").tag("hover")
                    Text("노치 자리 클릭").tag("click")
                }
                Picker("노치를 띄울 화면", selection: $settings.displayMode) {
                    ForEach(DisplayMode.allCases) { m in Text(m.label).tag(m) }
                }
                if settings.displayMode == .selected {
                    Picker("화면", selection: $settings.displayScreen) {
                        if !ScreenInfo.all.contains(where: { $0.id == settings.displayScreen }) {
                            Text("고르세요").tag(settings.displayScreen)
                        }
                        ForEach(ScreenInfo.all, id: \.id) { s in Text(s.name).tag(s.id) }
                    }
                }
            }
            Section("권한") {
                ForEach(Permission.allCases) { p in permissionRow(p) }
            }
        }
        .settingsForm()
        .onReceive(timer) { _ in
            tick += 1
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func permissionRow(_ p: Permission) -> some View {
        let state = p.granted
        _ = tick   // 2초마다 다시 그려 상태를 새로 읽는다
        return HStack(spacing: 10) {
            Image(systemName: state == true ? "checkmark.circle.fill" : (state == false ? "exclamationmark.circle.fill" : "questionmark.circle"))
                .foregroundStyle(state == true ? Color.green : (state == false ? Color.orange : Color.secondary))
                .font(.system(size: 15))
            VStack(alignment: .leading, spacing: 2) {
                Text(p.title)
                Text(p.purpose).font(.caption).foregroundStyle(.secondary)
            }
            .help(state == nil ? "스포티파이를 재생하면 허용 여부가 확인돼요" : "")
            Spacer()
            if state != true {
                Button("설정 열기") { NSWorkspace.shared.open(p.settingsURL) }
            }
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

    var body: some View {
        Form {
            Section("카카오톡") {
                Toggle("알림 표시", isOn: $settings.kakaoOn)
                Group {
                    senderCards(.kakao, $settings.kakaoSender, message: settings.kakaoMessage)
                    messageCards(.kakao, $settings.kakaoMessage, sender: settings.kakaoSender)
                    Toggle("프로필 사진", isOn: $settings.kakaoPhoto)
                }
                .disabled(!settings.kakaoOn)
                .opacity(settings.kakaoOn ? 1 : 0.5)
            }
            Section("디스코드") {
                Toggle("알림 표시", isOn: $settings.discordOn)
                Group {
                    senderCards(.discord, $settings.discordSender, message: settings.discordMessage)
                    messageCards(.discord, $settings.discordMessage, sender: settings.discordSender)
                }
                .disabled(!settings.discordOn)
                .opacity(settings.discordOn ? 1 : 0.5)
            }
            Section("디스코드 음성") {
                featureToggle("음성 채널 표시와 제어", "보이스 채널 연결 상태, 마이크와 헤드셋 켜고 끄기, 연결 끊기", $settings.discordVoice)
            }
        }
        .settingsForm()
    }

    private func senderCards(_ app: PreviewApp, _ value: Binding<SenderMode>, message: MessageMode) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("보낸 사람")
            ChoiceCards(options: SenderMode.allCases, selection: value, label: { $0.label }) { mode in
                NotiPreview(app: app, sender: mode, message: message)
            }
        }
        .padding(.vertical, 2)
    }

    private func messageCards(_ app: PreviewApp, _ value: Binding<MessageMode>, sender: SenderMode) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("메시지")
            ChoiceCards(options: MessageMode.allCases, selection: value, label: { $0.label }) { mode in
                NotiPreview(app: app, sender: sender, message: mode)
            }
        }
        .padding(.vertical, 2)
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
                VStack(alignment: .leading, spacing: 8) {
                    Text("파형 모양")
                    ChoiceCards(options: ["siri", "bars"], selection: $settings.waveStyle,
                                label: { $0 == "siri" ? "물결" : "막대" }) { style in
                        WavePreview(style: style)
                    }
                }
                .padding(.vertical, 2)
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
            Section {
                featureToggle("볼륨", "볼륨 키와 음소거 키를 누를 때 표시", $settings.osdVolume)
                featureToggle("밝기", "밝기 키를 누를 때 표시", $settings.osdBrightness)
                featureToggle("입력 소스", "한/영 전환할 때 표시", $settings.osdInput)
                featureToggle("집중 모드", "집중 모드를 켜고 끌 때 표시하고 시스템 표시는 숨김", $settings.osdFocus)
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
            Section { featureToggle("이모지 패널", "fn 키로 이모지 패널 열기", $settings.emoji) }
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
    case general, notifications, music, osd, emoji
    var id: Self { self }
    var title: String {
        switch self {
        case .general: return "일반"
        case .notifications: return "알림"
        case .music: return "음악"
        case .osd: return "시스템 OSD"
        case .emoji: return "이모지"
        }
    }
    var symbol: String {
        switch self {
        case .general: return "gearshape"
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

/// 설정 창: 왼쪽 사이드바(일반, 알림, 음악, 시스템 OSD, 이모지)와 오른쪽 내용. 창 크기는 고정이고 내용은 스크롤한다.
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

/// 미리보기 그림이 있는 선택 카드 묶음. 고른 카드는 강조 테두리.
struct ChoiceCards<T: Hashable, Preview: View>: View {
    let options: [T]
    @Binding var selection: T
    let label: (T) -> String
    @ViewBuilder let preview: (T) -> Preview
    @State private var pressed: T?

    var body: some View {
        HStack(spacing: 10) {
            ForEach(options, id: \.self) { o in
                let on = o == selection
                VStack(spacing: 6) {
                    preview(o)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                    Text(label(o))
                        .font(.caption)
                        .foregroundStyle(on ? Color.primary : Color.secondary)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(on ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: on ? 2 : 1))
                .scaleEffect(pressed == o ? 0.96 : 1)
                .contentShape(Rectangle())
                .onTapGesture {
                    // 고른 카드의 테두리와 글자 색이 부드럽게 옮겨 가고, 누른 카드가 살짝 눌렸다 돌아온다
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) { pressed = o }
                    withAnimation(.easeOut(duration: 0.2)) { selection = o }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { pressed = nil }
                    }
                }
            }
        }
    }
}

enum PreviewApp { case kakao, discord }

/// 노치 인라인 알림 미리보기(작은 검은 노치에 앱 아이콘, 보낸 사람, 메시지)
struct NotiPreview: View {
    let app: PreviewApp
    let sender: SenderMode
    let message: MessageMode

    var body: some View {
        let name = app == .kakao ? "홍길동" : "친구 (#일반)"
        let shownName: String = {
            switch sender {
            case .full: return name
            case .first: return String(name.prefix(1))
            case .hidden: return ""
            }
        }()
        let text = message == .show ? (app == .kakao ? "내일 봐요" : "안녕") : "새로운 메시지"
        HStack(spacing: 4) {
            Image(nsImage: appIcon(app == .kakao ? "com.kakao.KakaoTalkMac" : "com.hnc.Discord"))
                .resizable()
                .frame(width: 13, height: 13)
            Text(shownName)
                .font(.system(size: 8.5, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(text)
                .font(.system(size: 8.5))
                .foregroundStyle(Color.white.opacity(0.75))
                .lineLimit(1)
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 6)
        .frame(height: 24)
        .background(NotchShape(top: 3, bottom: 8).fill(Color.black).padding(.horizontal, -NotchShape.earWidth(3)))
        .padding(.horizontal, NotchShape.earWidth(3))
    }
}

/// 파형 모양 미리보기(움직이는 실제 파형)
struct WavePreview: View {
    let style: String
    private let levels = AudioLevels()
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black)
            if style == "bars" {
                MusicBars(playing: true, levels: levels, tint: Color(red: 0.93, green: 0.27, blue: 0.36), box: 28)
            } else {
                SiriWave(playing: true, levels: levels, tint: Color(red: 0.93, green: 0.27, blue: 0.36), box: 28)
            }
        }
        .frame(width: 64, height: 40)
    }
}

extension View {
    /// 설정 항목 공통 모양: 묶음 목록, 좌우 여백 24. 창 크기는 고정이고 넘치면 스크롤한다.
    func settingsForm() -> some View {
        self.formStyle(.grouped)
            .contentMargins(.horizontal, 4, for: .scrollContent)   // 기본 여백(20)에 더해 모든 항목에서 좌우 24pt
            .contentMargins(.vertical, 12, for: .scrollContent)
    }
}

// MARK: - 메뉴 막대 아이콘과 설정 창

final class SettingsController: NSObject {
    private var statusItem: NSStatusItem?
    private var window: NSWindow?

    func start() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.notchIcon()
        let menu = NSMenu()
        let settings = NSMenuItem(title: "설정…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let update = NSMenuItem(title: "업데이트 확인…", action: #selector(checkUpdates), keyEquivalent: "")
        update.target = self
        menu.addItem(update)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "NotchNoti 종료", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        item.menu = menu
        statusItem = item
    }

    /// 설정 창 크기(고정)
    static let size = NSSize(width: 700, height: 520)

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
        let size = NSSize(width: 22, height: 16)
        let img = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.setStrokeColor(NSColor.black.cgColor)
            // 화면 테두리(선 두께 1.5pt)
            let line: CGFloat = 1.5
            let screen = CGRect(x: 1.75, y: 1.75, width: 18.5, height: 12.5)
            ctx.setLineWidth(line)
            ctx.addPath(CGPath(roundedRect: screen, cornerWidth: 3, cornerHeight: 3, transform: nil))
            ctx.strokePath()
            // 노치: 테두리 안쪽 윗변에 붙어 아래로 내려온다(양 끝은 테두리와 오목하게 이어진다)
            let top = screen.minY + line / 2 - 0.25
            let notch = CGRect(x: screen.midX - 4.5, y: top, width: 9, height: 4)
            ctx.addPath(NotchShape(top: 1.2, bottom: 1.8).path(in: notch).cgPath)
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

// MARK: - 업데이트 확인

/// 새 버전이 있는지 확인한다. 확인 주소는 Info.plist의 NNUpdateFeedURL(build.sh에서 넣는다).
/// 주소 응답은 두 가지 모양을 받는다:
/// - GitHub 최신 릴리스 API(https://api.github.com/repos/<계정>/<저장소>/releases/latest): tag_name, html_url
/// - 직접 둔 JSON: {"version": "0.2", "url": "내려받을 페이지"}
/// 앱을 켜면 하루에 한 번 조용히 확인하고(새 버전이 있을 때만 알림), 메뉴나 설정에서 직접 확인할 수 있다.
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()
    @Published var checking = false
    /// 마지막 확인 결과(설정 창에 보인다)
    @Published var status = ""

    var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    private var feedURL: URL? {
        guard let s = Bundle.main.infoDictionary?["NNUpdateFeedURL"] as? String, !s.isEmpty else { return nil }
        return URL(string: s)
    }
    private let lastCheckKey = "update.lastCheck"

    /// 앱을 켤 때: 하루가 지났으면 조용히 확인한다
    func checkDailyInBackground() {
        let last = UserDefaults.standard.object(forKey: lastCheckKey) as? Date ?? .distantPast
        guard feedURL != nil, Date().timeIntervalSince(last) > 24 * 3600 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { self.check(userInitiated: false) }
    }

    func check(userInitiated: Bool) {
        guard !checking else { return }
        guard let url = feedURL else {
            status = "업데이트 주소가 설정되지 않음"
            if userInitiated { alert("업데이트 주소가 설정되지 않았어요.", nil) }
            return
        }
        checking = true
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("NotchNoti", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, error in
            DispatchQueue.main.async {
                self.checking = false
                UserDefaults.standard.set(Date(), forKey: self.lastCheckKey)
                guard error == nil, let data, let (latest, page) = Self.parse(data) else {
                    self.status = "확인하지 못함"
                    log("업데이트 확인 실패: \(error?.localizedDescription ?? "응답을 읽지 못함")")
                    if userInitiated { self.alert("업데이트를 확인하지 못했어요.", nil) }
                    return
                }
                log("업데이트 확인: 지금 \(self.currentVersion), 최신 \(latest)")
                if Self.isNewer(latest, than: self.currentVersion) {
                    self.status = "새 버전 \(latest) 있음"
                    self.alert("새 버전 \(latest)이 있어요. (지금 \(self.currentVersion))", page)
                } else {
                    self.status = "최신 버전"
                    if userInitiated { self.alert("최신 버전이에요. (\(self.currentVersion))", nil) }
                }
            }
        }.resume()
    }

    private static func parse(_ data: Data) -> (String, URL?)? {
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let tag = j["tag_name"] as? String {
            let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            return (v, (j["html_url"] as? String).flatMap(URL.init(string:)))
        }
        if let v = j["version"] as? String {
            return (v, (j["url"] as? String).flatMap(URL.init(string:)))
        }
        return nil
    }

    /// "0.10" > "0.9"처럼 점으로 나눈 숫자를 앞에서부터 비교한다
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    private func alert(_ text: String, _ download: URL?) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = text
        if let download {
            a.addButton(withTitle: "다운로드")
            a.addButton(withTitle: "나중에")
            if a.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(download) }
        } else {
            a.addButton(withTitle: "확인")
            a.runModal()
        }
    }
}
