// HotKey.swift: 어느 앱에서나 쓰는 전역 단축키(키 조합 Shortcut, 등록 GlobalHotKey).
//
// Carbon의 RegisterEventHotKey를 쓴다. 손쉬운 사용 권한이 없어도 되고, 누른 키가 쓰던 앱으로 넘어가지 않는다.

import Cocoa
import Carbon.HIToolbox

/// 키 조합 하나(키 코드와 fn⌃⌥⇧⌘). 저장 형식은 "키 코드:조합키 값"
struct Shortcut: Equatable {
    let keyCode: UInt16
    let mods: NSEvent.ModifierFlags

    static let used: NSEvent.ModifierFlags = [.function, .control, .option, .shift, .command]
    /// 기본값(2027-01-01 상우님: fn 조합 가운데 비어 있는 키). macOS는 fn+A Dock, C 제어 센터, N 알림 센터 등을 쓰고 V, B, X는 비어 있다.
    static let clipboardDefault = Shortcut(keyCode: UInt16(kVK_ANSI_V), mods: .function)
    static let dashboardDefault = Shortcut(keyCode: UInt16(kVK_ANSI_B), mods: .function)
    static let captureDefault = Shortcut(keyCode: UInt16(kVK_ANSI_X), mods: .function)

    init(keyCode: UInt16, mods: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        // 기능 키와 화살표 등은 fn을 누르지 않아도 fn 표시가 붙어 오므로 뺀다
        let m = mods.intersection(Self.used)
        self.mods = Self.functionKeys[Int(keyCode)] != nil || Self.fnImplied.contains(Int(keyCode)) ? m.subtracting(.function) : m
    }

    init?(stored: String) {
        let p = stored.split(separator: ":")
        guard p.count == 2, let k = UInt16(p[0]), let m = UInt(p[1]) else { return nil }
        self.init(keyCode: k, mods: NSEvent.ModifierFlags(rawValue: m))
    }

    var stored: String { "\(keyCode):\(mods.rawValue)" }

    var carbonMods: UInt32 {
        var m = 0
        if mods.contains(.function) { m |= Int(kEventKeyModifierFnMask) }
        if mods.contains(.control) { m |= controlKey }
        if mods.contains(.option) { m |= optionKey }
        if mods.contains(.shift) { m |= shiftKey }
        if mods.contains(.command) { m |= cmdKey }
        return UInt32(m)
    }

    /// 화면에 보일 이름(macOS 메뉴와 같은 순서: fn⌃⌥⇧⌘)
    var label: String {
        (mods.contains(.function) ? "fn+" : "") + (mods.contains(.control) ? "⌃" : "") + (mods.contains(.option) ? "⌥" : "")
            + (mods.contains(.shift) ? "⇧" : "") + (mods.contains(.command) ? "⌘" : "") + keyName
    }

    private static let functionKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
        kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
        kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]
    private static let fnImplied: Set<Int> = [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_Home, kVK_End,
                                              kVK_PageUp, kVK_PageDown, kVK_ForwardDelete, kVK_ANSI_KeypadEnter, kVK_Help]
    private static let namedKeys: [Int: String] = [
        kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    ]

    /// 키 이름. 글자 키는 한글 입력 중에도 영문 자판의 글자로 보인다.
    var keyName: String {
        if let n = Self.functionKeys[Int(keyCode)] ?? Self.namedKeys[Int(keyCode)] { return n }
        guard let src = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return "#\(keyCode)" }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0, len = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { buf -> OSStatus in
            guard let layout = buf.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
            return UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, chars.count, &len, &chars)
        }
        let s = String(utf16CodeUnits: chars, count: len).trimmingCharacters(in: .whitespacesAndNewlines)
        return status == noErr && !s.isEmpty ? s.uppercased() : "#\(keyCode)"
    }

    enum Problem { case needsModifier, common, system, duplicate }

    /// 쓸 수 없는 까닭(쓸 수 있으면 nil). systemKeys: macOS가 쓰는 켜진 단축키, others: NotchNoti의 다른 단축키
    func problem(others: [Shortcut] = [], systemKeys: [Shortcut] = Shortcut.systemKeys()) -> Problem? {
        // 조합키 없이(⇧만 있어도) 글자 키를 잡으면 그 글자를 칠 수 없게 된다. 기능 키(F1~F20)는 혼자서도 된다.
        if mods.isDisjoint(with: [.function, .control, .option, .command]), Self.functionKeys[Int(keyCode)] == nil { return .needsModifier }
        // 모든 앱이 쓰는 ⌘ 단축키를 가로채면 복사, 붙여넣기, 저장이 안 된다
        if mods == .command, ["A", "C", "F", "N", "O", "P", "Q", "S", "T", "V", "W", "X", "Z", ","].contains(keyName) { return .common }
        if systemKeys.contains(self) { return .system }
        if others.contains(self) { return .duplicate }
        return nil
    }

    /// 시스템 설정 → 키보드 단축키에서 켜져 있는 것들
    static func systemKeys() -> [Shortcut] {
        var out: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&out) == noErr, let list = out?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return list.compactMap { d in
            guard d[kHISymbolicHotKeyEnabled as String] as? Bool == true,
                  let code = d[kHISymbolicHotKeyCode as String] as? Int, (0..<0xFFFF).contains(code),
                  let m = d[kHISymbolicHotKeyModifiers as String] as? Int else { return nil }
            var mods: NSEvent.ModifierFlags = []
            if m & Int(kEventKeyModifierFnMask) != 0 { mods.insert(.function) }
            if m & controlKey != 0 { mods.insert(.control) }
            if m & optionKey != 0 { mods.insert(.option) }
            if m & shiftKey != 0 { mods.insert(.shift) }
            if m & cmdKey != 0 { mods.insert(.command) }
            return Shortcut(keyCode: UInt16(code), mods: mods)
        }
    }
}

/// 전역 단축키 하나를 등록하고, 눌리면 action을 부른다. 새 단축키는 아래 목록에 한 줄을 더한다.
final class GlobalHotKey {
    static let clipboard = GlobalHotKey(1, "클립보드 열기")   // 번역 안 함: 로그용 이름
    static let dashboard = GlobalHotKey(2, "알림 센터 열기")   // 번역 안 함: 로그용 이름
    /// 단축키로 연 알림 센터를 Esc로 닫기(열려 있는 동안만 등록한다. 알림 센터는 입력 포커스를 갖지 않아 키를 받지 못한다)
    static let dashboardEscape = GlobalHotKey(3, "알림 센터 닫기")   // 번역 안 함: 로그용 이름
    static let capture = GlobalHotKey(4, "스크롤 캡처")   // 번역 안 함: 로그용 이름
    /// 찍는 동안 Esc로 취소(쓰던 앱이 키보드를 받고 있어 덮개 창은 키를 받지 못한다)
    static let captureEscape = GlobalHotKey(5, "스크롤 캡처 취소")   // 번역 안 함: 로그용 이름
    private static let all = [clipboard, dashboard, dashboardEscape, capture, captureEscape]
    private static var handler: EventHandlerRef?

    /// 설정에서 새 단축키를 받는 동안 참: 등록을 모두 풀어, 지금 단축키를 눌러도 그 키가 설정 창으로 간다
    static var paused = false { didSet { if paused != oldValue { all.forEach { $0.register() } } } }

    var action: () -> Void = {}
    private let id: UInt32
    private let name: String
    private var shortcut: Shortcut?
    private var ref: EventHotKeyRef?

    private init(_ id: UInt32, _ name: String) {
        self.id = id
        self.name = name
    }

    func set(_ s: Shortcut?) {
        guard s != shortcut else { return }
        shortcut = s
        register()
    }

    private func register() {
        if let r = ref { UnregisterEventHotKey(r); ref = nil }
        guard let s = shortcut, !Self.paused else { return }
        if Self.handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var hit = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                  MemoryLayout<EventHotKeyID>.size, nil, &hit)
                let id = hit.id
                DispatchQueue.main.async { GlobalHotKey.all.first { $0.id == id }?.action() }
                return noErr
            }, 1, &spec, nil, &Self.handler)
        }
        let hotID = EventHotKeyID(signature: OSType(0x4E4E_4F54), id: id)   // 'NNOT'
        let status = RegisterEventHotKey(UInt32(s.keyCode), s.carbonMods, hotID, GetApplicationEventTarget(), 0, &ref)
        log("단축키: \(name) \(s.label) 등록 \(status == noErr ? "됨" : "실패(\(status))")")
    }
}
