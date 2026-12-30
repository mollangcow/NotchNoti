// ControlCenter.swift: 제어 센터: 알림 센터(대시보드) 위쪽 줄의 오른쪽 끝, 버튼을 모아 두는 자리(2026-12-30 상우님).
// 새 버튼은 dashboardControlCenter의 HStack에 넣고, 켜고 끄는 스위치는 설정 → 제어 센터(ControlCenterSettings.swift)에 둔다.

import SwiftUI

extension NotchView {
    /// 제어 센터의 버튼들. 맨 오른쪽 기호의 끝을 카드 선에 맞춘다.
    /// 날짜처럼 볼륨, 밝기, 한/A 표시가 위쪽 줄에 뜨는 동안은 숨긴다.
    @ViewBuilder
    func dashboardControlCenter(w: CGFloat) -> some View {
        if model.dashboard && !model.emojiMode {
            HStack(spacing: NotchModel.controlCenterGap) {
                if model.showsCalculatorButton {
                    ControlCenterButton(name: model.calculatorReady ? "계산기" : "계산기 준비 중", symbol: "plus.forwardslash.minus", size: model.inlineArtSize,
                                        last: !model.showsTimerButton && !model.showsStopwatchButton, isRunning: !model.calculatorReady) { send(.calculatorButton) } running: {
                        ProgressView().controlSize(.mini).environment(\.colorScheme, .dark)
                    }
                }
                if model.showsTimerButton { TimerButton(state: model.timer, size: model.inlineArtSize, last: !model.showsStopwatchButton) { send(.timerMenu) } }
                if model.showsStopwatchButton { StopwatchButton(state: model.timer, size: model.inlineArtSize) { send(.stopwatchButton) } }
            }
            .opacity(model.inline == .hud ? 0 : 1)
            .allowsHitTesting(model.inline != .hud)
            .padding(.trailing, model.controlCenterTrailing(in: w))
            .padding(.top, model.dashHeaderShift)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .transition(.asymmetric(insertion: .opacity.animation(dashContentIn), removal: .opacity.animation(easeOutAnim(0.1))))
        }
    }
}

extension NotchModel {
    /// 제어 센터 버튼 사이 간격
    static let controlCenterGap: CGFloat = 4
    /// 모양 오른쪽 끝에서 제어 센터 맨 오른쪽 버튼까지(버튼 안쪽 여백 6pt만큼 나가 기호가 카드 선에 온다)
    func controlCenterTrailing(in w: CGFloat) -> CGFloat { dashEdge(in: w) + dashHeaderInset - 6 }
}

/// 제어 센터 버튼의 공통 모양: 흰 기호, 마우스를 올리면 옅은 원 배경. 도는 중(running)이면 기호 대신 running의 그림을 보인다.
/// dimmed: 지금은 쓸 수 없음(누르면 까닭을 메뉴로 보인다)
/// 마우스를 올리고 있으면 아래에 이름(name)이 뜬다. 기본 도움말(.help)은 앱이 앞에 있을 때만 떠서, 늘 뒤에서 도는 이 앱에서는
/// 보이지 않아 직접 그린다(2026-12-30 상우님 요청).
struct ControlCenterButton<Running: View>: View {
    let name: LocalizedStringKey
    let symbol: String
    let size: CGFloat
    /// 맨 오른쪽 버튼: 이름이 모양 밖으로 잘리지 않게 오른쪽 끝을 버튼에 맞춘다
    var last = false
    var isRunning = false
    var dimmed = false
    let action: () -> Void
    @ViewBuilder let running: Running
    @State private var hovering = false
    @State private var nameShown = false

    var body: some View {
        Button {
            nameShown = false
            action()
        } label: {
            Group {
                if isRunning {
                    running
                } else {
                    Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .opacity(dimmed ? 0.35 : hovering ? 1 : 0.8)
                }
            }
            .frame(width: size, height: size)
            .background(Circle().fill(Color.white.opacity(hovering ? 0.14 : 0)))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(name))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
        .overlay(alignment: last ? .topTrailing : .top) {
            if nameShown { HoverName(name: name).offset(y: size + 3).transition(.opacity) }
        }
        // 스쳐 지나갈 때는 뜨지 않게 조금 기다린다
        .task(id: hovering) {
            if hovering { try? await Task.sleep(for: .seconds(0.35)) }
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.12)) { nameShown = hovering }
        }
    }
}

/// 버튼 아래에 뜨는 이름표
struct HoverName: View {
    let name: LocalizedStringKey
    var body: some View {
        Text(name)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Capsule().fill(Color(white: 0.24)))
            .allowsHitTesting(false)
    }
}
