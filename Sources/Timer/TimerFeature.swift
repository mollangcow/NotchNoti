// TimerFeature.swift: 타이머와 스톱워치 기능. 노치의 버튼과 메뉴에서 온 일을 처리하고, 타이머가 끝나면 소리를 내고 알린다.
// 타이머와 스톱워치는 한 번에 하나만 돈다: 하나가 도는 동안에는 다른 하나를 시작하지 못한다(메뉴에서도 막는다).
//
// macOS 시계 앱의 타이머와는 따로 돈다(시스템 타이머를 읽거나 바꾸지 않는다).

import Cocoa

final class TimerFeature: Feature {
    private let update: (TimerState) -> Void
    /// 점검에서 시각을 바꿔 보고, 저장과 소리를 막으려고 밖에서 받는다
    private let now: () -> Date
    private let live: Bool
    private var fire: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var sound: NSSound?

    private(set) var state = TimerState() {
        didSet {
            guard state != oldValue else { return }
            save()
            schedule()
            update(state)
        }
    }

    init(live: Bool = true, now: @escaping () -> Date = Date.init, update: @escaping (TimerState) -> Void) {
        self.live = live
        self.now = now
        self.update = update
    }

    func start() {
        restore()
        // 잠자는 동안에는 Timer가 멈추므로 깨어나면 바로 다시 본다
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.check()
            self?.schedule()
        }
    }

    func handle(_ event: NotchEvent) -> Bool {
        guard case .timer(let action) = event else { return false }
        perform(action)
        return true
    }

    func perform(_ action: TimerAction) {
        var s = state
        switch action {
        case .start(let t):
            guard t > 0 else { return }
            guard !s.stopwatch else { log("타이머: 스톱워치가 도는 동안에는 시작하지 않음"); return }
            s = TimerState(chosen: t, total: t, endsAt: now().addingTimeInterval(t))
        case .stopwatch:
            guard !s.counting else { log("타이머: 타이머가 도는 동안에는 스톱워치를 시작하지 않음"); return }
            guard !s.stopwatch else { return }
            s = .stopwatch(from: now())
        case .reset:
            guard s.stopwatch else { return }
            s = .stopwatch(from: now(), paused: true)
        case .restart:
            guard s.chosen > 0 else { return }
            s = TimerState(chosen: s.chosen, total: s.chosen, endsAt: now().addingTimeInterval(s.chosen))
        case .pauseOrResume:
            if let left = s.pausedLeft {
                s.pausedLeft = nil
                s.endsAt = now().addingTimeInterval(left)
            } else if s.endsAt != nil {
                s.pausedLeft = s.left(at: now())
                s.endsAt = nil
            } else if let e = s.pausedElapsed {
                s = .stopwatch(from: now(), elapsed: e)
            } else if s.startedAt != nil {
                s = .stopwatch(from: now(), elapsed: s.elapsed(at: now()), paused: true)
            }
        case .addMinute:
            guard s.counting else { return }
            s.total += 60
            if let left = s.pausedLeft { s.pausedLeft = left + 60 }
            s.endsAt = s.endsAt?.addingTimeInterval(60)
        case .cancel, .closeDone: s = TimerState()
        }
        sound?.stop()
        log("타이머: \(action)")
        state = s
    }

    /// 끝나는 시각이 지났으면 끝낸다. 스톱워치는 글자 자릿수가 늘 때(10분, 1시간, 10시간) 폭의 기준을 넓힌다.
    func check() {
        if state.startedAt != nil {
            let span = TimerState.stopwatchSpan(state.elapsed(at: now()))
            if span != state.total { state.total = span }
            return
        }
        guard let end = state.endsAt, end <= now() else { return }
        log("타이머: 끝남(\(Int(state.total))초)")
        state = TimerState(chosen: state.chosen, total: state.total, done: true)
        guard live else { return }
        sound = NSSound(named: "Glass")
        sound?.play()
    }

    private func schedule() {
        fire?.invalidate()
        fire = nil
        // 스톱워치는 자릿수가 늘어나는 때에 맞춰 깨어난다
        let stopwatchNext = state.total < TimerState.stopwatchSpan(.infinity) ? state.startedAt?.addingTimeInterval(state.total + 1) : nil
        guard live, let end = state.endsAt ?? stopwatchNext else { return }
        let t = Timer(timeInterval: max(0.01, end.timeIntervalSince(now())), repeats: false) { [weak self] _ in
            self?.check()
            self?.schedule()   // 조금 일찍 울렸으면 남은 만큼 다시 기다린다
        }
        t.tolerance = 0.05
        fire = t
        RunLoop.main.add(t, forMode: .common)   // 메뉴를 열어 둔 동안에도 울리게
    }

    // MARK: 앱을 다시 켜도(업데이트 등) 이어지게

    private func save() {
        guard live else { return }
        let key = SettingKey.timerState.rawValue
        guard state.active else { UserDefaults.standard.removeObject(forKey: key); return }
        var d = ["chosen": state.chosen, "total": state.total]
        d["ends"] = state.endsAt?.timeIntervalSince1970
        d["left"] = state.pausedLeft
        d["started"] = state.startedAt?.timeIntervalSince1970
        d["elapsed"] = state.pausedElapsed
        UserDefaults.standard.set(d, forKey: key)
    }

    private func restore() {
        guard live, let d = UserDefaults.standard.dictionary(forKey: SettingKey.timerState.rawValue) as? [String: Double] else { return }
        // 스톱워치: 꺼져 있던 시간도 흐른 시간에 들어간다. 시작 시각이 앞날이면(시계를 바꿈) 버린다.
        if let started = d["started"].map({ Date(timeIntervalSince1970: $0) }) {
            guard started <= now() else { save(); return }
            state = .stopwatch(from: now(), elapsed: now().timeIntervalSince(started))
            return
        }
        if let e = d["elapsed"], e >= 0 { state = .stopwatch(from: now(), elapsed: e, paused: true); return }
        let s = TimerState(chosen: d["chosen"] ?? 0, total: d["total"] ?? 0, endsAt: d["ends"].map { Date(timeIntervalSince1970: $0) }, pausedLeft: d["left"])
        // 꺼져 있던 사이 끝난 지 10분이 넘었으면 이제 와서 울리지 않는다
        if let end = s.endsAt, now().timeIntervalSince(end) > 600 { save(); return }
        guard s.active, s.total > 0 else { return }
        state = s
        check()
    }
}
