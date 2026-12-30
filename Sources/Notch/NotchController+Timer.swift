// NotchController+Timer.swift: 노치 제어 중 타이머와 스톱워치 표시, 시간 고르기 메뉴

import Cocoa
import SwiftUI

extension NotchController {
    /// 메뉴에서 바로 고르는 시간(분)
    static let timerPresets = [1, 3, 5, 10, 30]

    func updateTimer(_ s: TimerState) {
        let k = desiredInline(timer: s)
        if k != model.inline {
            transition(to: k) { self.model.timer = s }
        } else {
            withAnimation(model.style.quickAnim) {
                model.timer = s
                model.wing = model.wing(for: k)   // 시간 글자의 자릿수가 바뀌면 폭도
            }
        }
    }

    /// 제어 센터의 타이머 버튼: 시간을 고르면 바로 시작한다. 도는 중이면 일시정지와 취소도 보인다.
    /// 타이머와 스톱워치는 동시에 돌리지 않는다(2026-12-30 상우님): 스톱워치가 도는 동안에는 까닭만 보인다.
    func showTimerMenu() {
        let t = model.timer
        popTimerMenu { menu in
            if t.stopwatch {
                menu.blocked(String(localized: "타이머"), symbol: "timer", why: String(localized: "스톱워치가 도는 동안에는 쓸 수 없음"))
                return
            }
            if t.counting {
                menu.add(t.paused ? String(localized: "타이머 계속") : String(localized: "일시정지"), symbol: t.paused ? "play.fill" : "pause.fill", .pauseOrResume)
                menu.add(String(localized: "타이머 취소"), symbol: "xmark", .cancel)
                menu.separator()
            }
            menu.header(t.counting ? String(localized: "새 타이머") : String(localized: "타이머"))
            for m in Self.timerPresets { menu.add(TimerState.name(TimeInterval(m * 60)), .start(TimeInterval(m * 60))) }
            menu.add(String(localized: "직접 입력…")) { [weak self] in DispatchQueue.main.async { self?.askTimer() } }
        }
    }

    /// 제어 센터의 스톱워치 버튼: 누르면 바로 시작한다. 도는 중이면 일시정지, 초기화, 끝내기 메뉴를 보인다.
    /// 타이머가 도는 동안에는 까닭만 보인다.
    func stopwatchTapped() {
        let t = model.timer
        guard t.active else { onEvent(.timer(.stopwatch)); return }
        popTimerMenu { menu in
            if t.counting {
                menu.blocked(String(localized: "스톱워치"), symbol: "stopwatch", why: String(localized: "타이머가 도는 동안에는 쓸 수 없음"))
                return
            }
            menu.header(String(localized: "스톱워치"))
            menu.add(t.paused ? String(localized: "스톱워치 계속") : String(localized: "일시정지"), symbol: t.paused ? "play.fill" : "pause.fill", .pauseOrResume)
            if t.paused { menu.add(String(localized: "초기화"), symbol: "arrow.counterclockwise", .reset) }
            menu.add(String(localized: "스톱워치 끝내기"), symbol: "xmark", .cancel)
        }
    }

    /// 타이머와 스톱워치 메뉴에 항목을 더하는 도우미
    private final class TimerMenu {
        let menu = NSMenu()
        private(set) var targets: [MenuAction] = []
        private let perform: (TimerAction) -> Void
        init(perform: @escaping (TimerAction) -> Void) { self.perform = perform }

        func add(_ title: String, symbol: String? = nil, _ action: TimerAction) { add(title, symbol: symbol) { [perform] in perform(action) } }
        func add(_ title: String, symbol: String? = nil, run: @escaping () -> Void) {
            let target = MenuAction(run)
            targets.append(target)
            let item = NSMenuItem(title: title, action: #selector(MenuAction.fire), keyEquivalent: "")
            item.target = target
            item.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
            menu.addItem(item)
        }
        func header(_ title: String) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        /// 지금은 쓸 수 없는 항목: 까닭을 아래 줄에 보인다
        func blocked(_ title: String, symbol: String, why: String) {
            header(title)
            menu.items.last?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            menu.items.last?.subtitle = why
        }
        func separator() { menu.addItem(.separator()) }
    }

    /// 메뉴를 채워 마우스 자리에 띄운다
    private func popTimerMenu(_ fill: (TimerMenu) -> Void) {
        guard let view = panel.contentView else { return }
        let m = TimerMenu { [weak self] in self?.onEvent(.timer($0)) }
        fill(m)
        menuTargets = m.targets
        let at = view.convert(panel.mouseLocationOutsideOfEventStream, from: nil)
        outputMenuOpen = true
        m.menu.popUp(positioning: nil, at: at, in: view)   // 메뉴가 닫힐 때까지 여기서 기다린다
        outputMenuOpen = false
        checkMouse()
    }

    /// 시간을 직접 입력받는다("5"는 5분, "1:30"은 1분 30초)
    private func askTimer() {
        let alert = NSAlert()
        alert.messageText = String(localized: "타이머 시간")
        alert.informativeText = String(localized: "분으로 입력하거나 분:초로 입력하세요. 예: 5, 1:30")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        field.placeholderString = "5"
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "시작"))
        alert.addButton(withTitle: String(localized: "취소"))
        alert.window.initialFirstResponder = field
        NSApp.activate()
        while alert.runModal() == .alertFirstButtonReturn {
            if let t = TimerState.parse(field.stringValue) { onEvent(.timer(.start(t))); return }
            NSSound.beep()   // 읽을 수 없는 시간이면 다시 입력받는다
        }
    }
}
