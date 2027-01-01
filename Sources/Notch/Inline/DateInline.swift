// DateInline.swift: 노치 화면(NotchView) 중 날짜와 시간, 알림 센터 위쪽 줄

import Cocoa
import SwiftUI

extension NotchView {
    /// 아일랜드가 비어 있을 때 가운데 날짜나 시간(설정). 시간은 매분 바뀐다.
    @ViewBuilder
    func islandIdleInfo() -> some View {
        let info = model.islandIdle
        // 날짜는 대시보드 날짜와 이어서 움직이도록 islandDate가 따로 그린다
        let active = model.form == .island && model.idleTextShown && info == .time
        let ink = model.idleInk
        Text(info.text(at: model.idleNow))   // 알약 폭과 같은 시각(model.idleNow)
            .font(.system(size: model.inlineTextSize, weight: model.metrics.textWeight).monospacedDigit())
            .foregroundStyle(Color.white)   // 시스템 알약처럼 흰색 100%(2026-12-17)
            .lineLimit(1)
            .contentTransition(.identity)
            // 진행 폭이 아니라 글자 모양이 알약 가운데 오게(좌우 여백이 같게)
            .offset(x: ink.advance / 2 - (ink.minX + ink.width / 2))
        .frame(height: model.inlineArtSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(active ? 1 : 0)
        .allowsHitTesting(false)
    }

    /// 아일랜드 날짜 하나. 비어 있을 때는 알약 가운데(인라인 글자 크기), 빈 상태에서 대시보드를 열면 같은 글자가
    /// 대시보드 왼쪽 위 날짜 자리(13pt)로 미끄러지며 커지고, 닫으면 다시 가운데로 돌아온다(2026-12-07 사용자 요청).
    /// 크기는 13pt로 그려 두고 scaleEffect로 줄여, 글자 크기도 위치와 함께 부드럽게 바뀌게 한다.
    @ViewBuilder
    func islandDate(w: CGFloat) -> some View {
        let on = model.form == .island && model.islandIdle == .date
        let idle = model.idleTextShown
        let inDash = model.dashboard && !model.emojiMode && !model.clipboardMode && model.inline != .hud && model.dashFromIdle && model.showsDashDate
        let base: CGFloat = 13
        let scale = model.dashboard ? 1 : model.inlineTextSize / base
        let ink = Island.ink(Self.dateFormatter.string(from: model.idleNow), .monospacedDigitSystemFont(ofSize: base, weight: model.metrics.textNSWeight))
        // 대시보드: 아래 카드와 같은 왼쪽 선. 그 밖: 글자 모양(줄인 크기)이 알약 가운데 오게(좌우 여백이 같게)
        let x = model.dashboard ? model.dashEdge(in: w) + model.dashHeaderInset : (w - ink.width * scale) / 2 - ink.minX * scale
        Text(Self.dateFormatter.string(from: model.idleNow))   // 알약 폭과 같은 시각(model.idleNow)
            .font(.system(size: base, weight: model.metrics.textWeight).monospacedDigit())
            .foregroundStyle(Color.white)   // 시스템 알약처럼 흰색 100%(2026-12-17)
            .lineLimit(1)
            .fixedSize()
            .contentTransition(.identity)
        .scaleEffect(scale, anchor: .leading)
        .frame(height: model.inlineArtSize)
        .padding(.leading, x)
        .padding(.top, model.dashHeaderShift)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(on && (idle || inDash) ? 1 : 0)
        .allowsHitTesting(false)
    }

    /// 대시보드 맨 위 노치 줄 왼쪽의 오늘 날짜("12월 6일 (일)"). 아래 커버·알림 목록과 같은 왼쪽 선(dashPadH)에 맞추고,
    /// 높이는 다른 인라인 글자와 같이 위에서 14pt. 1분마다 다시 그려 자정이 지나면 날짜가 바뀐다.
    @ViewBuilder
    func dashboardDate(w: CGFloat) -> some View {
        // 대시보드에서 볼륨·밝기·한/A 표시가 노치 줄에 뜨면 날짜와 겹치므로, 그동안은 날짜를 숨겼다가 끝나면 다시 보인다.
        // 숨김은 빼고 넣기가 아니라 투명도로 해서, HUD가 나타나는 것과 같은 애니메이션 안에서 교차해 바뀌게 한다.
        // 아일랜드에서 빈 알약 날짜를 이어 쓰는 중이면 그 날짜(islandDate)가 이 자리로 온다
        if model.dashboard && !model.emojiMode && !model.clipboardMode && !model.islandDateLinked && model.showsDashDate {
            TimelineView(.everyMinute) { ctx in
                Text(Self.dateFormatter.string(from: ctx.date))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .lineLimit(1)
            }
            .frame(height: model.inlineArtSize)
            .opacity(model.inline == .hud ? 0 : 1)
            .padding(.leading, model.dashEdge(in: w) + model.dashHeaderInset)
            .padding(.top, model.dashHeaderShift)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .transition(.asymmetric(
                insertion: .opacity.animation(dashContentIn),
                removal: .opacity.animation(easeOutAnim(0.1))))
        }
    }

    /// 이모지 패널의 위쪽 줄(날짜 자리): 마우스를 올린 이모지의 이름, 없으면 "이모지"
    @ViewBuilder
    func emojiTitle(w: CGFloat) -> some View {
        if model.dashboard && model.emojiMode {
            Text(model.emojiHover.isEmpty ? String(localized: "이모지") : model.emojiHover)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(model.emojiHover.isEmpty ? 0.6 : 0.9))
                .lineLimit(1)
                .frame(height: model.inlineArtSize)
                .opacity(model.inline == .hud ? 0 : 1)
                .padding(.leading, model.dashEdge(in: w) + model.dashHeaderInset)
                .padding(.top, model.dashHeaderShift)
                // 이름이 길어도 실제 노치(카메라) 자리에 걸리지 않게. 아일랜드는 피할 자리가 없어 대시보드 안쪽 폭까지 쓴다.
                .frame(maxWidth: model.form == .notch ? (w - model.notch.width) / 2 - 8 : w - model.dashEdge(in: w) - model.dashPadH,
                       maxHeight: .infinity, alignment: .topLeading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .transition(.asymmetric(
                    insertion: .opacity.animation(dashContentIn),
                    removal: .opacity.animation(easeOutAnim(0.1))))
        }
    }

    /// 클립보드 패널의 위쪽 줄: 왼쪽 "< 클립보드"(뒤로가기), 오른쪽 닫기(×) 버튼(미리보기 중에는 해상도/종류 함께 표시)
    @ViewBuilder
    func clipboardHeader(w: CGFloat) -> some View {
        if model.dashboard && model.clipboardMode {
            HStack {
                Button { send(.clipboard(.back)) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.55))
                        Text("클립보드")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.92))
                    }
                    .frame(height: model.inlineArtSize)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    if let preview = model.clipboardPreviewEntry {
                        let rightInfo = preview.kind == .image ? preview.resolutionText : preview.kind.label
                        if !rightInfo.isEmpty {
                            Text(verbatim: rightInfo)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.5))
                                .lineLimit(1)
                                .transition(.opacity)
                        }
                    }
                    ClipboardCloseButton(size: model.inlineArtSize) { send(.clipboard(.close)) }
                }
            }
            .opacity(model.inline == .hud ? 0 : 1)
            .allowsHitTesting(model.inline != .hud)
            .padding(.leading, model.dashEdge(in: w) + model.dashHeaderInset)
            .padding(.trailing, model.controlCenterTrailing(in: w))
            .padding(.top, model.dashHeaderShift)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(.asymmetric(
                insertion: .opacity.animation(dashContentIn),
                removal: .opacity.animation(easeOutAnim(0.1))))
        }
    }

    /// 날짜 줄(대시보드, 빈 알약): 월, 일, 요일을 앱 언어 형식으로("12월 30일 (월)", "Mon, Dec 30")
    static let dateFormatter = AppLanguage.formatter(template: "MMMdE")

    /// 빈 알약 시계 글자: 설정한 표기(24시간 "22:10", 12시간 "오후 10:10")로
    static func timeString(_ d: Date, _ format: Island.ClockFormat = Island.clock) -> String {
        (format == .h24 ? time24 : time12).string(from: d)
    }

    private static let time24 = AppLanguage.formatter(template: Island.ClockFormat.h24.template)
    private static let time12 = AppLanguage.formatter(template: Island.ClockFormat.h12.template)
}
