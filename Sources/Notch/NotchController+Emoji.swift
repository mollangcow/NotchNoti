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


    func openDashboard() {
        guard !model.dashboard, !model.emojiMode else { return }
        updateList(animated: false)
        // 펼칠 때와 닫을 때 모두 ease-out(처음에 빠르게 움직이고 끝에서 천천히 멈춘다)
        model.dashFromIdle = model.inline == .none
        if model.inline == .notification, let at = notiShownAt {
            log("알림 인라인 가림: 대시보드가 열림(뜬 지 \(String(format: "%.1f", Date().timeIntervalSince(at)))초)")
        }
        model.expandedGroups = NotchModel.initialExpandedGroups
        withAnimation(model.style.dashAnim) { model.dashboard = true }
        listTimer?.invalidate()
        listTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self, self.model.dashboard else { return }
            self.updateList()
        }
    }

    func closeDashboard() {
        guard model.dashboard, !model.emojiMode, !hovering, !scrubbing, !outputMenuOpen else { return }
        listTimer?.invalidate()
        withAnimation(model.style.dashCloseAnim) { model.dashboard = false }
        refresh()
    }

    /// 알림 센터의 알림 목록에, 아직 기록에 반영되지 않은 방금 받은 알림을 더한다.
    /// "모두 지우기"를 누른 시각. 이 시각 이전에 온 알림은 대시보드 목록에 보이지 않는다(앱을 다시 켜도 유지).
    /// macOS 알림 센터의 알림 자체를 지우지는 않는다(다른 앱이 지울 공식 방법이 없다).
    var clearedBefore: Date {
        // 데모는 실제 앱에서 지운 기록을 읽지도 남기지도 않는다(2026-12-29: 점검 중에 모두 지우기를 누르자 데모 목록도 비었다)
        get { demoMode ? .distantPast : UserDefaults.standard.object(forKey: SettingKey.clearedBefore.rawValue) as? Date ?? .distantPast }
        set { if !demoMode { UserDefaults.standard.set(newValue, forKey: SettingKey.clearedBefore.rawValue) } }
    }

    func clearAll() {
        clearedBefore = Date()
        log("알림 목록: 모두 지우기(\(model.notifications.count)개)")
        withAnimation(.easeInOut(duration: 0.25)) { model.notifications = [] }
    }

    /// 하나씩 지운 알림(앱|보낸 사람|본문, 받은 시각). 같은 내용이라도 받은 시각이 30초 넘게 다르면 다른 알림으로 본다.
    /// 앱을 다시 켜도 유지하고, 이틀 지난 기록은 버린다.
    var dismissed: [(sig: String, date: Date)] {
        get {
            guard !demoMode else { return [] }
            let raw = UserDefaults.standard.array(forKey: SettingKey.dismissedNotifications.rawValue) as? [[String: Any]] ?? []
            return raw.compactMap { d in
                guard let s = d["sig"] as? String, let t = d["date"] as? Date else { return nil }
                return (s, t)
            }
        }
        set {
            guard !demoMode else { return }   // 데모의 가짜 알림이 실제 기록에 남지 않게
            let cutoff = Date().addingTimeInterval(-2 * 86400)
            let raw = newValue.filter { $0.date > cutoff }.map { ["sig": $0.sig, "date": $0.date] as [String: Any] }
            UserDefaults.standard.set(raw, forKey: SettingKey.dismissedNotifications.rawValue)
        }
    }

    func signature(_ item: NotiItem) -> String {
        item.bundleID.lowercased() + "|" + item.title + "|" + item.body
    }

    /// 알림 센터에서 알림을 눌렀을 때: 대시보드를 닫고, 그 앱의 알림 묶음을 목록에서 지우고, 그 앱을 연다(2026-12-07 사용자 요청).
    /// 마우스가 아직 노치 위에 있어도 닫는다(hovering은 그대로 두어, 벗어났다가 다시 올려야 열린다).
    /// 같은 앱 알림이 인라인에 떠 있으면 그것도 내린다.
    func openFromList(_ item: NotiItem) {
        let key = item.bundleID.lowercased()
        let group = model.notifications.filter { $0.bundleID.lowercased() == key }
        dismissed.append(contentsOf: group.map { (signature($0), $0.date) })
        log("알림 목록: 눌러서 앱 열기, 그 앱 묶음 \(group.count)개 지우고 알림 센터 닫음")
        closeWork?.cancel()
        openWork?.cancel()
        listTimer?.invalidate()
        if model.inline == .notification, model.item?.bundleID.lowercased() == key { notiUntil = .distantPast }
        withAnimation(model.style.dashCloseAnim) {
            model.dashboard = false
            model.notifications.removeAll { $0.bundleID.lowercased() == key }
        }
        open(item)
        refresh()
    }

    func dismiss(_ item: NotiItem) {
        dismissed.append((signature(item), item.date))
        log("알림 목록: 하나 지우기")
        withAnimation(groupAnim) { model.notifications.removeAll { $0.id == item.id } }
    }

    /// 묶음(앱) 하나의 알림만 지운다. 다음에 그 앱의 알림이 오면 접힌 채로 보이게 펼침도 푼다.
    func clearGroup(_ bundle: String) {
        let key = bundle.lowercased()
        let group = model.notifications.filter { $0.bundleID.lowercased() == key }
        guard !group.isEmpty else { return }
        dismissed.append(contentsOf: group.map { (signature($0), $0.date) })
        log("알림 목록: 묶음 지우기(\(group.count)개)")
        withAnimation(groupAnim) {
            model.notifications.removeAll { $0.bundleID.lowercased() == key }
            model.expandedGroups.remove(key)
        }
    }

    func toggleGroup(_ bundle: String) {
        withAnimation(groupAnim) {
            if model.expandedGroups.remove(bundle) == nil { model.expandedGroups.insert(bundle) }
        }
    }

    /// 다시 읽은 목록이 지금과 같으면(같은 알림, 같은 순서) 화면 상태를 건드리지 않는다.
    /// 바뀌었으면(새 알림 도착 등) 부드럽게 바꾼다.
    func updateList(animated: Bool = true) {
        let list = mergedList()
        guard list.map(\.id) != model.notifications.map(\.id) else { return }
        log("알림 목록 바뀜: \(model.notifications.count)개 → \(list.count)개")
        if animated { withAnimation(groupAnim) { model.notifications = list } } else { model.notifications = list }
    }

    func mergedList() -> [NotiItem] {
        let cut = clearedBefore
        let gone = dismissed
        return unfilteredList().filter { item in
            // 알림 센터에 보이지 않게 한 앱의 알림은 넣지 않는다
            guard item.date > cut, NotiSources.rule(item.bundleID).inCenter else { return false }
            let sig = signature(item)
            return !gone.contains { $0.sig == sig && abs($0.date.timeIntervalSince(item.date)) < 30 }
        }
    }

    func unfilteredList() -> [NotiItem] {
        guard var list = listProvider() else { return recent }
        let cutoff = Date().addingTimeInterval(-20)
        for r in recent where r.date > cutoff {
            let dup = list.contains {
                $0.bundleID.lowercased() == r.bundleID.lowercased() && $0.title == r.title && $0.body == r.body
            }
            if !dup { list.append(r) }
        }
        return list.sorted { $0.date > $1.date }
    }
}
