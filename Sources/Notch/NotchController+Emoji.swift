// NotchController+Emoji.swift: 노치 제어 중 이모지 패널

import Cocoa
import SwiftUI
import Combine
import CoreAudio

extension NotchController {
    // MARK: 이모지 패널

    var emojiOpen: Bool { model.emojiMode }

    /// fn 키를 눌렀다 뗐을 때: 이모지 패널을 열거나 닫는다
    func toggleEmoji() {
        if model.emojiMode { closeEmoji() } else { openEmoji() }
    }

    func openEmoji() {
        guard !model.emojiMode else { return }
        if model.clipboardMode { closeClipboard(backToDashboard: false) }
        endDashboardByKey()
        openWork?.cancel(); closeWork?.cancel()
        model.emojiHover = ""
        model.emojiQuery = ""
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            appBeforeEmoji = front
        }
        withAnimation(model.style.dashAnim) {
            model.emojiMode = true
            model.dashboard = true
        }
        onEvent(.emojiOpen(true))
        // 검색창에 바로 칠 수 있게 패널이 입력 포커스를 갖는다(쓰던 앱은 앞에 그대로 있다)
        panel.allowKey = true
        panel.makeKey()
        // 패널 바깥을 누르면 닫는다(패널 밖에서는 창이 마우스를 받지 않으므로 다른 앱으로 가는 클릭이다)
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closeEmoji()
        }
        log("이모지 패널 열림")
    }

    func closeEmoji() {
        guard model.emojiMode else { return }
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m); outsideClickMonitor = nil }
        releaseKey()
        withAnimation(model.style.dashCloseAnim) {
            model.dashboard = false
            model.emojiMode = false
        }
        onEvent(.emojiOpen(false))
        model.emojiHover = ""
        refresh()
    }

    /// 이모지를 누르면: 최근 사용에 넣고, 지금 앞에 있는 앱의 입력창에 그 글자를 입력한다(클립보드는 건드리지 않는다)
    /// 검색창에 입력 포커스가 있으면 이모지가 그리로 들어가므로, 먼저 포커스를 쓰던 앱에 돌려주고 조금 뒤에 입력한다.
    func pickEmoji(_ e: String) {
        EmojiData.addRecent(e)
        let hadKey = panel.isKeyWindow
        releaseKey(keepAllowed: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + (hadKey ? 0.06 : 0)) {
            let utf16 = Array(e.utf16)
            let src = CGEventSource(stateID: .hidSystemState)
            for down in [true, false] {
                guard let ev = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down) else { continue }
                ev.flags = []
                utf16.withUnsafeBufferPointer { ev.keyboardSetUnicodeString(stringLength: $0.count, unicodeString: $0.baseAddress) }
                ev.post(tap: .cghidEventTap)
            }
        }
    }

    /// 패널의 입력 포커스를 쓰던 앱(패널을 열기 전 앞에 있던 앱)에 돌려준다.
    /// 다른 앱을 가리지 않는 패널(nonactivating)은 다른 앱 창에 포커스를 줘도 키 창으로 남는다. 그래서 화면 밖의
    /// 보이지 않는 1×1 창에 키 창을 잠깐 넘겼다가 그 창을 내린다. 그러면 포커스가 쓰던 앱으로 돌아가고,
    /// 노치 창은 건드리지 않아 화면에 아무 변화가 없다.
    /// (예전: 노치 창을 내렸다 올려서 닫힘 애니메이션 중이나 끝난 뒤에 패널이 뜯어지거나 튀어 보였다)
    /// keepAllowed: 패널이 열려 있는 동안은 검색창을 다시 누르면 칠 수 있게 키 창 허용은 남겨 둔다.
    func releaseKey(keepAllowed: Bool = false) {
        defer { panel.allowKey = keepAllowed }
        panel.allowKey = false
        guard panel.isKeyWindow else { return }
        if let app = appBeforeEmoji, NSRunningApplication.current.isActive,
           app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            app.activate()
        }
        keyTrampoline.makeKeyAndOrderFront(nil)
        keyTrampoline.orderOut(nil)
        log("이모지 패널: 입력 포커스를 \(appBeforeEmoji?.localizedName ?? "?")에 돌려줌(패널 키 창 \(panel.isKeyWindow))")
    }
}
