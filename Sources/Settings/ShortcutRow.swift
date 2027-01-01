// ShortcutRow.swift: 설정에서 전역 단축키를 보고 바꾸는 줄

import Cocoa
import SwiftUI

/// 단축키 줄(클립보드, 스크롤 캡처, 알림 센터): 단축키를 누르면 새 조합을 기다린다(Esc로 취소)
struct ShortcutRow: View {
    @Binding var shortcut: Shortcut?
    /// 기본값과, 겹치면 안 되는 NotchNoti의 다른 단축키
    let standard: Shortcut
    let others: [Shortcut?]
    @State private var recording = false
    @State private var problem: Shortcut.Problem?
    @State private var monitor: Any?

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                Button { recording ? stop() : start() } label: {
                    Group {
                        if recording { Text("키를 누르세요…") } else if let s = shortcut { Text(verbatim: s.label) } else { Text("단축키 지정…") }
                    }
                    .frame(minWidth: 64)
                }
                if shortcut != nil { Button("제거") { stop(); shortcut = nil } }
                if shortcut != standard { Button("기본값") { stop(); shortcut = standard } }
            }
        } label: {
            Text("단축키")
            if let problem {
                switch problem {
                case .needsModifier: Text("fn, ⌃, ⌥, ⌘ 중 하나와 함께 눌러야 합니다")
                case .common: Text("앱에서 널리 쓰는 단축키라 지정할 수 없습니다")
                case .system: Text("macOS에서 쓰고 있는 단축키입니다")
                case .duplicate: Text("NotchNoti의 다른 단축키와 같습니다")
                }
            }
        }
        .onDisappear { stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func start() {
        problem = nil
        recording = true
        GlobalHotKey.paused = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let s = Shortcut(keyCode: e.keyCode, mods: e.modifierFlags)
            if s.mods.isEmpty, e.keyCode == 53 { stop(); return nil }   // Esc
            if let p = s.problem(others: others.compactMap { $0 }) { problem = p; NSSound.beep(); return nil }
            shortcut = s
            stop()
            return nil
        }
    }

    private func stop() {
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        guard recording else { return }
        recording = false
        problem = nil
        GlobalHotKey.paused = false
    }
}
