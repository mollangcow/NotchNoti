// InputSource.swift: 입력 소스 감시와 표시 글자

import Cocoa
import CoreAudio
import AudioToolbox
import Accelerate
import Carbon
import ScriptingBridge

// MARK: - 입력 소스(한/영)

/// 키보드 입력 소스가 바뀌면 알린다. 한/영 키, Caps Lock 전환, 메뉴 막대 선택 모두 같은 알림이 온다.
/// 표시는 켜 둔 입력 소스(메뉴 막대의 입력 메뉴와 같은 목록, 같은 순서)로 칸을 만든다(2026-12-08 상우님 결정).
/// - 두 개에서 네 개까지는 칸으로 보이고 지금 칸에 흰 원을 둔다(영/일이면 A | あ, 한/중이면 한 | 中).
/// - 다섯 개 이상이거나 같은 글자가 겹치면(ABC와 Dvorak은 둘 다 A) 지금 글자와 입력 소스 이름을 보인다.
/// - 입력 소스가 하나면 바뀔 일이 없어 표시가 뜨지 않는다.
/// 이름은 macOS가 주는 그대로 쓴다(앱이 한국어 지역화를 두지 않아 영어 이름).
final class InputSourceWatcher {
    var onChange: (HUDState) -> Void = { _ in }
    private var pace = Pace()
    private var recheck: DispatchWorkItem?

    /// 빠르게 잇달아 바꿀 때 표시를 고르는 규칙(2027-01-02 상우님 결정). 한 번 보인 칸은 hold 동안 그대로 두어 알아볼 수 있게 하고,
    /// 그동안의 전환은 쌓지 않는다. hold가 지나면 그때의 실제 입력 소스로 바로 간다(늦어도 hold만큼이고, 몇 번을 눌러도 더 밀리지 않는다).
    struct Pace {
        static let hold: TimeInterval = 0.15
        enum Step: Equatable { case none, show, wait(TimeInterval) }
        var shown = ""
        private var shownAt = -TimeInterval.infinity

        mutating func feed(_ id: String, at now: TimeInterval) -> Step {
            guard id != shown else { return .none }   // 같은 소스로 여러 번 오는 알림, 그사이 되돌아온 전환
            let left = shownAt + Self.hold - now
            guard left <= 0 else { return .wait(left) }
            shown = id
            shownAt = now
            return .show
        }
    }
    /// 켜 둔 입력 소스(목록이 바뀌면 다시 읽는다)
    private var sources: [Source] = []

    struct Source: Equatable {
        var id: String
        var glyph: String
        var name: String
    }

    /// 칸으로 보일 수 있는 최대 개수(넘으면 지금 글자와 이름)
    static let maxSegments = 4

    func start() {
        pace.shown = Self.current()?.id ?? ""
        sources = Self.enabled()
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
                           object: nil, queue: .main) { [weak self] _ in self?.check() }
        center.addObserver(forName: NSNotification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String),
                           object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.sources = Self.enabled()
            log("입력 소스: 목록 바뀜(\(self.sources.count)개, \(Self.layoutLabel(self.sources)))")
        }
        log("입력 소스: 감시 시작 (\(pace.shown), \(sources.count)개, \(Self.layoutLabel(sources)))")
    }

    /// 지금 입력 소스의 표시 상태(앱을 켤 때 첫 전환의 출발 자리로 쓴다)
    func currentState() -> HUDState? {
        guard let cur = Self.current() else { return nil }
        return Self.state(for: cur, in: sources)
    }

    private func check() {
        recheck?.cancel()
        recheck = nil
        guard let cur = Self.current() else { return }
        switch pace.feed(cur.id, at: ProcessInfo.processInfo.systemUptime) {
        case .none: return
        case .wait(let left):
            let work = DispatchWorkItem { [weak self] in self?.check() }
            recheck = work
            DispatchQueue.main.asyncAfter(deadline: .now() + left, execute: work)
            return
        case .show: break
        }
        if !sources.contains(where: { $0.id == cur.id }) { sources = Self.enabled() }   // 목록 알림보다 먼저 온 경우
        onChange(Self.state(for: cur, in: sources))
    }

    /// 칸으로 보일 글자들. 칸으로 보일 수 없으면 nil(지금 글자와 이름을 보인다).
    static func segments(_ sources: [Source], current: Source) -> [String]? {
        let glyphs = sources.map(\.glyph)
        guard (2...maxSegments).contains(glyphs.count), Set(glyphs).count == glyphs.count,
              sources.contains(where: { $0.id == current.id }) else { return nil }
        return glyphs
    }

    static func state(for cur: Source, in sources: [Source]) -> HUDState {
        if let options = segments(sources, current: cur) {
            return HUDState(kind: .input, level: 0, glyph: cur.glyph, options: options)
        }
        return HUDState(kind: .input, level: 0, glyph: cur.glyph, options: [], name: cur.name)
    }

    /// 로그용: 칸이면 글자들, 아니면 "이름 표시"
    private static func layoutLabel(_ sources: [Source]) -> String {
        guard let first = sources.first, let s = segments(sources, current: first) else { return "이름 표시" }   // 번역 안 함: 로그용
        return s.joined(separator: " | ")
    }

    static func current() -> Source? {
        guard let src = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return nil }
        return source(src)
    }

    /// 켜 둔 키보드 입력 소스(고를 수 있는 것만). 일본어 입력기처럼 모드가 여럿이면 켜 둔 모드마다 하나씩이다.
    static func enabled() -> [Source] {
        let query: [String: Any] = [kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
                                    kTISPropertyInputSourceIsSelectCapable as String: true]
        guard let list = TISCreateInputSourceList(query as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource] else { return [] }
        return list.map(source)
    }

    private static func source(_ src: TISInputSource) -> Source {
        func prop(_ key: CFString) -> AnyObject? {
            guard let p = TISGetInputSourceProperty(src, key) else { return nil }
            return Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue()
        }
        let id = prop(kTISPropertyInputSourceID) as? String ?? ""
        let name = prop(kTISPropertyLocalizedName) as? String ?? id
        let lang = (prop(kTISPropertyInputSourceLanguages) as? [String])?.first ?? ""
        return Source(id: id, glyph: glyph(lang: lang, id: id), name: name)
    }

    /// 입력 소스의 글자: 그 언어의 문자 하나. 라틴 문자를 쓰는 영어 밖의 언어는 언어 코드 두 글자(프랑스어 FR).
    static func glyph(lang: String, id: String) -> String {
        let base = lang.split(separator: "-").first.map { $0.lowercased() } ?? ""
        switch base {
        case "ko": return "한"   // 번역 안 함: 입력 소스 글자
        case "ja":
            if id.hasSuffix(".HalfWidthKana") { return "ｱ" }
            if id.hasSuffix(".Katakana") { return "ア" }
            if id.hasSuffix(".FullWidthRoman") { return "Ａ" }
            return "あ"
        case "zh", "yue": return "中"
        case "en", "": return "A"
        default: return scriptGlyphs[base] ?? String(base.prefix(2)).uppercased()
        }
    }

    /// 라틴 문자가 아닌 언어의 글자(그 언어를 대표하는 문자)
    static let scriptGlyphs: [String: String] = [
        // 키릴 문자
        "ru": "Я", "uk": "Ї", "be": "Ў", "bg": "Б", "sr": "Ђ", "mk": "Ѓ", "kk": "Қ", "ky": "Ң", "tg": "Ҷ",
        "mn": "Ө", "tt": "Ә", "ba": "Ҙ",
        // 그리스, 아르메니아, 조지아, 히브리, 아랍 문자
        "el": "Ω", "hy": "Ա", "ka": "ა", "he": "א", "yi": "ײ",
        "ar": "ع", "fa": "ف", "ur": "ے", "ps": "ښ", "ug": "ئ", "ckb": "ڕ", "sd": "ڄ", "dv": "ދ",
        // 인도 문자
        "hi": "अ", "mr": "म", "ne": "न", "sa": "स", "bn": "অ", "as": "অ", "pa": "ਪ", "gu": "અ", "or": "ଓ",
        "ta": "த", "te": "త", "kn": "ಕ", "ml": "മ", "si": "ස",
        // 동남아시아, 티베트, 에티오피아 등
        "th": "ก", "lo": "ກ", "km": "ក", "my": "က", "bo": "ཀ", "dz": "ཀ", "am": "አ", "ti": "ተ",
        "chr": "Ꮳ", "iu": "ᐃ",
    ]
}
