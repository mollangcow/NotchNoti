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

    /// 알림 센터 오른쪽 위 타이머 버튼: 시간을 고르면 바로 시작한다. 도는 중이면 일시정지와 취소도 보인다.
    /// 타이머와 스톱워치는 동시에 돌리지 않는다(2026-12-30 상우님): 하나가 도는 동안 다른 하나는 까닭과 함께 꺼진 항목으로 보인다.
    func showTimerMenu() {
        guard let view = panel.contentView else { return }
        let menu = NSMenu()
        menuTargets = []
        func add(_ title: String, symbol: String? = nil, _ run: @escaping () -> Void) {
            let target = MenuAction(run)
            menuTargets.append(target)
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
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.subtitle = why
            menu.addItem(item)
        }
        let t = model.timer
        if t.active {
            let resume = t.stopwatch ? String(localized: "스톱워치 계속") : String(localized: "타이머 계속")
            add(t.paused ? resume : String(localized: "일시정지"), symbol: t.paused ? "play.fill" : "pause.fill") { [weak self] in
                self?.onEvent(.timer(.pauseOrResume))
            }
            add(t.stopwatch ? String(localized: "스톱워치 끝내기") : String(localized: "타이머 취소"), symbol: "xmark") { [weak self] in
                self?.onEvent(.timer(.cancel))
            }
            menu.addItem(.separator())
        }
        if t.stopwatch {
            blocked(String(localized: "타이머"), symbol: "timer", why: String(localized: "스톱워치가 도는 동안에는 쓸 수 없음"))
        } else {
            header(t.active ? String(localized: "새 타이머") : String(localized: "타이머"))
            for m in Self.timerPresets {
                add(TimerState.name(TimeInterval(m * 60))) { [weak self] in self?.onEvent(.timer(.start(TimeInterval(m * 60)))) }
            }
            add(String(localized: "직접 입력…")) { [weak self] in DispatchQueue.main.async { self?.askTimer() } }
            menu.addItem(.separator())
            if t.counting {
                blocked(String(localized: "스톱워치"), symbol: "stopwatch", why: String(localized: "타이머가 도는 동안에는 쓸 수 없음"))
            } else {
                add(String(localized: "스톱워치"), symbol: "stopwatch") { [weak self] in self?.onEvent(.timer(.stopwatch)) }
            }
        }
        let at = view.convert(panel.mouseLocationOutsideOfEventStream, from: nil)
        outputMenuOpen = true
        menu.popUp(positioning: nil, at: at, in: view)   // 메뉴가 닫힐 때까지 여기서 기다린다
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
