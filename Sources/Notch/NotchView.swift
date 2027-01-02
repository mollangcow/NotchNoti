// NotchView.swift: 노치 화면(NotchView): 검은 모양과 대시보드 틀, 인라인 표시를 겹치는 순서.
//
// 표시 하나하나는 Inline/에 있다. 따로 떨어진 뷰(struct)로 만들지 않고 NotchView를 나눈 것이다: 상태를 직접 지켜보는 뷰로 만들면
// 사라지는 중인 이전 표시까지 새 내용으로 다시 그려진다(알림이 이어서 올 때 빠지는 글자가 새 알림 글자로 바뀜).

import Cocoa
import SwiftUI
import Combine
import CoreAudio

// MARK: - 화면

struct NotchView: View {
    @ObservedObject var model: NotchModel
    /// 화면에서 생긴 동작을 컨트롤러로 보낸다(NotchActions.swift)
    var send: (NotchViewAction) -> Void

    /// 이전 내용은 위로 빠지고 새 내용은 아래에서 올라온다.
    static let swap = AnyTransition.asymmetric(
        insertion: .move(edge: .bottom).combined(with: .opacity),
        removal: .move(edge: .top).combined(with: .opacity))

    /// 살짝 펼친 알림: 모양이 먼저 내려오며 커지고 내용은 제자리에서 서서히 나타난다. 사라질 때는 내용이 먼저 흐려진다.
    static let peekFade = AnyTransition.asymmetric(
        insertion: .opacity.animation(dashContentIn), removal: .opacity.animation(easeOutAnim(0.12)))

    var body: some View {
        let showingInline = model.inline != .none
        let expanded = showingInline || model.dashboard
        // 대시보드가 열려 있으면 폭은 늘 대시보드 폭이다. 그동안 인라인 줄은 숨기므로(hideInline, HUD는 대시보드 폭 기준),
        // 넓은 알림 인라인이 와도 대시보드가 따라 넓어지지 않게 한다(2026-12-07: 예전엔 max(대시보드, 인라인)이라 늘어났다).
        let w = model.shapeWidth
        let h = model.peekShown ? model.peekHeight : model.notch.height
        // 모서리와 위쪽 오목 곡선(귀)의 반지름은 디자인 체계(노치, 아일랜드)에 따른다
        let style = model.style
        let island = model.form == .island
        let radius: CGFloat = model.dashboard ? style.dashboardRadius : model.peekShown ? model.peek.radius : (expanded ? model.inlineRadius : style.idleRadius)
        let topRadius: CGFloat = model.dashboard ? style.dashboardEar : (expanded ? style.inlineEar : style.idleEar)
        // 대시보드에 음악 플레이어가 있으면 플레이어와 알림 목록 사이(두 영역 사이 24pt 간격의 가운데) 양옆을 살짝 파낸다
        // 대시보드 묶음(음악 플레이어, 디스코드 통화 카드) 아래, 알림 목록과의 사이마다 홈을 판다(묶음 사이 간격의 가운데)
        let pinches: [CGFloat] = {
            guard style.pinches, model.dashboard, !model.emojiMode, !model.clipboardMode else { return [] }
            var out: [CGFloat] = []
            // 아일랜드는 위쪽 줄이 더 높고(dashHeaderExtra) 플레이어가 카드로 감싸여(musicCardInset) 그만큼 더한다(노치는 0)
            var y = model.notch.height + model.dashHeaderExtra + model.dashPadTop + model.controlDrawerOffset
            if model.music.hasTrack {
                y += model.cardArtSize + model.musicCardInset * 2
                out.append(y + model.dashSectionGap / 2); y += model.dashSectionGap
            }
            // 통화 카드와 타이머 카드는 한 묶음으로 보고 그 아래에만 홈을 판다(홈은 두 곳까지)
            if model.voice.connected { y += model.voiceCardHeight }
            if model.timerCardShown { y += model.timerCardHeight + (model.voice.connected ? model.dashSectionGap : 0) }
            if model.voice.connected || model.timerCardShown { out.append(y + model.dashSectionGap / 2) }
            return out
        }()
        let pinchDepth: CGFloat = pinches.isEmpty ? 0 : 5
        let pinchY = pinches.first ?? model.notch.height + model.dashPadTop + model.cardArtSize + model.dashSectionGap / 2
        let pinchY2 = pinches.count > 1 ? pinches[1] : 0

        // 대시보드가 열리면 노치 줄의 음악·알림은 숨긴다(아래 플레이어와 알림 목록에 같은 내용이 있다).
        // 볼륨·밝기 HUD는 키를 누른 순간의 반응이라 그대로 둔다.
        let hideInline = model.dashboard && model.inline != .hud
        // 한/A 표시는 처음부터 또렷하게 뜨므로, 그 자리에 있던 날짜, 음악, 알림은 흐려지며 겹치지 않게 바로 숨긴다
        let inputOnly = model.inline == .hud && model.hud.kind == .input && !model.dashboard

        VStack(spacing: 0) {
            ZStack {
                if !hideInline {
                    inlineRow
                        .id(model.seq)
                        .transition(model.peekShown ? Self.peekFade : Self.swap)
                }
            }
            .frame(width: w, height: h, alignment: .top)
            .clipped()
            .hiddenAtOnce(inputOnly)
            .contentShape(Rectangle())
            .onTapGesture { send(.tapInline) }

            if model.dashboard && model.dashHeaderExtra > 0 {
                // 아일랜드: 위쪽 줄(날짜, OSD)을 더 높여 큰 모서리에 걸리지 않게 한다
                Color.clear.frame(height: model.dashHeaderExtra)
            }
            if model.dashboard {
                // 대시보드는 클립보드가 열려 있는 동안 뷰 트리에서 빼지 않고 투명도만 낮춰, 되돌아올 때
                // MusicCard·알림 목록 재생성 비용 없이 0프레임부터 부드럽게 높이가 줄어들게 한다.
                ZStack(alignment: .top) {
                    if model.emojiMode {
                        EmojiPickerView(model: model, onPick: { send(.emoji($0)) })
                            .frame(width: model.dashboardWidth)
                            .transition(.asymmetric(
                                insertion: .opacity.animation(dashContentIn),
                                removal: .opacity.animation(easeOutAnim(0.1))))
                    } else {
                        DashboardView(model: model, send: send)
                            .frame(width: model.dashboardWidth)
                            .opacity(model.clipboardMode ? 0 : 1)
                            .allowsHitTesting(!model.clipboardMode)
                            .animation(model.clipboardMode ? easeOutAnim(0.1) : dashContentIn, value: model.clipboardMode)
                            .transition(.asymmetric(
                                insertion: .opacity.animation(dashContentIn),
                                removal: .opacity.animation(easeOutAnim(0.1))))
                    }
                }
                .frame(width: model.activeDashboardWidth,
                       height: model.clipboardMode ? model.activeClipboardPanelHeight : nil,
                       alignment: .top)
                .overlay(alignment: .top) {
                    if model.clipboardMode {
                        ClipboardPanelView(model: model, onAction: { send(.clipboard($0)) })
                            .frame(width: model.activeDashboardWidth, height: model.activeClipboardPanelHeight, alignment: .top)
                            .transition(.asymmetric(
                                insertion: .opacity.animation(dashContentIn),
                                removal: .opacity.animation(easeOutAnim(0.1))))
                    }
                }
                .clipped()
            }
        }
        .foregroundStyle(Color.white)
        .frame(width: w, alignment: .top)
        // 앨범 커버는 인라인과 플레이어가 함께 쓰는 하나의 뷰다. 상태가 바뀌면 위치·크기·모서리가 같이 움직여
        // 작은 커버가 큰 커버로 자연스럽게 이어진다.
        .overlay(alignment: .topLeading) {
            // 겹친 층마다 폭을 모양 폭(w)으로 묶는다. 한 층이라도 w보다 넓으면 ZStack 전체가 넓어져, 오른쪽 끝에 맞춘
            // 층(한/A, 마이크·헤드셋, 파형 등)이 그만큼 오른쪽으로 밀려 알약 밖으로 잘렸다(2026-12-08: 어떤 층이 넓어지는지는
            // 음악 제목 등 상태에 따라 달라 "가끔 깨진다"로 보였다).
            ZStack(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    sharedArtwork(w: w).frame(width: w, alignment: .topLeading)
                    inlineWaveform(w: w).frame(width: w, alignment: .topLeading)
                    inlineNotiIcon(w: w).frame(width: w, alignment: .topLeading)
                    inlineFocusHUD(w: w).frame(width: w, alignment: .topLeading)
                    inlineVoice(w: w).frame(width: w, alignment: .topLeading)
                    inlineTimer(w: w).frame(width: w, alignment: .topLeading)
                    inlineCenterInfo().frame(width: w, alignment: .topLeading)
                    inlineLevelHUD(.volume, w: w).frame(width: w, alignment: .topLeading)
                    inlineLevelHUD(.brightness, w: w).frame(width: w, alignment: .topLeading)
                    trackInfoTexts(w: w).frame(width: w, alignment: .topLeading)
                    islandTitle(w: w).frame(width: w, alignment: .topLeading)
                    islandIdleInfo().frame(width: w, alignment: .topLeading)
                    islandDate(w: w).frame(width: w, alignment: .topLeading)
                    dashboardDate(w: w).frame(width: w, alignment: .topLeading)
                    dashboardControlCenter(w: w).frame(width: w, alignment: .topLeading)
                    emojiTitle(w: w).frame(width: w, alignment: .topLeading)
                    clipboardHeader(w: w).frame(width: w, alignment: .topLeading)
                }
                .hiddenAtOnce(inputOnly)
                inlineInputHUD(w: w).frame(width: w, alignment: .topLeading)
            }
            .padding(.top, model.inlineTop)   // 노치가 없는 화면에서는 인라인 내용을 위아래 가운데로
        }
        // 검은 모양의 크기를 컨트롤러에 알려, 마우스가 그 안에 있는지 판정하게 한다.
        .background(GeometryReader { g in Color.clear.preference(key: ShapeSizeKey.self, value: g.size) })
        .clipShape(NotchShape(top: 0, bottom: radius, pinchY: pinchY, pinchDepth: pinchDepth, pinchY2: pinchY2, island: island))   // 배경과 같은 부드러운 모서리로 자른다
        .background(alignment: .top) {
            let shape = NotchShape(top: topRadius, bottom: radius, pinchY: pinchY, pinchDepth: pinchDepth, pinchY2: pinchY2, island: island)
            ZStack {
                shape.fill(Color.black.opacity(model.shapeFillOpacity))   // 아일랜드 알약은 70%, 펼치면 불투명
                    // 아일랜드 대시보드는 떠 있는 판이라 옅은 그림자를 둔다
                    .shadow(color: Color.black.opacity(style.dashboardShadow && model.dashboard ? 0.35 : 0), radius: 14, y: 5)
                // 대시보드가 열리면 겉에 옅은 테두리(안쪽 1pt). 노치는 화면 맨 윗줄을 따라가는 윗변을 가리고,
                // 아일랜드는 떠 있으므로 위쪽까지 두른다. 접힌 모양과 인라인은 테두리 없이 둔다.
                shape.stroke(Color.white.opacity(0.14), lineWidth: 2)
                    .clipShape(shape)
                    .mask(VStack(spacing: 0) { Color.clear.frame(height: style.borderTop ? 0 : 1.5); Color.black })
                    .opacity(model.dashboard ? 1 : 0)
            }
            .padding(.horizontal, -NotchShape.earWidth(topRadius))   // 위쪽 곡선은 몸통 바깥으로 튀어나온다
            .opacity(model.shapeVisible ? 1 : 0)
        }
        // 타이머 알약과 아일랜드 사이드 캡슐(음악과 통화가 함께일 때 마이크·헤드셋). 가운데 캡슐 뒤에 두어, 나타날 때는
        // 가운데 캡슐 오른쪽 끝 뒤에서 오른쪽으로 빠져나오고, 사라질 때는 그 뒤로 들어간다.
        .background(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                timerCapsule(mainWidth: w)
                if island { sideCapsule(mainWidth: w) }
            }
        }
        // 마우스를 올리면 움찔하며 조금 커진다. 노치는 화면 윗변에 붙어 있어 위를 기준으로, 아일랜드는 가운데를 기준으로 키운다.
        // 펼친 알림 센터는 커지지 않는다(열리는 애니메이션 안에서 1로 돌아온다).
        .scaleEffect(model.dashboard ? 1 : model.hoverScale, anchor: island ? .center : .top)
        // 메뉴 막대가 비활성인 화면에서는 시스템 알약처럼 알약 전체를 흐리게(2026-12-17)
        .opacity(model.shapeGroupOpacity)
        .onPreferenceChange(ShapeSizeKey.self) { send(.shapeSize($0)) }
        // 아일랜드는 메뉴 막대 안에서 위쪽을 조금 띄운다(살짝 펼친 알림은 조금 더 내려온다)
        .padding(.top, model.shapeTopGap)
        .offset(x: model.shapeShift)   // 메뉴 막대 아이콘을 피해 왼쪽으로(폭과 같은 애니메이션이라 오른쪽 끝은 제자리)
        .environment(\.cardRadius, style.cardRadius)
        .environment(\.colorScheme, .dark)
        // 애니메이션은 NotchController가 상태를 바꿀 때 withAnimation으로 건다(여기서 또 걸면 이중으로 걸린다).
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

extension View {
    /// 숨길 때는 애니메이션 없이 바로, 다시 보일 때는 그때의 애니메이션으로 밝아진다(자리와 크기의 움직임은 건드리지 않는다)
    func hiddenAtOnce(_ hidden: Bool) -> some View {
        transaction { if hidden { $0.animation = nil } } body: { $0.opacity(hidden ? 0 : 1) }
    }
}
