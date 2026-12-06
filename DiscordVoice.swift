// DiscordVoice.swift: 디스코드 보이스 채널 상태(연결, 마이크 음소거, 헤드셋 음소거)를 읽고 노치에서 제어한다.
//
// 디스코드는 음성 제어를 다른 앱에 공식으로 열어 주지 않아(RPC 음성 권한은 승인된 앱만), 디스코드 창의 사용자 패널을
// 손쉬운 사용으로 읽고 누른다. 2026-12-06 확인(디스코드 한국어 화면):
//   - AXCheckBox/AXSwitch "음소거"(값 0/1), "헤드셋 음소거"(값 0/1)
//   - AXButton "연결 끊기"(보이스 채널에 연결돼 있을 때만 있음)
// Electron 앱이라 AXManualAccessibility를 켜야 화면 구조가 나오고, 켠 뒤 몇 초 걸린다.
// 사람 이름, 채널 이름 같은 내용은 읽지도 남기지도 않는다(이름표가 정확히 위 낱말인 요소만 찾는다).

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
    private(set) var state = VoiceState()

    private let queue = DispatchQueue(label: "notchnoti.discord", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var pid: pid_t = 0
    private var enabledAt = Date.distantPast
    /// 찾아 둔 요소(매번 화면 전체를 뒤지지 않게). 읽히지 않으면 다시 찾는다.
    private var muteEl: AXUIElement?
    private var deafenEl: AXUIElement?
    private var leaveEl: AXUIElement?
    private var lastSearch = Date.distantPast

    private static let muteLabels: Set<String> = ["음소거", "mute"]
    private static let deafenLabels: Set<String> = ["헤드셋 음소거", "deafen"]
    private static let leaveLabels: Set<String> = ["연결 끊기", "disconnect"]

    func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 2, repeating: 1.5)
        t.setEventHandler { [weak self] in self?.poll() }
        t.resume()
        timer = t
    }

    func stop() {
        timer?.cancel(); timer = nil
        publish(VoiceState())
    }

    /// 노치 버튼을 눌렀을 때: 디스코드의 그 버튼을 누르고 바로 다시 읽는다
    func perform(_ action: VoiceAction) {
        queue.async { [self] in
            let el: AXUIElement?
            switch action {
            case .toggleMute: el = muteEl
            case .toggleDeafen: el = deafenEl
            case .disconnect: el = leaveEl
            }
            guard let el else { log("디스코드 음성: 누를 버튼을 찾지 못함"); return }
            let r = AXUIElementPerformAction(el, kAXPressAction as CFString)
            log("디스코드 음성: \(action) \(result(r))")
            queue.asyncAfter(deadline: .now() + 0.25) { self.poll() }
        }
    }

    private func poll() {
        guard let p = Self.discordPid() else {
            pid = 0; muteEl = nil; deafenEl = nil; leaveEl = nil
            publish(VoiceState())
            return
        }
        let app = AXUIElementCreateApplication(p)
        if p != pid {
            pid = p
            muteEl = nil; deafenEl = nil; leaveEl = nil
            // 화면 구조를 내놓게 한다(구조가 나오기까지 몇 초 걸린다)
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            enabledAt = Date()
            log("디스코드 음성: 디스코드(pid \(p)) 화면 구조 읽기 시작")
            return
        }
        // 찾아 둔 요소가 그대로 읽히면 값만 읽고, 아니면 다시 찾는다.
        // 연결 끊기 버튼은 보이스 채널에 연결돼 있을 때만 있으므로, 연결 안 된 동안에는 3초에 한 번만 찾는다.
        let valid = stillValid(leaveEl, Self.leaveLabels) && stillValid(muteEl, Self.muteLabels)
            && stillValid(deafenEl, Self.deafenLabels)
        if !valid {
            if leaveEl == nil, Date().timeIntervalSince(lastSearch) < 3 { publish(VoiceState()); return }
            search(app)
        }
        publish(read())
    }

    private func read() -> VoiceState {
        guard stillValid(leaveEl, Self.leaveLabels) else { return VoiceState() }
        return VoiceState(connected: true, muted: switchOn(muteEl), deafened: switchOn(deafenEl))
    }

    private func switchOn(_ el: AXUIElement?) -> Bool {
        guard let el, let v = attr(el, kAXValueAttribute) as? NSNumber else { return false }
        return v.intValue != 0
    }

    private func label(_ el: AXUIElement) -> String {
        [str(el, kAXDescriptionAttribute), str(el, kAXTitleAttribute)].compactMap { $0 }.first { !$0.isEmpty }?.lowercased() ?? ""
    }

    private func stillValid(_ el: AXUIElement?, _ labels: Set<String>) -> Bool {
        guard let el else { return false }
        return labels.contains(label(el))
    }

    /// 디스코드 창에서 세 요소를 찾는다(사용자 패널은 깊이 18쯤에 있다)
    private func search(_ app: AXUIElement) {
        lastSearch = Date()
        var mute: AXUIElement?, deafen: AXUIElement?, leave: AXUIElement?
        var visited = 0
        func walk(_ el: AXUIElement, _ depth: Int) {
            guard depth < 40, visited < 20000, mute == nil || deafen == nil || leave == nil else { return }
            visited += 1
            let role = str(el, kAXRoleAttribute) ?? ""
            if role == "AXCheckBox" || role == "AXButton" {
                let l = label(el)
                if role == "AXCheckBox", Self.muteLabels.contains(l) { mute = el }
                else if role == "AXCheckBox", Self.deafenLabels.contains(l) { deafen = el }
                else if role == "AXButton", Self.leaveLabels.contains(l) { leave = el }
            }
            for c in children(el) { walk(c, depth + 1) }
        }
        for w in (attr(app, kAXWindowsAttribute) as? [AXUIElement]) ?? [] { walk(w, 0) }
        muteEl = mute; deafenEl = deafen; leaveEl = leave
        if leave != nil, (mute == nil || deafen == nil) {
            log("디스코드 음성: 연결 끊기는 찾았지만 음소거 스위치를 못 찾음(요소 \(visited)개)")
        }
    }

    private func publish(_ new: VoiceState) {
        var s = new
        // 연결이 이어지는 동안은 처음 알아챈 시각을 그대로 두고, 새로 연결되면 지금부터 센다
        s.since = s.connected ? (state.connected ? state.since : Date()) : nil
        guard s != state else { return }
        state = s
        log("디스코드 음성: 연결 \(s.connected) 마이크 음소거 \(s.muted) 헤드셋 음소거 \(s.deafened)")
        DispatchQueue.main.async { self.onChange(s) }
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
