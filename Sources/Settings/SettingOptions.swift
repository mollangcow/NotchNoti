// SettingOptions.swift: 설정 선택지(알림 표시 방식, 음악 앱, fn 키, 권한)

import Cocoa
import SwiftUI
import Combine
import ServiceManagement

// MARK: - 알림 표시 방식(앱별)

/// 보낸 사람 표시: 그대로, 숨김
enum SenderMode: String, CaseIterable, Identifiable {
    case full, hidden
    var id: Self { self }
    var label: String { self == .full ? String(localized: "표시") : String(localized: "비공개") }
}

/// NotchNoti로 알림을 받는 방식: 켬(미리보기와 알림 센터), 조용히(미리보기 없이 알림 센터에만, 목록 맨 아래 흐린 한 줄), 끔(받지 않음)
enum NotiMode: String, CaseIterable, Identifiable {
    case on, quiet, off
    var id: Self { self }
    var label: String {
        switch self {
        case .on: return String(localized: "켬")
        case .quiet: return String(localized: "조용히")
        case .off: return String(localized: "끔")
        }
    }
}

/// 세그먼티드 선택지에 보일 이름이 있는 값
protocol LabeledChoice { var label: String { get } }
extension SenderMode: LabeledChoice {}
extension MessageMode: LabeledChoice {}
extension MaskScope: LabeledChoice {}
extension NotiMode: LabeledChoice {}

/// 비공개 적용 범위: 미리보기(노치, 아일랜드에 뜨는 알림)만, 미리보기와 알림 센터(펼친 목록)(2026-12-07 사용자 요청)
enum MaskScope: String, CaseIterable, Identifiable {
    case inline, all
    var id: Self { self }
    var label: String { self == .inline ? String(localized: "미리보기") : String(localized: "미리보기와 알림 센터") }
}

/// 알림 미리보기가 떠 있는 시간(초): 1~5초를 0.5초 단위로, 기본 5초(2026-12-30 상우님).
/// 글 길이에 따라 6초나 7초였던 자동은 차이가 느껴지지 않아 뺐다. 예전에 저장된 "auto"는 기본값으로, "1", "2", "5"는 그대로 읽는다.
enum NotiStay {
    static let range = 1.0...5.0
    static let step = 0.5
    static let standard = 5.0
    /// 펼쳐지는 데 걸리는 시간. 고른 시간은 다 펼쳐진 뒤부터 센다(1초를 골라도 읽을 시간이 1초가 되게).
    static let opening: TimeInterval = 0.4

    static func snap(_ s: Double) -> Double { min(max((s / step).rounded() * step, range.lowerBound), range.upperBound) }
    static func read(_ stored: String) -> Double { Double(stored).flatMap { $0.isFinite ? snap($0) : nil } ?? standard }
    /// 2, 2.5
    static func text(_ s: Double) -> String { String(format: s == s.rounded() ? "%.0f" : "%.1f", s) }
    static var current: Double { read(AppSettings.string(.notiStay, "")) }
}

/// 메시지 표시: 그대로, 숨김("새로운 메시지")
enum MessageMode: String, CaseIterable, Identifiable {
    case show, hide
    var id: Self { self }
    var label: String { self == .show ? String(localized: "표시") : String(localized: "비공개") }
}

/// 한 앱(또는 전체 기본값)의 알림 규칙(2026-12-28 상우님 요청).
/// 고르는 것은 네 가지다: 원래 배너, 켬, 조용히, 끔. 원래 배너(banner)는 그 앱에 NotchNoti를 쓰지 않는 것이라 따로 두고,
/// 켜져 있으면 나머지(mode)는 쓰이지 않는다(값은 남겨 두어, 원래 배너를 끄면 전에 고른 방식으로 돌아간다).
/// 무엇을 가릴지는 보낸 사람, 메시지, 비공개 적용 범위.
/// 모르는 값은 "표시"로 읽는다("첫 글자"(first)는 2026-12-07 사용자 요청으로 뺐다).
struct NotiRule: Equatable {
    var banner = false
    var mode = NotiMode.on
    var sender = SenderMode.full
    var message = MessageMode.show
    var scope = MaskScope.all

    /// 원래 배너로만(노치에는 아무것도 띄우지 않음)
    static let bannerOnly = NotiRule(["banner": "on"])

    init(_ d: [String: String] = [:]) {
        banner = d["banner"] == "on"
        mode = NotiMode(rawValue: d["mode"] ?? "") ?? .on
        sender = SenderMode(rawValue: d["sender"] ?? "") ?? .full
        message = MessageMode(rawValue: d["message"] ?? "") ?? .show
        scope = MaskScope(rawValue: d["scope"] ?? "") ?? .all
    }
    var stored: [String: String] {
        ["banner": banner ? "on" : "off", "mode": mode.rawValue,
         "sender": sender.rawValue, "message": message.rawValue, "scope": scope.rawValue]
    }
    var masks: Bool { sender == .hidden || message == .hide }
    /// 노치에 잠깐 뜨는지(미리보기)
    var preview: Bool { !banner && mode == .on }
    /// 알림 센터(펼친 목록)에 있는지, 그 가운데 흐린 한 줄로 모으는지
    var inCenter: Bool { !banner && mode != .off }
    var isQuiet: Bool { !banner && mode == .quiet }
    /// 아예 안 받는지(원래 배너도 숨긴다)
    var blocked: Bool { !banner && mode == .off }
    /// 따로 설정한 앱의 목록에 보일 한마디(가린 것이 있으면 그것)
    var maskSummary: String {
        switch (sender, message) {
        case (.full, .show): return String(localized: "따로 설정")
        case (.hidden, .show): return String(localized: "보낸 사람 비공개")
        case (.full, .hide): return String(localized: "메시지 비공개")
        case (.hidden, .hide): return String(localized: "모두 비공개")
        }
    }
}

/// 앱별 설정에 따라 알림의 보낸 사람, 메시지, 프로필 사진을 바꾼 사본을 만든다(인라인과 대시보드 목록에 같이 쓴다).
enum NotiPrivacy {
    /// 카카오톡 보낸 사람 이름을 인라인에 보여 줄 최대 글자 수(더 길면 "…")
    static let kakaoInlineLimit = 7

    /// peek: 살짝 펼친 알림. 가리는 규칙은 인라인과 같고, 자리가 넉넉해 이름을 줄이지 않으며 가린 이름 자리에는 앱 이름을 쓴다.
    static func apply(_ item: NotiItem, inline: Bool, peek: Bool = false) -> NotiItem {
        let key = AppSettings.appKey(item.bundleID), rule = AppSettings.rule(item.bundleID)
        // 가릴 곳이 "인라인만"이면 대시보드 목록에는 보낸 사람과 메시지를 그대로 보인다
        let mask = inline || rule.scope == .all
        var title: String
        switch mask ? rule.sender : .full {
        case .full:
            title = item.title
            if inline, !peek, key == "kakao", title.count > kakaoInlineLimit {
                title = String(title.prefix(kakaoInlineLimit)) + "…"
            }
        case .hidden:
            title = inline && !peek ? "" : item.appName   // 목록에서는 빈 줄 대신 앱 이름
        }
        let emojiOnly = isEmojiOnly(item.body)
        let body: String
        switch mask ? rule.message : .show {
        case .show: body = (key == "discord" && emojiOnly) ? String(localized: "새로운 이모티콘") : item.body   // ":이름:" 꼴은 그대로 두면 읽기 어렵다
        case .hide: body = emojiOnly ? String(localized: "새로운 이모티콘") : String(localized: "새로운 메시지")
        }
        let avatar = (key == "kakao" && !AppSettings.isOn(.kakaoPhoto)) ? nil : item.avatar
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
        case .spotify: return String(localized: "스포티파이")
        case .appleMusic: return "Apple Music"
        case .youtubeMusicApp: return String(localized: "YouTube Music 앱")
        case .web: return String(localized: "웹 (YouTube, YouTube Music)")
        }
    }

    /// 이름만으로 알 수 없을 때의 설명
    var note: String? { self == .youtubeMusicApp ? String(localized: "데스크톱 앱과 Chrome에 설치한 YouTube Music 앱") : nil }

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

    var key: SettingKey {
        switch self {
        case .spotify: return .musicSourceSpotify
        case .appleMusic: return .musicSourceAppleMusic
        case .youtubeMusicApp: return .musicSourceYoutubeMusicApp
        case .web: return .musicSourceWeb
        }
    }
    var isOn: Bool { UserDefaults.standard.object(forKey: key.rawValue) as? Bool ?? (self == .spotify) }

    /// 이 번들 ID의 재생 정보를 노치에 보여 줄지(설정에서 켠 앱만). 음악 앱은 음악 표시도 켜져 있어야 하고,
    /// 웹은 웹 탭의 웹 재생 표시만 본다(2026-12-10: 설정에서 음악과 웹을 나눔).
    static func accepts(_ bundle: String) -> Bool {
        guard let s = source(of: bundle), s.isOn else { return false }
        return s == .web || AppSettings.musicOn
    }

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
    var label: String { [String(localized: "안 함"), String(localized: "1분"), String(localized: "5분"), String(localized: "계속")][Self.allCases.firstIndex(of: self)!] }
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
    static var current: PauseKeep { PauseKeep(rawValue: AppSettings.string(.musicPauseKeep, "m5")) ?? .m5 }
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
        case 0: return String(localized: "동작 안 함")
        case 1: return String(localized: "입력 소스 변경")
        case 3: return String(localized: "받아쓰기 시작")
        case 2: return String(localized: "이모지 및 기호 보기")
        default: return String(localized: "이모지 및 기호 보기 (기본값)")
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

/// macOS 기본 스크린샷(⇧⌘3, ⇧⌘4)의 저장 위치를 클립보드로만 두는 설정(com.apple.screencapture).
/// FnKeySetting과 같이 바꾸기 전 값을 기억해 두어, 끄거나 클립보드를 끄면 원래 값으로 되돌린다.
enum ScreenshotTargetSetting {
    private static let domain = "com.apple.screencapture" as CFString
    private static let keys: [CFString] = ["target" as CFString, "target-screenshot" as CFString]
    private static let prevKey = "clipboard.prevScreenshotTargets"

    static func setClipboardOnly() {
        CFPreferencesAppSynchronize(domain)
        if UserDefaults.standard.object(forKey: prevKey) == nil {
            var saved: [String: String] = [:]
            for k in keys {
                let s = k as String
                saved[s] = (CFPreferencesCopyAppValue(k, domain) as? String) ?? ""
            }
            UserDefaults.standard.set(saved, forKey: prevKey)
        }
        for k in keys {
            CFPreferencesSetAppValue(k, "clipboard" as CFString, domain)
        }
        CFPreferencesAppSynchronize(domain)
        log("클립보드: macOS 스크린샷 기본 저장 위치를 클립보드로 전환")
    }

    static func restoreIfChanged() {
        guard let saved = UserDefaults.standard.dictionary(forKey: prevKey) as? [String: String] else { return }
        for k in keys {
            let s = k as String
            let prev = saved[s] ?? ""
            CFPreferencesSetAppValue(k, prev.isEmpty ? nil : (prev as CFString), domain)
        }
        CFPreferencesAppSynchronize(domain)
        UserDefaults.standard.removeObject(forKey: prevKey)
        log("클립보드: macOS 스크린샷 기본 저장 위치를 원래대로 되돌림")
    }

    /// 클립보드 이미지·스크린샷 저장 폴더(사용자 지정 폴더 → macOS 스크린샷 설정 위치 → 데스크탑 순)
    static func saveDirectoryURL() -> URL {
        let custom = AppSettings.clipboardSaveFolder
        if !custom.isEmpty {
            return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
        }
        if let raw = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"), !raw.isEmpty {
            return URL(fileURLWithPath: (raw as NSString).expandingTildeInPath, isDirectory: true)
        }
        return URL(fileURLWithPath: ("~/Desktop" as NSString).expandingTildeInPath, isDirectory: true)
    }
}

// MARK: - 권한

enum Permission: CaseIterable, Identifiable {
    case accessibility, fullDisk, audio, microphone, screen
    var id: Self { self }
    /// 지금 설정에서 쓰는 권한(화면 녹화는 계산기나 스크롤 캡처를 켰을 때만)
    static var used: [Permission] { allCases.filter { $0 != .screen || AppSettings.calculatorOn || AppSettings.captureOn } }

    var title: String {
        switch self {
        case .accessibility: return String(localized: "손쉬운 사용")
        case .fullDisk: return String(localized: "전체 디스크 접근")
        case .audio: return String(localized: "시스템 오디오 녹음")
        case .microphone: return String(localized: "마이크")
        case .screen: return String(localized: "화면 녹화")
        }
    }

    /// 이 권한이 쓰이는 곳
    var purpose: String {
        switch self {
        case .accessibility: return String(localized: "알림 배너 읽기와 숨기기, 볼륨과 밝기, fn 키 처리")
        case .fullDisk: return String(localized: "알림 목록과 카카오톡 프로필 사진 읽기")
        case .audio: return String(localized: "음악 파형과 통화 파형의 상대 목소리 표시")
        case .microphone: return String(localized: "통화 파형의 내 목소리 표시")
        case .screen: return String(localized: "계산기의 화면 숫자 읽기와 스크롤 캡처")
        }
    }

    /// 상태를 아직 모를 때 보이는 글
    var unknownNote: String {
        switch self {
        case .microphone: return String(localized: "통화 파형이 처음 보일 때 물어봄")
        default: return String(localized: "음악을 재생하거나 통화하면 확인됨 (macOS가 상태를 알려 주지 않음)")
        }
    }

    /// 시스템 설정의 해당 개인정보 보호 항목
    var settingsURL: URL {
        let anchor: String
        switch self {
        case .accessibility: anchor = "Privacy_Accessibility"
        case .fullDisk: anchor = "Privacy_AllFiles"
        case .audio: anchor = "Privacy_AudioCapture"
        case .microphone: anchor = "Privacy_Microphone"
        case .screen: anchor = "Privacy_ScreenCapture"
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
        case .microphone:
            return MicPermission.granted
        case .screen:
            return ScreenPermission.granted
        }
    }
}
