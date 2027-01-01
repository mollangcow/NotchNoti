// TimerState.swift: 타이머와 스톱워치의 상태(노치에 보일 값)와 시간 글자

import Foundation

/// 타이머에서 할 수 있는 일(메뉴, 카드의 버튼)
enum TimerAction: Equatable {
    case start(TimeInterval)
    case pauseOrResume
    case addMinute
    case cancel
    /// 끝난 뒤: 같은 시간으로 다시 시작, 끝남 표시 닫기
    case restart, closeDone
    /// 스톱워치: 시작, 0으로 되돌리기(멈춘 채로). 일시정지와 끝내기는 타이머와 같은 pauseOrResume, cancel을 쓴다.
    case stopwatch, reset
}

/// 타이머 하나의 상태. 남은 시간은 끝나는 시각에서 계산하므로 1초마다 상태를 바꾸지 않는다.
/// 스톱워치도 이 상태에 함께 둔다(2026-12-30 상우님: 타이머와 스톱워치를 동시에 돌리지 않는다). 한 번에 하나만 돌 수 있고,
/// 노치와 아일랜드의 자리, 옆 알약, 알림 센터 카드를 타이머와 같이 쓴다.
struct TimerState: Equatable {
    /// 고른 시간(다시 시작할 때 쓴다)과, 1분 추가까지 더한 전체 시간(고리의 기준)
    var chosen: TimeInterval = 0
    var total: TimeInterval = 0
    /// 끝나는 시각. 일시정지 중이면 nil이고 pausedLeft에 남은 시간이 있다.
    var endsAt: Date?
    var pausedLeft: TimeInterval?
    /// 시간이 다 되어 끝남 표시를 보이는 중인지
    var done = false
    /// 스톱워치: 0초였을 시각(도는 중). 일시정지 중이면 nil이고 pausedElapsed에 흐른 시간이 있다.
    /// 스톱워치의 total은 지금 글자 자릿수에서 보일 수 있는 가장 큰 시간이다(stopwatchSpan, 폭의 기준).
    var startedAt: Date?
    var pausedElapsed: TimeInterval?

    /// 타이머가 도는 중이거나 일시정지 중
    var counting: Bool { endsAt != nil || pausedLeft != nil }
    /// 스톱워치가 도는 중이거나 일시정지 중
    var stopwatch: Bool { startedAt != nil || pausedElapsed != nil }
    /// 타이머나 스톱워치가 도는 중이거나 일시정지 중
    var active: Bool { counting || stopwatch }
    var paused: Bool { pausedLeft != nil || pausedElapsed != nil }

    /// 스톱워치에서 흐른 시간
    func elapsed(at now: Date) -> TimeInterval { max(0, pausedElapsed ?? startedAt.map { now.timeIntervalSince($0) } ?? 0) }
    /// 흐른 시간의 글자 자릿수에서 보일 수 있는 가장 큰 시간: 9:59, 59:59, 9:59:59, 그 뒤
    static func stopwatchSpan(_ elapsed: TimeInterval) -> TimeInterval {
        elapsed < 600 ? 599 : elapsed < 3600 ? 3599 : elapsed < 36000 ? 35999 : 359999
    }
    /// 스톱워치를 0초부터(멈춘 채로 시작하려면 paused)
    static func stopwatch(from now: Date, elapsed: TimeInterval = 0, paused: Bool = false) -> TimerState {
        var s = TimerState(total: stopwatchSpan(elapsed))
        if paused { s.pausedElapsed = elapsed } else { s.startedAt = now.addingTimeInterval(-elapsed) }
        return s
    }

    func left(at now: Date) -> TimeInterval { max(0, pausedLeft ?? endsAt?.timeIntervalSince(now) ?? 0) }
    /// 남은 비율(1에서 0으로)
    func fraction(at now: Date) -> Double { total > 0 ? min(1, left(at: now) / total) : 0 }
    /// 남은 시간 글자("4:59"). 화면이 조금 일찍 그려져도 1초 많게 보이지 않게 0.05초를 뺀다.
    /// 스톱워치는 흐른 시간이고, 조금 일찍 그려져도 1초 적게 보이지 않게 0.05초를 더한다. hundredths면 0.01초까지("1:23.45").
    func text(at now: Date, hundredths: Bool = false) -> String {
        guard stopwatch else { return Self.clock(Int((left(at: now) - 0.05).rounded(.up))) }
        let e = elapsed(at: now)
        if hundredths {
            let c = Int((e * 100).rounded())   // 0.01초 단위로 먼저 맞춘다(초와 소수 자리가 어긋나지 않게)
            return Self.clock(c / 100) + String(format: ".%02d", c % 100)
        }
        return Self.clock(Int(e + 0.05))
    }
    /// 노치 한 칸에 들어가는 짧은 글자: 10분 미만은 "3:41", 그 뒤로는 분이나 시간만("12분", "1시간")
    func slotText(at now: Date) -> String {
        let s = max(0, stopwatch ? Int(elapsed(at: now) + 0.05) : Int((left(at: now) - 0.05).rounded(.up)))
        if s < 600 { return Self.clock(s) }
        let hours = s >= 3600
        let units: Set<Duration.UnitsFormatStyle.Unit> = hours ? [.hours] : [.minutes]
        return Duration.seconds(hours ? s / 3600 * 3600 : s / 60 * 60)
            .formatted(.units(allowed: units, width: .narrow).locale(AppLanguage.locale))
    }
    /// 이 타이머에서 가장 넓은 글자(폭을 고정해 숫자가 줄어도 모양이 흔들리지 않게)
    var widestText: String { String(Self.clock(Int(total)).map { $0.isNumber ? "0" : $0 }) }

    static func clock(_ s: Int) -> String {
        let s = max(0, s)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
    /// 시간 이름("5분", "1분 30초")을 앱 언어로
    static func name(_ s: TimeInterval) -> String {
        Duration.seconds(Int(s)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(AppLanguage.locale))
    }
    /// 직접 입력한 글자를 초로: "5"는 5분, "1:30"은 1분 30초, "1:00:00"은 1시간. 24시간 이상이나 잘못된 글자는 nil.
    static func parse(_ text: String) -> TimeInterval? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard (1...3).contains(parts.count), parts.allSatisfy({ $0 != nil && $0! >= 0 && $0! < 1440 }) else { return nil }
        let n = parts.map { $0! }
        guard n.dropFirst().allSatisfy({ $0 < 60 }) else { return nil }
        let s = n.count == 1 ? n[0] * 60 : n.reduce(0) { $0 * 60 + $1 }
        return s > 0 && s < 86400 ? TimeInterval(s) : nil
    }
}
