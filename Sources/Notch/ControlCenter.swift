// ControlCenter.swift: 제어 센터: 알림 센터(대시보드) 위쪽 줄의 오른쪽 끝, 버튼을 모아 두는 자리(2026-12-30 상우님).
// 물리 노치 오른쪽 자리는 최대 3칸이 한계이므로, 켠 버튼이 3개 이하면 그대로 두고 4개 이상이면
// 앞 2개 + 더보기(⊞) 버튼으로 줄여 노치와 겹치지 않게 한다. ⊞를 누르면 대시보드 맨 위에 나머지 도구 줄이 펼쳐진다.

import SwiftUI

enum ControlCenterItem: String, CaseIterable, Identifiable {
    case clipboard, capture, calculator, timer, stopwatch
    var id: Self { self }
}

extension NotchView {
    /// 제어 센터의 위쪽 버튼들(최대 3칸). 맨 오른쪽 기호의 끝을 카드 선에 맞춘다.
    /// 날짜처럼 볼륨, 밝기, 한/A 표시가 위쪽 줄에 뜨는 동안은 숨긴다.
    @ViewBuilder
    func dashboardControlCenter(w: CGFloat) -> some View {
        if model.dashboard && !model.emojiMode && !model.clipboardMode {
            let top = model.topControlItems
            let hasOverflow = !model.overflowControlItems.isEmpty
            HStack(spacing: NotchModel.controlCenterGap) {
                ForEach(Array(top.enumerated()), id: \.element) { i, item in
                    topButton(for: item, last: !hasOverflow && i == top.count - 1)
                }
                if hasOverflow {
                    let overflowActive = (model.overflowControlItems.contains(.timer) && model.timer.counting)
                        || (model.overflowControlItems.contains(.stopwatch) && model.timer.stopwatch)
                    ControlCenterButton(name: "더보기", symbol: "square.grid.2x2", size: model.inlineArtSize,
                                        last: true, active: model.controlCenterExpanded, dot: overflowActive) {
                        send(.toggleControlCenter)
                    } running: { EmptyView() }
                }
            }
            .opacity(model.inline == .hud ? 0 : 1)
            .allowsHitTesting(model.inline != .hud)
            .padding(.trailing, model.controlCenterTrailing(in: w))
            .padding(.top, model.dashHeaderShift)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .transition(.asymmetric(insertion: .opacity.animation(dashContentIn), removal: .opacity.animation(easeOutAnim(0.1))))
        }
    }

    @ViewBuilder
    private func topButton(for item: ControlCenterItem, last: Bool) -> some View {
        switch item {
        case .clipboard:
            ControlCenterButton(name: "클립보드", symbol: "clipboard", size: model.inlineArtSize, last: last) {
                send(.clipboardButton)
            } running: { EmptyView() }
        case .capture:
            ControlCenterButton(name: "스크롤 캡처", symbol: "arrow.down.to.line.compact", size: model.inlineArtSize, last: last) {
                send(.captureButton)
            } running: { EmptyView() }
        case .calculator:
            ControlCenterButton(name: model.calculatorReady ? "계산기" : "계산기 준비 중", symbol: "plus.forwardslash.minus",
                                size: model.inlineArtSize, last: last, isRunning: !model.calculatorReady) {
                send(.calculatorButton)
            } running: {
                ProgressView().controlSize(.mini).environment(\.colorScheme, .dark)
            }
        case .timer:
            TimerButton(state: model.timer, size: model.inlineArtSize, last: last) { send(.timerMenu) }
        case .stopwatch:
            StopwatchButton(state: model.timer, size: model.inlineArtSize, last: last) { send(.stopwatchButton) }
        }
    }
}

/// ⊞ 버튼을 눌렀을 때 대시보드 맨 위에 펼쳐지는 나머지 도구 줄(바깥 상자 없이 캡슐 버튼만, 높이 32pt)
struct ControlCenterDrawer: View {
    @ObservedObject var model: NotchModel
    var send: (NotchViewAction) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(model.overflowControlItems) { item in
                drawerPill(for: item)
            }
        }
        .frame(height: NotchModel.controlDrawerHeight)
    }

    @ViewBuilder
    private func drawerPill(for item: ControlCenterItem) -> some View {
        switch item {
        case .clipboard:
            DrawerPillButton(title: String(localized: "클립보드"), symbol: "clipboard") {
                send(.clipboardButton)
            }
        case .capture:
            DrawerPillButton(title: String(localized: "스크롤 캡처"), symbol: "arrow.down.to.line.compact") {
                send(.captureButton)
            }
        case .calculator:
            DrawerPillButton(title: model.calculatorReady ? String(localized: "계산기") : String(localized: "계산기 준비 중"),
                             symbol: "plus.forwardslash.minus", spinning: !model.calculatorReady) {
                send(.calculatorButton)
            }
        case .timer:
            DrawerPillButton(title: String(localized: "타이머"), symbol: "timer",
                             accent: model.timer.counting, dimmed: model.timer.stopwatch) {
                send(.timerMenu)
            }
        case .stopwatch:
            DrawerPillButton(title: String(localized: "스톱워치"), symbol: "stopwatch",
                             accent: model.timer.stopwatch, dimmed: model.timer.counting) {
                send(.stopwatchButton)
            }
        }
    }
}

private struct DrawerPillButton: View {
    let title: String
    let symbol: String
    var accent = false
    var dimmed = false
    var spinning = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if spinning {
                    ProgressView().controlSize(.mini).environment(\.colorScheme, .dark)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: DashboardLook.headerSize, weight: .semibold))
                        .foregroundStyle(accent ? TimerLook.tint : Color.white)
                }
                Text(verbatim: title)
                    .font(.system(size: DashboardLook.headerSize, weight: .medium))
                    .foregroundStyle(accent ? TimerLook.tint : Color.white)
                    .lineLimit(1)
            }
            .opacity(dimmed ? 0.35 : (hovering ? 1 : 0.85))
            .frame(maxWidth: .infinity)
            .frame(height: DashboardLook.roundButton)
            .background(Capsule().fill(Color.white.opacity(hovering ? 0.22 : 0.12)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(easeOutAnim(0.12)) { hovering = h } }
    }
}

extension NotchModel {
    /// 제어 센터 버튼 사이 간격
    static let controlCenterGap: CGFloat = 4
    /// 모양 오른쪽 끝에서 제어 센터 맨 오른쪽 버튼까지(버튼 안쪽 여백 6pt만큼 나가 기호가 카드 선에 온다)
    func controlCenterTrailing(in w: CGFloat) -> CGFloat { dashEdge(in: w) + dashHeaderInset - 6 }
}

/// 제어 센터 버튼의 공통 모양: 흰 기호, 마우스를 올리면 옅은 원 배경. 도는 중(running)이면 기호 대신 running의 그림을 보인다.
/// active: 펼쳐진 상태(원 배경 유지), dot: 접힌 도구 안에 도는 타이머/스톱워치가 있을 때 작은 주황 점
struct ControlCenterButton<Running: View>: View {
    let name: LocalizedStringKey
    let symbol: String
    let size: CGFloat
    /// 맨 오른쪽 버튼: 이름이 모양 밖으로 잘리지 않게 오른쪽 끝을 버튼에 맞춘다
    var last = false
    var isRunning = false
    var dimmed = false
    var active = false
    var dot = false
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
                        .opacity(dimmed ? 0.35 : (active || hovering) ? 1 : 0.8)
                }
            }
            .frame(width: size, height: size)
            .background(Circle().fill(Color.white.opacity(active ? 0.18 : (hovering ? 0.14 : 0))))
            .overlay {
                if dot && !active {   // 기호 가운데에서 잰다(버튼 모서리에서 재면 버튼이 작은 아일랜드에서 기호를 덮는다)
                    Circle().fill(TimerLook.tint).frame(width: 5, height: 5).offset(x: 8.5, y: -8.5)
                }
            }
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
