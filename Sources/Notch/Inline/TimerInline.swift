// TimerInline.swift: 노치 화면(NotchView) 중 타이머와 스톱워치: 남은 시간(스톱워치는 흐른 시간), 끝남 카드, 알림 센터의 버튼과 카드

import SwiftUI

/// 1초마다 다시 그리는 틀. 끝나는 시각에 맞춰 초가 바뀌고, 일시정지 중에는 그대로 둔다.
/// 스톱워치는 시작한 시각에 맞춰 초가 바뀌고, fast면 0.01초 자리를 보이려고 초당 30번 그린다(알림 센터 카드).
struct TimerTick<Content: View>: View {
    let state: TimerState
    var fast = false
    @ViewBuilder let content: (Date) -> Content
    var body: some View {
        if let end = state.endsAt {
            TimelineView(.periodic(from: end.addingTimeInterval(-86400), by: 1)) { content($0.date) }
        } else if let start = state.startedAt {
            if fast {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { content($0.date) }
            } else {
                TimelineView(.periodic(from: start, by: 1)) { content($0.date) }
            }
        } else {
            content(Date())
        }
    }
}

/// 남은 만큼 줄어드는 고리(스톱워치는 1분에 한 바퀴씩 차는 고리)
struct TimerRing: View {
    let state: TimerState
    let size: CGFloat
    let line: CGFloat
    var body: some View {
        TimerTick(state: state) { now in
            // 스톱워치는 남은 시간이 없어 1분에 한 바퀴씩 찬다
            let f = state.stopwatch ? (state.elapsed(at: now) + 0.05).truncatingRemainder(dividingBy: 60) / 60 : state.fraction(at: now)
            ZStack {
                Circle().stroke(TimerLook.tint.opacity(0.28), lineWidth: line)
                Circle().trim(from: 0, to: f)
                    .stroke(TimerLook.tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(state.stopwatch && f < 1.0 / 60 ? nil : .linear(duration: 1), value: f)
            }
            .padding(line / 2)
            .frame(width: size, height: size)
        }
        .opacity(state.paused ? 0.6 : 1)
    }
}

/// 색을 입힌 시계 기호. foregroundStyle로 칠하면 노치 화면에서 흰색으로 나와, 색을 기호 모양으로 잘라 쓴다.
struct TimerSymbol: View {
    /// 타이머는 "timer", 스톱워치는 "stopwatch"
    var name = "timer"
    let size: CGFloat
    let color: Color
    let box: CGFloat
    var body: some View {
        color.frame(width: box, height: box)
            .mask(Image(systemName: name).font(.system(size: size, weight: .semibold)))
    }
}

extension TimerState {
    /// 이 상태를 나타내는 기호
    var symbolName: String { stopwatch ? "stopwatch" : "timer" }
}

/// 남은 시간 글자(스톱워치는 흐른 시간). hundredths면 스톱워치의 0.01초 자리까지.
struct TimerText: View {
    let state: TimerState
    let size: CGFloat
    var weight: Font.Weight = .semibold
    var hundredths = false
    var body: some View {
        TimerTick(state: state, fast: hundredths) { now in
            Text(state.text(at: now, hundredths: hundredths))
                .font(.system(size: size, weight: weight).monospacedDigit())
                .foregroundStyle(TimerLook.tint)
                .lineLimit(1)
                .fixedSize()
        }
        .opacity(state.paused ? 0.6 : 1)
    }
}

/// 노치 한 칸(28pt)에 넣는 시간. 10분보다 짧으면 "3:41", 길면 칸에 맞게 "12분", "1시간"처럼 줄인다(초까지는 알약과 알림 센터에서).
struct TimerSlotText: View {
    let state: TimerState
    let box: CGFloat
    var body: some View {
        TimerTick(state: state) { now in
            let s = state.slotText(at: now)
            let font = NSFont.monospacedDigitSystemFont(ofSize: NotchModel.timerTextSize, weight: .semibold)
            // 실제 노치 밑으로 들어가 잘리지 않게 칸 안에 맞춘다. 숫자가 바뀌어도 크기가 흔들리지 않게 모두 0으로 바꿔 잰다.
            let k = min(1, box / max(Island.ink(String(s.map { $0.isNumber ? "0" : $0 }), font).width, 1))
            Text(verbatim: s)
                .font(.system(size: NotchModel.timerTextSize * k, weight: .semibold).monospacedDigit())
                .foregroundStyle(TimerLook.tint)
                .lineLimit(1)
                .fixedSize()
        }
        .opacity(state.paused ? 0.6 : 1)
        .frame(width: box, height: box)
    }
}

extension NotchView {
    /// 가운데 모양 안의 남은 시간. 타이머만 있으면 노치는 왼쪽에 고리와 오른쪽에 시간, 아일랜드는 시간만.
    /// 노치에서 다른 표시와 함께면 음악은 오른쪽 파형 자리에, 통화가 있으면 옆 알약(timerCapsule)에 보인다.
    /// 알약을 둘 자리가 없을 때만 왼쪽 칸(커버나 통화 파형 자리)에 넣는다(NotchModel.timerPlace).
    @ViewBuilder
    func inlineTimer(w: CGFloat) -> some View {
        let k = model.inline, notch = model.form == .notch
        if !model.dashboard, model.timer.active, k == .timer || model.timerInside {
            let edge = model.inlineEdge(in: w), left = k == .voice || k == .musicVoice
            ZStack {
                if k == .timer, notch {
                    TimerRing(state: model.timer, size: model.inlineSlotSize, line: 2.5)
                        .padding(.leading, edge + model.inlineSlotInset)
                        .padding(.top, model.inlineSlotTop)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                if notch {
                    TimerSlotText(state: model.timer, box: model.inlineSlotSize)
                        .padding(left ? .leading : .trailing, edge + model.inlineSlotInset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: left ? .topLeading : .topTrailing)
                } else {
                    TimerText(state: model.timer, size: model.inlineTextSize)
                        .frame(height: model.inlineArtSize)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    /// 다른 표시와 함께일 때 옆에 뜨는 타이머 알약(노치 오른쪽에 자리가 없으면 왼쪽). 가운데 모양 뒤에서 나왔다가 들어간다.
    func timerCapsule(mainWidth w: CGFloat) -> some View {
        let shown = model.sideTimer, h = model.timerPillHeight, tw = model.timerPillWidth
        return ZStack {
            // 취소하면 "0:00"으로 바뀌지 않고 보이던 글자 그대로 흐려지게, 도는 동안에만 둔다
            if model.timer.active {
                TimerText(state: model.timer, size: Island.textSize(height: h)).transition(.opacity)
            }
        }
        .frame(width: tw, height: h)
        .background(NotchShape(top: 0, bottom: h / 2, island: true).fill(Color.black.opacity(model.hasNotch ? 1 : Island.fillOpacity)))
        .offset(x: !shown ? max(0, w - tw) : model.sideTimerLeft ? -tw - model.sideTimerOffset : w + model.sideTimerOffset, y: model.timerPillTop)
        .opacity(shown ? 1 : 0)
        .allowsHitTesting(false)
    }

    /// 시간이 다 됐을 때의 카드(살짝 펼침 알림과 같은 모양). ×나 다시 시작을 누를 때까지 남는다.
    var timerDoneCard: some View {
        let p = model.peek, notch = model.form == .notch
        return HStack(alignment: .center, spacing: p.gap) {
            TimerSymbol(size: p.icon * 0.55, color: .black, box: p.icon)
                .background(Circle().fill(TimerLook.tint))
            VStack(alignment: .leading, spacing: 1) {
                Text("타이머 끝").font(.system(size: p.titleSize, weight: .semibold))
                Text("\(TimerState.name(model.timer.chosen)) 지남").font(.system(size: p.bodySize)).foregroundStyle(Color.white.opacity(0.85))
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                TimerPill(title: String(localized: "다시 시작"), height: notch ? 26 : 28) { send(.timer(.restart)) }
                DismissButton(size: notch ? 24 : 26, hit: 3) { send(.timer(.closeDone)) }
            }
        }
        .padding(.leading, p.leading)
        .padding(.trailing, p.trailing)
        .padding(.top, notch ? model.notch.height : 0)
        .frame(width: model.inlineWidth, height: model.peekHeight)
    }
}

/// 제어 센터의 타이머 버튼: 시계 기호, 타이머가 도는 중이면 줄어드는 고리. 스톱워치가 도는 동안에는 흐리게.
struct TimerButton: View {
    let state: TimerState
    let size: CGFloat
    /// 제어 센터의 맨 오른쪽 버튼인지(스톱워치 버튼을 껐을 때)
    var last = false
    let action: () -> Void
    var body: some View {
        ControlCenterButton(name: "타이머", symbol: "timer", size: size, last: last, isRunning: state.counting, dimmed: state.stopwatch, action: action) {
            TimerRing(state: state, size: 14, line: 2.4)
        }
    }
}

/// 제어 센터의 스톱워치 버튼: 스톱워치 기호, 도는 중이면 주황. 타이머가 도는 동안에는 흐리게.
struct StopwatchButton: View {
    let state: TimerState
    let size: CGFloat
    var last = true
    let action: () -> Void
    var body: some View {
        ControlCenterButton(name: "스톱워치", symbol: "stopwatch", size: size, last: last, isRunning: state.stopwatch, dimmed: state.counting, action: action) {
            TimerSymbol(name: "stopwatch", size: 13, color: TimerLook.tint, box: 16).opacity(state.paused ? 0.6 : 1)
        }
    }
}

/// 글자가 든 캡슐 버튼(1분 추가, 다시 시작)
struct TimerPill: View {
    let title: String
    let height: CGFloat
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(height: height)
                .background(Capsule().fill(Color.white.opacity(hovering ? 0.26 : 0.14)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

/// 알림 센터의 타이머 카드: 고리, 남은 시간, 1분 추가, 일시정지, 취소. 끝났으면 다시 시작과 닫기.
/// 스톱워치면 기호, 흐른 시간(0.01초까지), 일시정지, 끝내기. 멈춘 동안에는 초기화도 보인다.
struct TimerCard: View {
    let state: TimerState
    var onAction: (TimerAction) -> Void
    @Environment(\.cardRadius) private var cardRadius

    var body: some View {
        HStack(spacing: 12) {
            if state.stopwatch {
                TimerSymbol(name: "stopwatch", size: 18, color: .black, box: 34)
                    .background(Circle().fill(TimerLook.tint))
                    .opacity(state.paused ? 0.6 : 1)
            } else {
                TimerRing(state: state, size: 34, line: 4)
            }
            // 시간 아래에 설명을 두지 않는다(2026-12-30 상우님: 몇 시에 끝남, 일시정지됨 같은 말은 필요 없음)
            if state.done {
                Text("타이머 끝").font(.system(size: 14, weight: .semibold))
            } else {
                TimerText(state: state, size: 19, hundredths: state.stopwatch)
            }
            Spacer(minLength: 8)
            if state.done {
                TimerPill(title: String(localized: "다시 시작"), height: 32) { onAction(.restart) }
            } else if state.stopwatch {
                if state.paused, state.elapsed(at: Date()) > 0 {
                    TimerPill(title: String(localized: "초기화"), height: 32) { onAction(.reset) }
                }
                round(state.paused ? "play.fill" : "pause.fill", help: state.paused ? String(localized: "스톱워치 계속") : String(localized: "일시정지")) { onAction(.pauseOrResume) }
            } else {
                TimerPill(title: String(localized: "+1분"), height: 32) { onAction(.addMinute) }
                round(state.paused ? "play.fill" : "pause.fill", help: state.paused ? String(localized: "타이머 계속") : String(localized: "일시정지")) { onAction(.pauseOrResume) }
            }
            round("xmark", help: state.done ? String(localized: "닫기") : state.stopwatch ? String(localized: "스톱워치 끝내기") : String(localized: "타이머 취소")) {
                onAction(state.done ? .closeDone : .cancel)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 60)   // NotchModel.timerCardHeight와 같게(옆선 홈 위치)
        .background(RoundedRectangle(cornerRadius: cardRadius, style: .continuous).fill(Color.white.opacity(0.08)))
    }

    private func round(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color.white.opacity(0.12)))
                .contentShape(Circle())
        }
        .buttonStyle(VoiceButtonStyle(hoverFill: Color.white.opacity(0.12)))
        .help(help)
    }
}
