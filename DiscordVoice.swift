// DiscordVoice.swift: 디스코드 보이스 채널 상태(연결, 마이크 음소거, 헤드셋 음소거)를 읽고 노치에서 제어한다.
//
// 디스코드는 음성 제어를 다른 앱에 공식으로 열어 주지 않아(RPC 음성 권한은 승인된 앱만), 디스코드 창의 사용자 패널을
// 손쉬운 사용으로 읽고 누른다. 2026-12-06 확인(디스코드 한국어 화면):
//   - AXCheckBox/AXSwitch "음소거"(값 0/1), "헤드셋 음소거"(값 0/1)
//   - AXButton "연결 끊기"(보이스 채널에 연결돼 있을 때만 있음)
// Electron 앱이라 AXManualAccessibility를 켜야 화면 구조가 나오고, 켠 뒤 몇 초 걸린다.
// 사람 이름, 채널 이름 같은 내용은 읽지도 남기지도 않는다(이름표가 정확히 위 낱말인 요소만 찾는다).
//
// 반응 속도(2026-12-06 고침: 누른 뒤 늦게 바뀌고, 연달아 누르면 씹혔다):
//   - 누르면 노치 표시는 기다리지 않고 바로 바꾸고, 디스코드가 따라 바뀔 시간 동안은 읽은 값으로 되돌리지 않는다.
//   - 누르기는 상태 읽기와 다른 줄(큐)에서 해, 읽기나 창 전체 찾기가 끝나기를 기다리지 않는다.
//   - 디스코드는 버튼을 누르면 그 부분을 다시 그려 찾아 둔 요소가 무효가 된다. 누르기 전에 요소가 살아 있는지 보고,
//     죽었으면 버튼이 있던 근처(찾아 둔 조상 요소)부터 다시 찾아 누른다.
//   - 디스코드가 바쁠 때 손쉬운 사용 호출이 오래(기본 6초) 막히지 않게 응답 제한 시간을 짧게 둔다.
//
// 설정에서 껐다 켜기(2026-12-06 고침: 마이크를 끈 채 껐다 켜면 대시보드에 마이크가 켜짐으로 나왔다):
//   - 끌 때 찾아 둔 요소와 디스코드 pid를 지우지 않아, 다시 켜면 처음 켤 때와 달리 화면 구조 켜기와 새로 찾기를
//     건너뛰고 오래된 요소를 그대로 읽었다. 이제 끌 때 모두 지워 다시 켜면 처음 켤 때와 똑같이 시작한다.
//   - 스위치 값을 못 읽으면(응답 제한 시간 초과 등) "꺼짐(0)"으로 보았다. 이제 못 읽은 값은 마지막으로 읽은 값을 쓰고,
//     읽은 적이 없으면 이번에는 알리지 않고 다음 읽기를 기다린다.
//   - 끈 뒤에도 누르기 뒤 예약해 둔 다시 읽기가 돌아 연결 상태를 다시 알릴 수 있었다. 이제 끈 뒤의 읽기는 버린다.

import Cocoa

struct VoiceState: Equatable {
    var connected = false
    var muted = false
    var deafened = false
    /// 연결된 것을 처음 알아챈 시각(통화 누적 시간). 디스코드가 통화 시간을 화면에 내놓지 않아,
    /// NotchNoti가 연결을 알아챈 때부터 센다.
    var since: Date? = nil
}

enum VoiceAction { case toggleMute, toggleDeafen, disconnect }

final class DiscordVoice {
    /// 상태가 바뀌면(메인 스레드)
    var onChange: (VoiceState) -> Void = { _ in }
    /// 메인 스레드에서 마지막으로 알린 상태(누를 때 바로 바꿀 표시의 기준)
    private var shown = VoiceState()

    /// 상태 읽기 줄과 누르기 줄. 둘이 함께 쓰는 값(찾아 둔 요소, 마지막 상태)은 lock으로 지킨다.
    private let queue = DispatchQueue(label: "notchnoti.discord", qos: .utility)
    private let actionQueue = DispatchQueue(label: "notchnoti.discord.action", qos: .userInteractive)
    private let lock = NSLock()
    private var timer: DispatchSourceTimer?
    private var pid: pid_t = 0
    private var state = VoiceState()
    /// 누른 뒤 디스코드가 따라 바뀔 때까지 읽은 값으로 표시를 되돌리지 않는 시각
    private var holdUntil = Date.distantPast
    /// 찾아 둔 요소(매번 창 전체를 뒤지지 않게). 읽히지 않으면 다시 찾는다.
    private var muteEl: AXUIElement?
    private var deafenEl: AXUIElement?
    private var leaveEl: AXUIElement?
    /// 버튼이 있던 근처(조상 요소). 디스코드가 버튼을 다시 그려도 대개 이 아래에서 금방 다시 찾는다.
    private var hints: [AXUIElement] = []
    private var lastSearch = Date.distantPast
    /// 켤 때마다 1씩 는다. 끈 뒤에 도착한 읽기(예약해 둔 다시 읽기 등)는 번호가 달라 버린다.
    private var generation = 0
    private var running = false

    private static let muteLabels: Set<String> = ["음소거", "mute"]
    private static let deafenLabels: Set<String> = ["헤드셋 음소거", "deafen"]
    private static let leaveLabels: Set<String> = ["연결 끊기", "disconnect"]
    /// 손쉬운 사용 호출 하나의 응답 제한 시간(초)
    private static let axTimeout: Float = 0.6

    func start() {
        lock.lock(); generation += 1; running = true; let gen = generation; lock.unlock()
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 2, repeating: 1.5)
        t.setEventHandler { [weak self] in self?.poll(gen) }
        t.resume()
        timer = t
    }

    /// 끌 때 찾아 둔 것을 모두 지운다. 다시 켜면 처음 켤 때처럼 화면 구조를 켜고 새로 찾는다.
    func stop() {
        timer?.cancel(); timer = nil
        lock.lock()
        generation += 1; running = false
        pid = 0; muteEl = nil; deafenEl = nil; leaveEl = nil; hints = []
        lastSearch = .distantPast; holdUntil = .distantPast
        lock.unlock()
        queue.async { self.publish(VoiceState(), force: true) }
    }

    /// 켜져 있는 동안의 읽기만 한다(번호가 같을 때)
    private func pollIfCurrent(_ gen: Int) {
        lock.lock(); let ok = running && gen == generation; lock.unlock()
        if ok { poll(gen) }
    }

    /// 노치 버튼을 눌렀을 때(메인 스레드): 표시를 바로 바꾸고, 디스코드의 그 버튼을 누른 뒤 다시 읽는다
    func perform(_ action: VoiceAction) {
        guard shown.connected else { return }
        lock.lock(); let gen = generation; lock.unlock()
        var next = shown
        switch action {
        case .toggleMute:
            // 헤드셋을 끈 상태에서 마이크를 켜면 디스코드는 헤드셋도 함께 켠다
            if next.deafened { next.deafened = false; next.muted = false } else { next.muted.toggle() }
        case .toggleDeafen:
            next.deafened.toggle()
            if next.deafened { next.muted = true }
        case .disconnect:
            next = VoiceState()
        }
        shown = next
        onChange(next)
        lock.lock(); holdUntil = Date().addingTimeInterval(1.2); state = next; lock.unlock()

        actionQueue.async { [self] in
            let started = Date()
            let labels: Set<String>
            switch action {
            case .toggleMute: labels = Self.muteLabels
            case .toggleDeafen: labels = Self.deafenLabels
            case .disconnect: labels = Self.leaveLabels
            }
            var r = AXError.failure
            for attempt in 0..<2 {
                guard let el = element(for: action, labels: labels, refind: attempt > 0) else { break }
                r = AXUIElementPerformAction(el, kAXPressAction as CFString)
                if r == .success { break }
            }
            log("디스코드 음성: \(action) \(result(r)) (\(Int(Date().timeIntervalSince(started) * 1000))ms)")
            if r != .success {
                // 누르지 못했으면 기다림을 풀고 바로 다시 읽어 표시를 실제 상태로 되돌린다
                lock.lock(); holdUntil = .distantPast; lock.unlock()
                queue.async { self.pollIfCurrent(gen) }
            } else {
                queue.asyncAfter(deadline: .now() + 1.25) { self.pollIfCurrent(gen) }
            }
        }
    }

    /// 누를 요소: 찾아 둔 요소가 살아 있으면 그것, 아니면 근처부터 다시 찾는다(refind면 무조건 다시 찾는다)
    private func element(for action: VoiceAction, labels: Set<String>, refind: Bool) -> AXUIElement? {
        func cached() -> AXUIElement? {
            lock.lock(); defer { lock.unlock() }
            switch action {
            case .toggleMute: return muteEl
            case .toggleDeafen: return deafenEl
            case .disconnect: return leaveEl
            }
        }
        if !refind, let el = cached(), stillValid(el, labels) { return el }
        lock.lock(); let p = pid; lock.unlock()
        guard p > 0 else { return nil }
        search(AXUIElementCreateApplication(p))
        return cached()
    }

    private func poll(_ gen: Int) {
        // 끈 뒤에 남은 타이머 호출은 버린다
        lock.lock(); let current = running && gen == generation; lock.unlock()
        guard current else { return }
        guard let p = Self.discordPid() else {
            lock.lock(); pid = 0; muteEl = nil; deafenEl = nil; leaveEl = nil; hints = []; lock.unlock()
            publish(VoiceState())
            return
        }
        let app = AXUIElementCreateApplication(p)
        AXUIElementSetMessagingTimeout(app, Self.axTimeout)
        lock.lock(); let known = pid; lock.unlock()
        if p != known {
            lock.lock()
            // 읽는 사이에 껐으면 아무것도 남기지 않는다(다시 켤 때 처음부터 시작하도록)
            guard running && gen == generation else { lock.unlock(); return }
            pid = p; muteEl = nil; deafenEl = nil; leaveEl = nil; hints = []
            lock.unlock()
            // 화면 구조를 내놓게 한다(구조가 나오기까지 몇 초 걸린다)
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            log("디스코드 음성: 디스코드(pid \(p)) 화면 구조 읽기 시작")
            return
        }
        lock.lock(); let (m, d, l) = (muteEl, deafenEl, leaveEl); let last = lastSearch; lock.unlock()
        // 찾아 둔 요소가 그대로 읽히면 값만 읽고, 아니면 다시 찾는다.
        // 연결 끊기 버튼은 보이스 채널에 연결돼 있을 때만 있으므로, 연결 안 된 동안에는 3초에 한 번만 찾는다.
        let valid = stillValid(l, Self.leaveLabels) && stillValid(m, Self.muteLabels) && stillValid(d, Self.deafenLabels)
        if !valid {
            if l == nil, Date().timeIntervalSince(last) < 3 { publish(VoiceState()); return }
            search(app)
        }
        if let s = read() { publish(s) }
    }

    /// 지금 상태. 스위치 값을 못 읽으면 마지막으로 읽은 값을 쓰고, 읽은 적이 없으면 nil(이번에는 알리지 않는다).
    private func read() -> VoiceState? {
        lock.lock(); let (m, d, l) = (muteEl, deafenEl, leaveEl); let last = state; lock.unlock()
        guard stillValid(l, Self.leaveLabels) else { return VoiceState() }
        let mv = switchOn(m), dv = switchOn(d)
        if (mv == nil || dv == nil) && !last.connected {
            log("디스코드 음성: 스위치 값을 못 읽어 다음 읽기를 기다림(마이크 \(mv == nil ? "못 읽음" : "읽음"), 헤드셋 \(dv == nil ? "못 읽음" : "읽음"))")
            return nil
        }
        return VoiceState(connected: true, muted: mv ?? last.muted, deafened: dv ?? last.deafened)
    }

    /// 스위치가 켜져(음소거) 있는지. 못 읽으면 nil(꺼짐으로 보지 않는다).
    private func switchOn(_ el: AXUIElement?) -> Bool? {
        guard let el, let v = attr(el, kAXValueAttribute) as? NSNumber else { return nil }
        return v.intValue != 0
    }

    private func label(_ el: AXUIElement) -> String {
        [str(el, kAXDescriptionAttribute), str(el, kAXTitleAttribute)].compactMap { $0 }.first { !$0.isEmpty }?.lowercased() ?? ""
    }

    private func stillValid(_ el: AXUIElement?, _ labels: Set<String>) -> Bool {
        guard let el else { return false }
        return labels.contains(label(el))
    }

    /// 디스코드 창에서 세 요소를 찾는다. 먼저 버튼이 있던 근처(hints)에서 찾고, 못 찾은 것만 창 전체에서 찾는다
    /// (사용자 패널은 깊이 18쯤에 있어 창 전체를 훑으면 오래 걸린다).
    private func search(_ app: AXUIElement) {
        var mute: AXUIElement?, deafen: AXUIElement?, leave: AXUIElement?
        var visited = 0
        func walk(_ el: AXUIElement, _ depth: Int, maxDepth: Int, limit: Int) {
            guard depth < maxDepth, visited < limit, mute == nil || deafen == nil || leave == nil else { return }
            visited += 1
            let role = str(el, kAXRoleAttribute) ?? ""
            if role == "AXCheckBox" || role == "AXButton" {
                let l = label(el)
                if role == "AXCheckBox", Self.muteLabels.contains(l) { mute = el }
                else if role == "AXCheckBox", Self.deafenLabels.contains(l) { deafen = el }
                else if role == "AXButton", Self.leaveLabels.contains(l) { leave = el }
            }
            for c in children(el) { walk(c, depth + 1, maxDepth: maxDepth, limit: limit) }
        }
        lock.lock(); let near = hints; lock.unlock()
        for h in near { walk(h, 0, maxDepth: 8, limit: 600) }
        let nearVisited = visited
        if mute == nil || deafen == nil || leave == nil {
            visited = 0
            for w in (attr(app, kAXWindowsAttribute) as? [AXUIElement]) ?? [] { walk(w, 0, maxDepth: 40, limit: 20000) }
        }
        // 다음에 빨리 찾도록 버튼들의 조상(세 단계 위)을 기억해 둔다
        func ancestor(_ el: AXUIElement?) -> AXUIElement? {
            var cur = el
            for _ in 0..<3 {
                guard let c = cur, let p = attr(c, kAXParentAttribute), CFGetTypeID(p) == AXUIElementGetTypeID() else { return cur }
                cur = (p as! AXUIElement)
            }
            return cur
        }
        let newHints = [ancestor(mute), ancestor(leave)].compactMap { $0 }
        for el in [mute, deafen, leave].compactMap({ $0 }) { AXUIElementSetMessagingTimeout(el, Self.axTimeout) }
        lock.lock()
        muteEl = mute; deafenEl = deafen; leaveEl = leave
        if !newHints.isEmpty { hints = newHints }
        lastSearch = Date()
        lock.unlock()
        if leave != nil, (mute == nil || deafen == nil) {
            log("디스코드 음성: 연결 끊기는 찾았지만 음소거 스위치를 못 찾음(요소 \(visited)개)")
        }
        if mute != nil || leave != nil {
            log("디스코드 음성: 버튼 다시 찾음(근처 \(nearVisited)개\(visited > 0 && nearVisited != visited ? ", 창 전체 \(visited)개" : ""))")
        }
    }

    /// 읽은 상태를 알린다(상태 읽기 줄). 누른 직후 기다리는 동안은 알리지 않는다.
    private func publish(_ new: VoiceState, force: Bool = false) {
        lock.lock()
        // 누른 직후 기다리는 동안, 그리고 끈 뒤(읽던 중에 끈 경우)에는 알리지 않는다
        if !force, Date() < holdUntil || !running { lock.unlock(); return }
        var s = new
        // 연결이 이어지는 동안은 처음 알아챈 시각을 그대로 두고, 새로 연결되면 지금부터 센다
        s.since = s.connected ? (state.connected ? (state.since ?? Date()) : Date()) : nil
        let changed = s != state
        if changed { state = s }
        lock.unlock()
        guard changed else { return }
        log("디스코드 음성: 연결 \(s.connected) 마이크 음소거 \(s.muted) 헤드셋 음소거 \(s.deafened)")
        DispatchQueue.main.async {
            self.shown = s
            self.onChange(s)
        }
    }

    /// 디스코드 프로세스(실행 중인 앱 목록이 비어 있을 때가 있어 실행 파일 경로로 찾는다)
    static func discordPid() -> pid_t? {
        if let a = NSRunningApplication.runningApplications(withBundleIdentifier: "com.hnc.Discord")
            .first(where: { $0.processIdentifier > 0 && !$0.isTerminated }) { return a.processIdentifier }
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return nil }
        var all = [pid_t](repeating: 0, count: Int(n) + 32)
        let cnt = proc_listallpids(&all, Int32(all.count * MemoryLayout<pid_t>.size))
        var buf = [CChar](repeating: 0, count: 4096)
        for p in all.prefix(Int(max(cnt, 0))) where p > 0 {
            if proc_pidpath(p, &buf, UInt32(buf.count)) > 0, String(cString: buf).hasSuffix("/Discord.app/Contents/MacOS/Discord") { return p }
        }
        return nil
    }
}
