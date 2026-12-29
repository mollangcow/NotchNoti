// TimerState.swift: 타이머 상태(노치에 보일 값)와 시간 글자

import Foundation

/// 타이머에서 할 수 있는 일(메뉴, 카드의 버튼)
enum TimerAction: Equatable {
    case start(TimeInterval)
    case pauseOrResume
    case addMinute
    case cancel
    /// 끝난 뒤: 같은 시간으로 다시 시작, 끝남 표시 닫기
    case restart, closeDone
}

/// 타이머 하나의 상태. 남은 시간은 끝나는 시각에서 계산하므로 1초마다 상태를 바꾸지 않는다.
struct TimerState: Equatable {
    /// 고른 시간(다시 시작할 때 쓴다)과, 1분 추가까지 더한 전체 시간(고리의 기준)
    var chosen: TimeInterval = 0
    var total: TimeInterval = 0
    /// 끝나는 시각. 일시정지 중이면 nil이고 pausedLeft에 남은 시간이 있다.
    var endsAt: Date?
    var pausedLeft: TimeInterval?
    /// 시간이 다 되어 끝남 표시를 보이는 중인지
    var done = false

    /// 도는 중이거나 일시정지 중
    var active: Bool { endsAt != nil || pausedLeft != nil }
    var paused: Bool { pausedLeft != nil }

    func left(at now: Date) -> TimeInterval { max(0, pausedLeft ?? endsAt?.timeIntervalSince(now) ?? 0) }
    /// 남은 비율(1에서 0으로)
    func fraction(at now: Date) -> Double { total > 0 ? min(1, left(at: now) / total) : 0 }
    /// 남은 시간 글자("4:59"). 화면이 조금 일찍 그려져도 1초 많게 보이지 않게 0.05초를 뺀다.
    func text(at now: Date) -> String { Self.clock(Int((left(at: now) - 0.05).rounded(.up))) }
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
