// FnKeyTap.swift: fn(🌐) 키와 Esc 감시(이모지 패널)

import Cocoa

/// fn(🌐) 키를 혼자 눌렀다 떼는 것과, 이모지 패널이 열려 있을 때의 Esc를 알아챈다. 손쉬운 사용 권한이 필요하다.
/// 이 감시는 사용자가 치는 모든 키를 거치므로, 늦으면 그만큼 모든 앱의 입력이 늦어진다. 그래서 메인 스레드가 아닌
/// 전용 스레드에서 돌린다(2027-01-02: 한영 전환 표시를 그리거나 음악 앱을 확인하는 동안 키가 늦게 전달됐다).
/// 콜백에서는 메인 스레드를 기다리거나 화면 상태를 읽지 않는다. 필요한 값은 메인 스레드가 미리 넣어 둔다.
final class FnKeyTap {
    /// fn 키를 다른 키 없이 눌렀다 뗐을 때(메인 스레드에서 부른다)
    var onFnTap: () -> Void = {}
    /// 이모지 패널이 열려 있을 때 Esc를 누르면(메인 스레드에서 부른다)
    var onEscape: () -> Void = {}

    private let lock = NSLock()
    private var _enabled = true
    private var _emojiOpen = false
    /// 설정에서 이모지 패널을 켰는지. 끄면 키를 모두 시스템에 넘긴다.
    var enabled: Bool {
        get { lock.withLock { _enabled } }
        set { lock.withLock { _enabled = newValue } }
    }
    /// 이모지 패널이 열려 있는지
    var emojiOpen: Bool {
        get { lock.withLock { _emojiOpen } }
        set { lock.withLock { _emojiOpen = newValue } }
    }

    private var tap: CFMachPort?      // start에서 한 번 정하고, 그 뒤에는 전용 스레드에서만 읽는다
    private var detector = Detector()   // 전용 스레드에서만 쓴다

    func start() {
        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue) | CGEventMask(1 << CGEventType.keyDown.rawValue)
        tap = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                let me = Unmanaged<FnKeyTap>.fromOpaque(refcon!).takeUnretainedValue()
                return me.handle(type, event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else {
            log("이모지: fn 키 감시를 만들지 못했습니다(손쉬운 사용 권한 확인)")
            return
        }
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            CFRunLoopRun()
        }
        thread.name = "notchnoti.fnkey"
        thread.qualityOfService = .userInteractive
        thread.start()
        log("이모지: fn 키 감시 시작")
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            detector = Detector()   // 꺼진 동안 fn을 뗐을 수 있다
            log("이모지: fn 키 감시가 꺼져 다시 켰습니다")
            return pass
        }
        guard type == .flagsChanged || type == .keyDown else { return pass }
        let (on, open) = lock.withLock { (_enabled, _emojiOpen) }
        guard on else { detector = Detector(); return pass }
        switch detector.feed(keyDown: type == .keyDown, keycode: event.getIntegerValueField(.keyboardEventKeycode),
                             flags: event.flags, emojiOpen: open, at: CFAbsoluteTimeGetCurrent()) {
        case .pass: return pass
        case .swallow: return nil
        case .fnTap:
            DispatchQueue.main.async { self.onFnTap() }
            return nil
        case .escape:
            DispatchQueue.main.async { self.onEscape() }
            return nil
        }
    }

    /// 키 하나를 보고 어떻게 할지 정한다(논리 점검에서도 쓴다).
    /// fn을 누른 채 다른 키나 수정 키를 쓰면(fn+화살표 등) 혼자 누른 것으로 보지 않는다.
    /// fn의 눌림과 뗌은 앱에 넘기지 않는다: 시스템 이모지 창이 함께 뜨지 않게 하려는 것이다.
    /// (다른 키 이벤트에는 fn 눌림 상태가 그대로 실려 가므로 fn+키 조합은 그대로 동작한다)
    struct Detector {
        enum Action { case pass, swallow, fnTap, escape }
        private var fnDownAt: CFAbsoluteTime?
        private var fnUsed = false

        mutating func feed(keyDown: Bool, keycode: Int64, flags: CGEventFlags, emojiOpen: Bool, at now: CFAbsoluteTime) -> Action {
            if keyDown {
                if fnDownAt != nil { fnUsed = true }
                return keycode == 53 && emojiOpen ? .escape : .pass   // 53 = Esc
            }
            guard keycode == 63 else {           // 63 = fn(🌐). 다른 수정 키가 바뀌면 fn 혼자 누른 게 아니다
                if fnDownAt != nil { fnUsed = true }
                return .pass
            }
            if flags.contains(.maskSecondaryFn) {
                let others: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
                fnDownAt = flags.intersection(others).isEmpty ? now : nil
                fnUsed = false
                return .swallow
            }
            defer { fnDownAt = nil }
            if let t = fnDownAt, !fnUsed, now - t < 0.6 { return .fnTap }
            return .swallow
        }
    }
}
