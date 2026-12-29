// NotchView.swift: 노치 화면(NotchView): 인라인 표시(알림, 음악, 볼륨/밝기/입력 HUD, 디스코드 보이스)와 대시보드 틀.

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

    var body: some View {
        let showingInline = model.inline != .none
        let expanded = showingInline || model.dashboard
        let inlineW = model.inlineWidth
        // 대시보드가 열려 있으면 폭은 늘 대시보드 폭이다. 그동안 인라인 줄은 숨기므로(hideInline, HUD는 대시보드 폭 기준),
        // 넓은 알림 인라인이 와도 대시보드가 따라 넓어지지 않게 한다(2026-12-07: 예전엔 max(대시보드, 인라인)이라 늘어났다).
        let w = model.shapeWidth
        let h = model.notch.height
        // 모서리와 위쪽 오목 곡선(귀)의 반지름은 디자인 체계(노치, 아일랜드)에 따른다
        let style = model.style
        let island = model.form == .island
        let radius: CGFloat = model.dashboard ? style.dashboardRadius : (expanded ? model.inlineRadius : style.idleRadius)
        let topRadius: CGFloat = model.dashboard ? style.dashboardEar : (expanded ? style.inlineEar : style.idleEar)
        // 대시보드에 음악 플레이어가 있으면 플레이어와 알림 목록 사이(두 영역 사이 24pt 간격의 가운데) 양옆을 살짝 파낸다
        // 대시보드 묶음(음악 플레이어, 디스코드 통화 카드) 아래, 알림 목록과의 사이마다 홈을 판다(묶음 사이 간격의 가운데)
        let pinches: [CGFloat] = {
            guard style.pinches, model.dashboard, !model.emojiMode else { return [] }
            var out: [CGFloat] = []
            // 아일랜드는 위쪽 줄이 더 높고(dashHeaderExtra) 플레이어가 카드로 감싸여(musicCardInset) 그만큼 더한다(노치는 0)
            var y = model.notch.height + model.dashHeaderExtra + model.dashPadTop
            if model.music.hasTrack {
                y += model.cardArtSize + model.musicCardInset * 2
                out.append(y + model.dashSectionGap / 2); y += model.dashSectionGap
            }
            if model.voice.connected { y += model.voiceCardHeight; out.append(y + model.dashSectionGap / 2) }
            return out
        }()
        let pinchDepth: CGFloat = pinches.isEmpty ? 0 : 5
        let pinchY = pinches.first ?? model.notch.height + model.dashPadTop + model.cardArtSize + model.dashSectionGap / 2
        let pinchY2 = pinches.count > 1 ? pinches[1] : 0

        // 대시보드가 열리면 노치 줄의 음악·알림은 숨긴다(아래 플레이어와 알림 목록에 같은 내용이 있다).
        // 볼륨·밝기 HUD는 키를 누른 순간의 반응이라 그대로 둔다.
        let hideInline = model.dashboard && model.inline != .hud

        VStack(spacing: 0) {
            ZStack {
                if !hideInline {
                    inlineRow
                        .id(model.seq)
                        .transition(Self.swap)
                }
            }
            .frame(width: w, height: h)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture { send(.tapInline) }

            if model.dashboard && model.dashHeaderExtra > 0 {
                // 아일랜드: 위쪽 줄(날짜, OSD)을 더 높여 큰 모서리에 걸리지 않게 한다
                Color.clear.frame(height: model.dashHeaderExtra)
            }
            if model.dashboard {
                // 내용은 항상 최종 폭으로 그려 두고(늘어나는 동안 다시 배치되지 않게), 아래 clipShape로
                // 늘어나는 노치 모양만큼만 드러낸다. 모양이 조금 커진 뒤에 서서히 나타난다.
                // fn 키로 연 이모지 패널은 같은 모양을 쓰고 내용만 이모지 모음으로 바꾼다.
                if model.emojiMode {
                    EmojiPickerView(model: model, onPick: { send(.emoji($0)) })
                        .frame(width: model.dashboardWidth)
                        .transition(.asymmetric(
                            insertion: .opacity.animation(dashContentIn),
                            removal: .opacity.animation(easeOutAnim(0.1))))
                } else {
                    DashboardView(model: model, send: send)
                        .frame(width: model.dashboardWidth)
                        .transition(.asymmetric(
                            insertion: .opacity.animation(dashContentIn),
                            removal: .opacity.animation(easeOutAnim(0.1))))
                }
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
                sharedArtwork(w: w, inlineW: inlineW).frame(width: w, alignment: .topLeading)
                inlineWaveform(w: w, inlineW: inlineW).frame(width: w, alignment: .topLeading)
                inlineNotiIcon(w: w, inlineW: inlineW).frame(width: w, alignment: .topLeading)
                inlineInputHUD(w: w, inlineW: inlineW).frame(width: w, alignment: .topLeading)
                inlineFocusHUD(w: w, inlineW: inlineW).frame(width: w, alignment: .topLeading)
                inlineVoice(w: w, inlineW: inlineW).frame(width: w, alignment: .topLeading)
                inlineCenterInfo().frame(width: w, alignment: .topLeading)
                inlineLevelHUD(.volume, w: w, inlineW: inlineW).frame(width: w, alignment: .topLeading)
                inlineLevelHUD(.brightness, w: w, inlineW: inlineW).frame(width: w, alignment: .topLeading)
                trackInfoTexts(w: w, inlineW: inlineW).frame(width: w, alignment: .topLeading)
                islandTitle(w: w, inlineW: inlineW).frame(width: w, alignment: .topLeading)
                islandIdleInfo().frame(width: w, alignment: .topLeading)
                islandDate(w: w).frame(width: w, alignment: .topLeading)
                dashboardDate(w: w).frame(width: w, alignment: .topLeading)
                dashboardOutputButton(w: w).frame(width: w, alignment: .topLeading)
                emojiTitle(w: w).frame(width: w, alignment: .topLeading)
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
        // 아일랜드 사이드 캡슐(음악과 통화가 함께일 때 마이크·헤드셋). 가운데 캡슐 뒤에 두어, 나타날 때는
        // 가운데 캡슐 오른쪽 끝 뒤에서 오른쪽으로 빠져나오고, 사라질 때는 그 뒤로 들어간다.
        .background(alignment: .topLeading) {
            if island { sideCapsule(mainWidth: w) }
        }
        // 마우스를 올리면 움찔하며 조금 커진다. 노치는 화면 윗변에 붙어 있어 위를 기준으로, 아일랜드는 가운데를 기준으로 키운다.
        // 펼친 알림 센터는 커지지 않는다(열리는 애니메이션 안에서 1로 돌아온다).
        .scaleEffect(model.dashboard ? 1 : model.hoverScale, anchor: island ? .center : .top)
        // 메뉴 막대가 비활성인 화면에서는 시스템 알약처럼 알약 전체를 흐리게(2026-12-17)
        .opacity(model.shapeGroupOpacity)
        .onPreferenceChange(ShapeSizeKey.self) { send(.shapeSize($0)) }
        // 아일랜드는 메뉴 막대 안에서 위쪽을 조금 띄운다
        .padding(.top, style.topGap)
        .offset(x: model.shapeShift)   // 메뉴 막대 아이콘을 피해 왼쪽으로(폭과 같은 애니메이션이라 오른쪽 끝은 제자리)
        .environment(\.cardRadius, style.cardRadius)
        // 애니메이션은 NotchController가 상태를 바꿀 때 withAnimation으로 건다(여기서 또 걸면 이중으로 걸린다).
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: 아일랜드 사이드 캡슐

    @ViewBuilder
    private func sideCapsule(mainWidth w: CGFloat) -> some View {
        let shown = model.sideCapsuleShown
        let h = model.notch.height
        let sw = model.sideCapsuleWidth
        let v = model.voice
        let symbol = Island.symbolSize(height: h)
        HStack(spacing: Island.iconGap) {
            VoiceIcon(symbol: v.muted ? "mic.slash.fill" : "mic.fill", off: v.muted, slash: false, size: symbol)
                .frame(width: model.islandIcon, height: model.islandIcon)
            VoiceIcon(symbol: "headphones", off: v.deafened, slash: v.deafened, size: symbol)
                .frame(width: model.islandIcon, height: model.islandIcon)
        }
        .foregroundStyle(Color.white)
        .frame(width: sw, height: h)
        .background(NotchShape(top: 0, bottom: h / 2, island: true).fill(Color.black.opacity(Island.fillOpacity)))
        // 숨었을 때는 가운데 캡슐 오른쪽 끝 안쪽(가려지는 자리)에 둔다
        .offset(x: shown ? w + Island.splitGap : max(0, w - sw))
        .opacity(shown ? 1 : 0)
        .allowsHitTesting(false)
    }

    // MARK: 공유 앨범 커버

    /// 인라인: 위쪽은 0(베젤에 가려짐), 노치 왼쪽 가장자리와 아래쪽에서 같은 여백(inlineArtMargin).
    ///         모서리는 노치 아래 모서리와 동심원이 되게 (노치 반지름 − 여백).
    /// 대시보드: 플레이어 카드의 커버 자리(cardArtSize).
    @ViewBuilder
    private func sharedArtwork(w: CGFloat, inlineW: CGFloat) -> some View {
        let inCard = model.dashboard && !model.emojiMode && model.music.hasTrack
        let inInline = !model.dashboard && (model.inline == .music || model.inline == .trackInfo || model.inline == .musicVoice)
        if inCard || inInline {
            let size = inCard ? model.cardArtSize : model.inlineSlotSize
            // 인라인 모서리는 노치 아래 모서리와 동심원: (노치 반지름 − 여백)
            let corner = inCard ? model.cardArtCorner : model.inlineArtCorner
            let inset = model.musicCardInset   // 아일랜드는 플레이어를 카드로 감싸 그 안쪽 여백만큼 들어간다
            let x = inCard ? (w - model.dashboardWidth) / 2 + model.dashPadH + inset : (w - inlineW) / 2 + model.inlineSlotInset
            // 오버레이 전체에 inlineTop만큼 위 여백이 있으므로 카드 자리에서는 그만큼 뺀다
            // (아일랜드 인라인은 커버가 작아 위아래 가운데로 내린다)
            let y = inCard ? model.notch.height + model.dashHeaderExtra + model.dashPadTop + inset - model.inlineTop
                           : model.inlineSlotTop
            // 위치 이동(offset) 대신 노치 모양 가장자리에서의 여백(padding)으로 놓는다. 그래야 노치가 넓어지거나
            // 좁아지는 동안 가장자리에 붙어서 정확히 같이 움직인다(offset은 크기 변화와 따로 움직여 어긋났다).
            // 웹 재생의 커버를 미리보기에서 가리면 커버 대신 브라우저 아이콘(대시보드 카드는 커버 그대로)
            Artwork(music: !inCard && model.inlineArtHidden ? model.music.withoutArtwork : model.music, size: size, corner: corner,
                    animatesChange: inCard, direction: model.coverDirection)
                // 음악 카드에서 일시정지하면 커버가 조금 작아지고 흐려진다(2026-12-22 상우님 요청)
                .scaleEffect(inCard && model.coverPaused ? 0.9 : 1)
                .opacity(inCard && model.cardLeaving ? 0 : (inCard && model.coverPaused ? 0.6 : 1))
                .padding(.leading, x)
                .padding(.top, y)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .transition(.opacity)
        }
    }

    /// 인라인 파형: 앨범 커버와 좌우 대칭. 커버와 같은 크기의 정사각 영역을 노치 오른쪽 가장자리와 아래쪽에서
    /// inlineArtMargin만큼, 위쪽은 0으로 두고, 막대가 그 영역을 왼쪽 끝부터 오른쪽 끝까지 채우고 영역의 세로 가운데를 기준으로 위아래로 자란다.
    @ViewBuilder
    private func inlineWaveform(w: CGFloat, inlineW: CGFloat) -> some View {
        if !model.dashboard && (model.inline == .music || model.inline == .trackInfo || model.inline == .musicVoice) {
            // 아일랜드는 커버와 같은 크기(앱 아이콘 크기)로 알약 오른쪽 끝 곡선의 중심에 둔다(커버와 좌우 대칭)
            let m = model.inlineSlotInset
            let size = model.inlineSlotSize
            // 평소에는 노치 오른쪽 끝(커버와 대칭), 디스코드와 함께면 왼쪽 커버 바로 옆.
            // 둘 다 왼쪽 가장자리에서의 여백으로 놓아, 자리를 옮길 때 미끄러지듯 움직이고 넓어지는 가장자리도 따라간다.
            let x = model.voiceLayout
                ? (w - inlineW) / 2 + m + size + model.coverWaveGap
                : (w + inlineW) / 2 - m - size
            // 웹 재생의 커버를 미리보기에서 가리면 파형도 커버 색 대신 기본색(흰색, 커버가 없을 때와 같은 색)으로(2026-12-10)
            let tint = model.inlineArtHidden ? Color.white : model.musicTint
            Group {
                if waveStyle == "bars" {
                    MusicBars(playing: model.music.playing, levels: model.audioLevels, onScreen: model.panelOnScreen, tint: tint, box: size)
                } else {
                    SiriWave(playing: model.music.playing, levels: model.audioLevels, onScreen: model.panelOnScreen, tint: tint, box: size)
                }
            }
            .padding(.leading, x)
            .padding(.top, model.inlineSlotTop)   // 아일랜드: 작아진 만큼 위아래 가운데로(노치는 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // 통화 중에 곡 정보를 보이는 동안은 파형을 제자리에서 숨겨 제목 자리를 내준다(반대편으로 건너가지 않게)
            .opacity(model.inline == .trackInfo && model.voiceLayout ? 0 : 1)
            .transition(.opacity)
        }
    }

    /// 곡이 바뀐 직후의 제목(왼쪽)·가수(오른쪽). 글자 영역은 노치 가장자리에서 잘라 두고, 글자만 넣고 빼서
    /// 제목은 노치 왼쪽 가장자리에서 왼쪽으로, 가수는 노치 오른쪽 가장자리에서 오른쪽으로 밀려 나오고 들어가게 한다.
    /// 제목은 커버 오른쪽 8pt부터 왼쪽 정렬, 가수는 파형 왼쪽 8pt까지 오른쪽 정렬. 곡 정보 폭에 안 들어가면 끝을 "…"로 줄인다.
    @ViewBuilder
    private func trackInfoTexts(w: CGFloat, inlineW: CGFloat) -> some View {
        let show = !model.dashboard && model.inline == .trackInfo
        let art = model.inlineArtSize
        // 각 글자 영역: 바깥쪽은 노치 가장자리에서 (여백 + 커버/파형 + 8), 안쪽은 노치 자리까지.
        // 위치는 노치 가장자리에서의 여백(padding)으로 잡아 넓어지는 가장자리에 붙어 움직인다.
        // 통화 중이면 왼쪽은 커버와 파형, 오른쪽은 마이크와 헤드셋 두 칸 다음부터 글자를 둔다
        let (leftUsed, rightUsed, roomL, roomR) = trackRooms(inlineW: inlineW)
        ZStack(alignment: .leading) {
            // 아일랜드의 제목은 islandTitle이 음악 캡슐 가운데 제목과 하나로 이어서 그린다
            if show && model.form == .notch {
                Text(model.music.title)
                    .font(.system(size: model.inlineTextSize, weight: model.metrics.textWeight))
                    .foregroundStyle(Color.white)   // 노치 화면의 흰색 글자 설정 바깥이라 직접 지정
                    .lineLimit(1)
                    .truncationMode(.tail)
                    // 처음부터 최종 폭으로 잘라 두어, 넓어지는 동안 "…" 위치가 바뀌며 출렁이지 않게 한다
                    .frame(width: roomL, alignment: .leading)
                    // 빠질 때는 흐려지기도 해서, 좁아지는 영역 끝에 글자 조각이 남아 보이지 않게 한다
                    .transition(.asymmetric(insertion: .move(edge: .trailing),
                                            removal: .move(edge: .trailing).combined(with: .opacity)))
            }
        }
        .frame(width: roomL, height: art, alignment: .leading)
        .clipped()
        .padding(.leading, (w - inlineW) / 2 + leftUsed)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

        ZStack(alignment: .trailing) {
            if show {
                Text(model.music.artist)
                    .font(.system(size: model.inlineTextSize))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: roomR, alignment: .trailing)
                    // 노치: 노치 가장자리에서 밀려 나오고 들어간다. 아일랜드: 제목이 가운데와 왼쪽 사이를 오가므로
                    // 가수가 가운데 쪽으로 미끄러지면 제목과 겹쳐 보여, 제자리에서 흐려지며 나타나고(제목이 비킨 뒤) 사라진다.
                    .transition(model.form == .island
                        ? .asymmetric(insertion: .opacity.animation(easeOutAnim(0.2).delay(0.14 * animScale)),
                                      removal: .opacity.animation(easeOutAnim(0.08)))
                        : .asymmetric(insertion: .move(edge: .leading),
                                      removal: .move(edge: .leading).combined(with: .opacity)))
            }
        }
        .frame(width: roomR, height: art, alignment: .trailing)
        .clipped()
        .padding(.trailing, (w - inlineW) / 2 + rightUsed)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }

    /// 곡 정보 글자 자리: 왼쪽(커버 다음)과 오른쪽(파형 앞)에서 쓰는 폭, 제목 폭, 가수 폭
    private func trackRooms(inlineW: CGFloat) -> (leftUsed: CGFloat, rightUsed: CGFloat, roomL: CGFloat, roomR: CGFloat) {
        // 통화 중이면 왼쪽은 커버 다음(파형은 숨기고 그 자리를 제목이 쓴다), 오른쪽은 마이크와 헤드셋 다음부터 글자를 둔다
        let leftUsed = model.trackTextLeading, rightUsed = model.trackTextTrailing
        if model.form == .notch {
            // 노치: 가운데 노치(카메라) 자리를 피해 제목은 왼쪽 칸, 가수는 오른쪽 칸에만 둔다
            let half = (inlineW - model.notch.width) / 2
            return (leftUsed, rightUsed, max(0, half - leftUsed), max(0, half - rightUsed))
        }
        // 아일랜드: 가운데에 피할 자리가 없어 제목과 가수가 한 줄을 나눠 쓴다(제목 먼저, 가수는 남는 폭)
        let avail = max(0, inlineW - leftUsed - rightUsed - Island.trackGap)
        let tw = textWidth(model.music.title, .systemFont(ofSize: model.inlineTextSize, weight: model.metrics.textNSWeight))
        let aw = textWidth(model.music.artist, .systemFont(ofSize: model.inlineTextSize))
        let l = min(tw, max(avail - aw, avail * 0.6))
        // 메뉴 막대에 자리가 모자라 가수가 "…"만 남으면 가수를 빼고 제목에 다 준다
        if avail - l < min(aw, 28) { return (leftUsed, rightUsed, min(tw, avail + Island.trackGap), 0) }
        return (leftUsed, rightUsed, l, max(0, avail - l))
    }

    /// 아일랜드의 음악 제목 하나. 음악 캡슐에서는 가운데, 곡이 바뀐 직후(곡 정보)에는 커버 바로 오른쪽에 둔다.
    /// 예전에는 곡 정보 제목과 가운데 제목이 다른 글자여서 하나가 빠지고 다른 하나가 나타나 끊겨 보였다(2026-12-07).
    /// 이제 같은 글자가 두 자리 사이를 캡슐이 줄고 느는 움직임과 함께 미끄러져 오간다.
    /// 넘치는 제목은 "…" 대신 오른쪽 끝을 흐리게 잘라, 자리를 옮기는 동안 잘리는 폭이 함께 부드럽게 바뀌게 한다.
    @ViewBuilder
    private func islandTitle(w: CGFloat, inlineW: CGFloat) -> some View {
        let k = model.inline
        let track = k == .trackInfo
        let active = model.form == .island && !model.dashboard && !model.music.title.isEmpty && !model.inlineTitleHidden
            && (k == .music || k == .musicVoice || track)
        let tw = textWidth(model.music.title, .systemFont(ofSize: model.inlineTextSize, weight: model.metrics.textNSWeight))
        let rooms = trackRooms(inlineW: inlineW)
        // 메뉴 막대에 자리가 모자라 캡슐이 좁아지면 제목도 그만큼 줄고, 한 글자도 안 들어가면 뺀다
        let room = min(model.centerTitleLimit, inlineW - (model.inlineSlotInset + model.inlineSlotSize + model.musicInnerGap) * 2 - 4)
        let width = max(0, track ? rooms.roomL : (room < 16 ? 0 : min(tw, room)))
        let x = track ? (w - inlineW) / 2 + rooms.leftUsed : (w - width) / 2
        let fade: CGFloat = tw > width + 0.5 ? 16 : 0
        Text(model.music.title)
            .font(.system(size: model.inlineTextSize, weight: model.metrics.textWeight))
            .foregroundStyle(Color.white)
            .lineLimit(1)
            .fixedSize()
            .contentTransition(.identity)   // 곡이 바뀌어 제목이 바뀔 때 두 제목을 겹쳐 흐리지 않는다
            .frame(width: width, height: model.inlineArtSize, alignment: .leading)
            .mask(HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: fade)
            })
            .clipped()
            .padding(.leading, x)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .opacity(active ? 1 : 0)
            .allowsHitTesting(false)
    }

    /// 아일랜드가 비어 있을 때 가운데 날짜나 시간(설정). 시간은 매분 바뀐다.
    @ViewBuilder
    private func islandIdleInfo() -> some View {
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
    private func islandDate(w: CGFloat) -> some View {
        let on = model.form == .island && model.islandIdle == .date
        let idle = model.idleTextShown
        let inDash = model.dashboard && !model.emojiMode && model.inline != .hud && model.dashFromIdle && model.showsDashDate
        let base: CGFloat = 13
        let scale = model.dashboard ? 1 : model.inlineTextSize / base
        let ink = Island.ink(Self.dateFormatter.string(from: model.idleNow), .monospacedDigitSystemFont(ofSize: base, weight: model.metrics.textNSWeight))
        // 대시보드: 아래 카드와 같은 왼쪽 선. 그 밖: 글자 모양(줄인 크기)이 알약 가운데 오게(좌우 여백이 같게)
        let x = model.dashboard ? (w - model.dashboardWidth) / 2 + model.dashHeaderInset : (w - ink.width * scale) / 2 - ink.minX * scale
        Text(Self.dateFormatter.string(from: model.idleNow))   // 알약 폭과 같은 시각(model.idleNow)
            .font(.system(size: base, weight: model.metrics.textWeight).monospacedDigit())
            .foregroundStyle(Color.white)   // 시스템 알약처럼 흰색 100%(2026-12-17)
            .lineLimit(1)
            .fixedSize()
            .contentTransition(.identity)
        .scaleEffect(scale, anchor: .leading)
        .frame(height: model.inlineArtSize)
        .padding(.leading, x)
        .padding(.top, headerShift)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(on && (idle || inDash) ? 1 : 0)
        .allowsHitTesting(false)
    }

    /// 빈 알약 시계 글자: 설정한 표기(24시간 "22:10", 12시간 "오후 10:10")로
    static func timeString(_ d: Date, _ format: Island.ClockFormat = Island.clock) -> String {
        (format == .h24 ? time24 : time12).string(from: d)
    }
    private static let time24 = AppLanguage.formatter(template: Island.ClockFormat.h24.template)
    private static let time12 = AppLanguage.formatter(template: Island.ClockFormat.h12.template)

    /// 대시보드 맨 위 줄에서 아일랜드가 위쪽 줄을 높인 만큼 내용을 내리는 양(가운데로)
    private var headerShift: CGFloat { model.dashboard ? model.dashHeaderExtra / 2 : 0 }
    /// 대시보드 위쪽 줄 OSD의 좌우 여백: 노치는 인라인과 같은 여백, 아일랜드는 큰 모서리를 피해 대시보드 안쪽 여백
    private var headerEdge: CGFloat { model.dashboard && model.form == .island ? model.dashHeaderInset : model.inlineArtMargin }

    /// 대시보드 맨 위 노치 줄 왼쪽의 오늘 날짜("12월 6일 (일)"). 아래 커버·알림 목록과 같은 왼쪽 선(dashPadH)에 맞추고,
    /// 높이는 다른 인라인 글자와 같이 위에서 14pt. 1분마다 다시 그려 자정이 지나면 날짜가 바뀐다.
    @ViewBuilder
    private func dashboardDate(w: CGFloat) -> some View {
        // 대시보드에서 볼륨·밝기·한/A 표시가 노치 줄에 뜨면 날짜와 겹치므로, 그동안은 날짜를 숨겼다가 끝나면 다시 보인다.
        // 숨김은 빼고 넣기가 아니라 투명도로 해서, HUD가 나타나는 것과 같은 애니메이션 안에서 교차해 바뀌게 한다.
        // 아일랜드에서 빈 알약 날짜를 이어 쓰는 중이면 그 날짜(islandDate)가 이 자리로 온다
        if model.dashboard && !model.emojiMode && !model.islandDateLinked && model.showsDashDate {
            TimelineView(.everyMinute) { ctx in
                Text(Self.dateFormatter.string(from: ctx.date))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .lineLimit(1)
            }
            .frame(height: model.inlineArtSize)
            .opacity(model.inline == .hud ? 0 : 1)
            .padding(.leading, (w - model.dashboardWidth) / 2 + model.dashHeaderInset)
            .padding(.top, headerShift)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .transition(.asymmetric(
                insertion: .opacity.animation(dashContentIn),
                removal: .opacity.animation(easeOutAnim(0.1))))
        }
    }

    /// 대시보드 날짜 줄 오른쪽 끝: 지금 소리 출력 기기 기호. 누르면 기기 목록(메뉴)이 뜬다.
    /// 날짜처럼 볼륨, 밝기, 한/A 표시가 위쪽 줄에 뜨는 동안은 숨긴다.
    @ViewBuilder
    private func dashboardOutputButton(w: CGFloat) -> some View {
        if model.dashboard && !model.emojiMode && model.showsDashOutput {
            OutputButton(symbol: model.currentOutput?.symbol ?? "speaker.wave.2", name: model.currentOutput?.name ?? String(localized: "알 수 없음"),
                         size: model.inlineArtSize, action: { send(.outputMenu) })
                .opacity(model.inline == .hud ? 0 : 1)
                .allowsHitTesting(model.inline != .hud)
                .padding(.trailing, (w - model.dashboardWidth) / 2 + model.dashHeaderInset - 6)   // 기호 오른쪽 끝을 카드 선에
                .padding(.top, headerShift)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .transition(.asymmetric(insertion: .opacity.animation(dashContentIn), removal: .opacity.animation(easeOutAnim(0.1))))
        }
    }

    /// 이모지 패널의 위쪽 줄(날짜 자리): 마우스를 올린 이모지의 이름, 없으면 "이모지"
    @ViewBuilder
    private func emojiTitle(w: CGFloat) -> some View {
        if model.dashboard && model.emojiMode {
            Text(model.emojiHover.isEmpty ? String(localized: "이모지") : model.emojiHover)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(model.emojiHover.isEmpty ? 0.6 : 0.9))
                .lineLimit(1)
                .frame(height: model.inlineArtSize)
                .opacity(model.inline == .hud ? 0 : 1)
                .padding(.leading, (w - model.dashboardWidth) / 2 + model.dashHeaderInset)
                .padding(.top, headerShift)
                // 이름이 길어도 실제 노치(카메라) 자리에 걸리지 않게. 아일랜드는 피할 자리가 없어 대시보드 안쪽 폭까지 쓴다.
                .frame(maxWidth: model.form == .notch ? (w - model.notch.width) / 2 - 8 : w - (w - model.dashboardWidth) / 2 - model.dashPadH,
                       maxHeight: .infinity, alignment: .topLeading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .transition(.asymmetric(
                    insertion: .opacity.animation(dashContentIn),
                    removal: .opacity.animation(easeOutAnim(0.1))))
        }
    }

    /// 날짜 줄(대시보드, 빈 알약): 월, 일, 요일을 앱 언어 형식으로("12월 30일 (월)", "Mon, Dec 30")
    static let dateFormatter = AppLanguage.formatter(template: "MMMdE")

    /// 인라인 알림 아이콘: 음악 커버와 같은 자리·크기(위 0, 왼쪽·아래 inlineArtMargin, inlineArtSize).
    /// 이어서 오는 알림은 인라인 줄과 같은 위아래 교체 전환을 쓴다.
    @ViewBuilder
    private func inlineNotiIcon(w: CGFloat, inlineW: CGFloat) -> some View {
        if !model.dashboard && model.inline == .notification, let item = model.item {
            // 음악 커버와 같은 칸. 아일랜드는 알약 끝 반원과 동심원인 작은 원형 아이콘(반원의 중심에 둔다)
            SenderIcon(item: NotiPrivacy.apply(item, inline: true), size: model.inlineSlotSize, fillAppIcon: true,
                       circle: model.form == .island)
                .padding(.leading, (w - inlineW) / 2 + model.inlineSlotInset)
                .padding(.top, model.inlineSlotTop)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .id(model.seq)
                .transition(Self.swap)
        }
    }

    /// 입력 소스(한/A) 표시: 지구본은 노치 왼쪽 가장자리, 한/A 탭은 오른쪽 가장자리에서 inlineArtMargin만큼 띄운다.
    /// 뜰 때마다 새로 끼워 넣으면 새 뷰는 처음부터 최종 자리에 놓여(노치가 넓어지는 동안 가장자리를 따라가지 않고
    /// 가려진 채 드러나고), 위아래 이동 전환 중에는 글자와 원이 어긋나 보였다. 그래서 늘 그려 두고 투명도만 바꾼다.
    /// 그러면 노치 폭이 바뀔 때 가장자리에 붙어 함께 움직인다.
    @ViewBuilder
    private func inlineInputHUD(w: CGFloat, inlineW: CGFloat) -> some View {
        let active = model.inline == .hud && model.hud.kind == .input
        // 대시보드가 열려 있으면 대시보드 폭 양 끝에 둔다(지구본은 왼쪽 끝, 한/A는 오른쪽 끝)
        let span = model.dashboard ? model.dashboardWidth : inlineW
        let edge = (w - span) / 2 + headerEdge
        ZStack {
            Image(systemName: "globe")
                .font(.system(size: model.inlineIconSize, weight: .semibold))
                .frame(width: model.inlineArtSize, height: model.inlineArtSize)
                .padding(.leading, edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            InputSegments(selected: model.inputGlyph, options: model.inputOptions, name: model.inputName,
                          segment: model.inputSegment, height: model.inlineArtSize)
                .padding(.trailing, edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .foregroundStyle(Color.white)
        .padding(.top, headerShift)
        .opacity(active ? 1 : 0)
        .allowsHitTesting(false)
    }

    /// 집중 모드(방해금지) 표시: 왼쪽은 그 모드의 아이콘(방해금지는 달), 오른쪽은 "켬"/"끔".
    /// 켜지면 아이콘이 집중 모드 색(인디고)으로, 꺼지면 흐린 흰색으로 바뀐다. 한/A 표시처럼 늘 그려 두고 투명도만 바꾼다.
    /// 대시보드가 열려 있으면 대시보드 폭 양 끝에 둔다.
    @ViewBuilder
    private func inlineFocusHUD(w: CGFloat, inlineW: CGFloat) -> some View {
        let active = model.inline == .hud && model.hud.kind == .focus
        let st = model.focusHUD
        let span = model.dashboard ? model.dashboardWidth : inlineW
        let edge = (w - span) / 2 + headerEdge
        let indigo = Color(red: 0.369, green: 0.361, blue: 0.902)   // systemIndigo 어두운 모드 #5E5CE6
        ZStack {
            Image(systemName: st.symbol.isEmpty ? "moon.fill" : st.symbol)
                .font(.system(size: model.inlineIconSize, weight: .semibold))
                .foregroundStyle(st.focusOn ? indigo : Color.white.opacity(0.45))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: model.inlineArtSize, height: model.inlineArtSize)
                .padding(.leading, edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Text(st.focusOn ? "켬" : "끔")
                .font(.system(size: model.inlineIconSize, weight: .semibold))
                .foregroundStyle(Color.white.opacity(st.focusOn ? 1 : 0.6))
                .contentTransition(.opacity)
                .frame(width: model.inlineArtSize, height: model.inlineArtSize)
                .padding(.trailing, edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .padding(.top, headerShift)
        .opacity(active ? 1 : 0)
        .allowsHitTesting(false)
    }

    /// 디스코드 보이스 표시: 왼쪽은 디스코드 아이콘, 오른쪽은 마이크와 헤드셋(음소거면 빨간색에 사선).
    /// 다른 인라인 표시처럼 늘 그려 두고 투명도만 바꿔, 노치가 펼쳐질 때 가장자리를 따라 움직이게 한다.
    @ViewBuilder
    private func inlineVoice(w: CGFloat, inlineW: CGFloat) -> some View {
        let active = !model.dashboard && (model.inline == .voice || model.voiceLayout)
        let island = model.form == .island
        // 아일랜드: 디스코드 아이콘과 마이크·헤드셋을 작은 원형 칸에 두고, 양 끝 칸을 알약 끝 반원의 중심에 둔다(동심원)
        let slot = model.inlineSlotSize
        let edge = (w - inlineW) / 2 + model.inlineSlotInset
        let down = model.inlineSlotTop
        let symbol = island ? Island.symbolSize(height: model.notch.height) : model.inlineIconSize
        let v = model.voice
        ZStack {
            // 음악과 함께일 때는 왼쪽에 커버와 파형이 있으므로 디스코드 아이콘은 숨긴다
            Image(nsImage: appIcon("com.hnc.Discord"))
                .resizable()
                .frame(width: SenderIcon.drawnSize(slot, fill: true, circle: island),
                       height: SenderIcon.drawnSize(slot, fill: true, circle: island))
                .frame(width: slot, height: slot)
                .clipShape(island ? AnyShape(SenderIcon.islandClip(slot)) : AnyShape(Rectangle()))   // 알약 끝과 같은 곡선
                .padding(.leading, edge)
                .padding(.top, down)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .opacity(model.inline == .voice ? 1 : 0)
            HStack(spacing: island ? Island.iconGap : 0) {
                VoiceIcon(symbol: v.muted ? "mic.slash.fill" : "mic.fill", off: v.muted, slash: false, size: symbol)
                    .frame(width: slot, height: slot)
                VoiceIcon(symbol: "headphones", off: v.deafened, slash: v.deafened, size: symbol)
                    .frame(width: slot, height: slot)
            }
            .padding(.trailing, edge)
            .padding(.top, down)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .opacity(active ? 1 : 0)
        .allowsHitTesting(false)
    }

    /// 노치가 없는 화면의 가운데 정보: 음악 제목. (디스코드 통화 누적 시간은 2026-12-08 상우님 요청으로 뺐다: 버그가 많았다)
    /// 인라인은 화면 가운데에 놓이므로 오버레이 전체 폭의 가운데에 둔다. 가운데 폭은 컨트롤러가 내용에 맞춰 넓혀 둔다.
    @ViewBuilder
    private func inlineCenterInfo() -> some View {
        let k = model.inline
        let active = !model.dashboard && model.showsCenterInfo && (k == .music || k == .voice || k == .musicVoice)
        // 아일랜드의 음악 제목은 islandTitle이 그린다(곡 정보 제목과 하나로 이어 움직이게)
        let showTitle = (k == .music || k == .musicVoice) && !model.music.title.isEmpty && model.form == .notch && !model.inlineTitleHidden
        HStack {
            if showTitle {
                Text(model.music.title)
                    .font(.system(size: model.inlineTextSize, weight: model.metrics.textWeight))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: model.centerTitleLimit)
                    .fixedSize()   // 글자 본래 폭(최대 centerTitleLimit)만 차지하게: 남는 폭으로 늘어나지 않게 한다
                    // 제목이 바뀔 때 이전 제목과 새 제목을 겹쳐 흐리게 바꾸지 않고 바로 바꾼다(겹치면 두 제목이 엉켜 보인다)
                    .contentTransition(.identity)
            }
        }
        .frame(height: model.inlineArtSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(active ? 1 : 0)
        // 사라질 때는 바로(0.08초) 흐려져, 곡 정보로 바뀌는 동안 이전 제목과 시간이 겹쳐 남지 않게 한다
        .animation(easeOutAnim(active ? 0.25 : 0.08), value: active)
        .allowsHitTesting(false)
    }

    /// 볼륨·밝기 표시: 아이콘은 음악 커버·알림 아이콘과 같은 28pt 칸(노치 왼쪽 가장자리에서 inlineArtMargin),
    /// 막대는 노치 오른쪽 칸에서 노치 쪽 간격 musicInnerGap부터 오른쪽 여백 20pt까지, 높이는 아이콘 중심(위에서 14pt).
    /// 한/A 표시와 같은 이유로 늘 그려 두고 투명도만 바꿔, 노치가 넓어지는 동안 가장자리에 붙어 움직이게 한다.
    /// 볼륨과 밝기는 각각 따로 그려, 서로 바뀔 때는 막대가 이어 움직이지 않고 교차해 바뀐다.
    @ViewBuilder
    private func inlineLevelHUD(_ kind: HUDKind, w: CGFloat, inlineW: CGFloat) -> some View {
        let active = model.inline == .hud && model.hud.kind == kind
        let st = model.levelState(kind)
        let m = model.inlineArtMargin
        // 대시보드가 열려 있으면 패널 폭이 그대로라 따라갈 가장자리가 없다. 그때는 처음부터 대시보드 폭 기준 최종 자리에
        // 두어, 뜰 때 안쪽(음악 인라인 폭 기준 자리)에서 바깥으로 미끄러지며 나타나지 않게 한다.
        let span = model.dashboard ? model.dashboardWidth : inlineW
        let wing = (span - model.notch.width) / 2
        let edge = (w - span) / 2 + headerEdge
        // 막대 오른쪽 끝은 노치 가장자리에서 barTrailing만큼 띄운다(아이콘 쪽 바깥 여백 10pt보다 넉넉하게)
        let islandDash = model.form == .island && model.dashboard
        let barTrailing = islandDash ? model.dashHeaderInset : model.levelBarTrailing
        let barW: CGFloat = {
            if model.form == .notch { return max(wing - model.musicInnerGap - barTrailing, 0) }
            // 아일랜드 대시보드: 노치처럼 오른쪽 절반. 인라인: 가운데에 피할 자리가 없어 아이콘 오른쪽부터 끝까지.
            if islandDash { return max(span / 2 - barTrailing, 0) }
            return max(span - m - model.inlineArtSize - model.musicInnerGap - barTrailing, 0)
        }()
        ZStack {
            // 음소거·해제나 볼륨 단계에 따라 아이콘이 바뀔 때 SF Symbols 교체 효과를 건다.
            // 애니메이션은 여기서 따로 걸지 않고 컨트롤러가 건다(따로 걸면 노치가 펼쳐지는 동안 자리가 어긋난다).
            // 볼륨은 물결 3개짜리 스피커 하나를 두고 볼륨만큼 물결을 그린다(variable draw). 예전처럼 물결 1·2·3개 아이콘을
            // 바꿔 끼우면 단계를 넘나들 때 아이콘 전체가 사라졌다 다시 생기는 것처럼 보였다.
            // 음소거·0일 때만 다른 아이콘(스피커에 사선)으로 바꿔 끼운다.
            Image(systemName: hudSymbol(st), variableValue: hudVariable(st))
                .symbolVariableValueMode(.draw)
                .font(.system(size: model.inlineIconSize, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: model.inlineArtSize, height: model.inlineArtSize)
                .padding(.leading, edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // 음소거하면 막대를 0으로 떨어뜨리지 않고 원래 볼륨 자리에서 흐리게 한다(볼륨 값은 유지된다는 뜻)
            // 막대 색: iOS 제어 센터처럼 밝기는 노랑(systemYellow 어두운 모드 #FFD60A), 볼륨은 하늘색(systemCyan 어두운 모드 #64D2FF)
            LevelBar(level: CGFloat(st.level),
                     color: kind == .brightness ? Color(red: 1, green: 0.839, blue: 0.039) : Color(red: 0.392, green: 0.824, blue: 1),
                     dimmed: st.muted)
                .frame(width: barW, height: model.inlineArtSize)
                .padding(.trailing, (w - span) / 2 + barTrailing)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .foregroundStyle(Color.white)
        .padding(.top, headerShift)
        .opacity(active ? 1 : 0)
        .allowsHitTesting(false)
    }

    // MARK: 인라인 한 줄

    @ViewBuilder
    private var inlineRow: some View {
        switch model.inline {
        case .none:
            Color.clear
        case .notification:
            // 아이콘 자리만 비워 둔다(아이콘은 inlineNotiIcon이 음악 커버와 같은 자리에 그린다).
            // 바깥 여백은 음악과 같은 inlineArtMargin, 노치 쪽 간격은 musicInnerGap.
            // 글자는 아이콘 중심 높이에 맞추려고 위에서 아이콘 높이만큼의 줄 안에서 가운데 정렬한다.
            if model.item != nil, model.form == .island {
                // 아일랜드: 가운데에 피할 자리가 없어 아이콘, 보낸 사람, 본문을 한 줄로 잇는다(본문은 오른쪽 끝에 붙인다)
                HStack(spacing: 0) {
                    Text(model.displayTitle)
                        .font(.system(size: model.inlineTextSize, weight: model.metrics.textWeight))
                        .lineLimit(1)
                        .layoutPriority(1)
                    Spacer(minLength: islandBodyFits ? Island.textGap : 0)
                    if islandBodyFits {
                        Text(model.displayBody)
                            .font(.system(size: model.inlineTextSize))
                            .foregroundStyle(Color.white.opacity(0.85))
                            .lineLimit(1)
                    }
                }
                .padding(.leading, model.metrics.notiTextLeading)
                .padding(.trailing, model.metrics.notiTextTrailing)
                .frame(height: model.inlineArtSize)
                .padding(.top, model.inlineTop)
                .frame(maxHeight: .infinity, alignment: .top)
            } else if model.item != nil {
                let m = model.inlineArtMargin
                wings(outerLeading: m, outerTrailing: m, inner: model.musicInnerGap) {
                    Color.clear.frame(width: model.inlineArtSize, height: 1)
                    Text(model.displayTitle)
                        .font(.system(size: model.inlineTextSize, weight: model.metrics.textWeight))
                        .lineLimit(1)
                } right: {
                    // 메시지는 오른쪽 칸의 바깥쪽(오른쪽 끝)에 붙인다
                    Text(model.displayBody)
                        .font(.system(size: model.inlineTextSize))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .frame(height: model.inlineArtSize)
                .padding(.top, model.inlineTop)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        case .music, .musicVoice:
            // 앨범 커버와 파형은 sharedArtwork, inlineWaveform이, 마이크·헤드셋은 inlineVoice가 정해진 자리에 그리므로 비워 둔다.
            Color.clear
        case .trackInfo:
            // 제목·가수는 trackInfoTexts가 따로 그린다(노치 쪽에서 좌우로 나오고 들어가는 전환을 위해)
            Color.clear
        case .hud, .voice:
            // 볼륨·밝기, 한/A, 디스코드 보이스 표시는 각각의 오버레이(inlineLevelHUD 등)가 노치 가장자리에 붙여 따로 그린다
            Color.clear
        }
    }

    /// 아일랜드 알림에 본문이 들어갈지. 메뉴 막대에 자리가 모자라 본문이 조각만 남으면 빼고 보낸 사람만 보인다.
    private var islandBodyFits: Bool {
        let title = textWidth(model.displayTitle, .systemFont(ofSize: model.inlineTextSize, weight: model.metrics.textNSWeight))
        let body = textWidth(model.displayBody, .systemFont(ofSize: model.inlineTextSize))
        let left = model.inlineWidth - model.metrics.notiTextLeading - model.metrics.notiTextTrailing - Island.textGap - title
        return left >= min(body, 28) || model.inlineWidth >= NotiSize.small.islandWidth
    }

    private func hudSymbol(_ st: HUDState) -> String {
        let l = st.level
        switch st.kind {
        case .brightness: return l < 0.4 ? "sun.min.fill" : "sun.max.fill"
        case .input: return "globe"
        case .focus: return st.symbol
        case .volume:
            if st.muted || l == 0 { return "speaker.slash.fill" }
            return "speaker.wave.3.fill"
        }
    }

    /// 물결을 얼마나 그릴지(0~1). 볼륨 아이콘에만 쓴다.
    private func hudVariable(_ st: HUDState) -> Double? {
        guard st.kind == .volume, !st.muted, st.level > 0 else { return nil }
        return Double(st.level)
    }

    /// 노치 왼쪽 칸 | 노치 자리 | 오른쪽 칸. 양쪽 칸 폭은 같다(model.wing).
    /// outerLeading/outerTrailing: 노치 모양 바깥 가장자리에서 내용까지의 여백
    /// inner: 노치 쪽 간격(왼쪽 칸의 오른쪽, 오른쪽 칸의 왼쪽)
    private func wings<L: View, R: View>(outerLeading: CGFloat = 16, outerTrailing: CGFloat = 18, inner: CGFloat = 10,
                                         @ViewBuilder _ left: () -> L, @ViewBuilder right: () -> R) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: model.musicInnerGap) { left() }   // 아이콘과 보낸 사람 사이
                .padding(.leading, outerLeading)
                .padding(.trailing, inner)
                .frame(width: model.wing, alignment: .leading)
            Color.clear.frame(width: model.notch.width)
            HStack(spacing: 0) { right() }
                .padding(.leading, inner)
                .padding(.trailing, outerTrailing)
                .frame(width: model.wing, alignment: .leading)
        }
    }
}
