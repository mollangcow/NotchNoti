// MusicInline.swift: 노치 화면(NotchView) 중 음악: 앨범 커버, 파형, 제목, 곡 정보

import Cocoa
import SwiftUI

extension NotchView {
    /// 인라인: 위쪽은 0(베젤에 가려짐), 노치 왼쪽 가장자리와 아래쪽에서 같은 여백(inlineArtMargin).
    ///         모서리는 노치 아래 모서리와 동심원이 되게 (노치 반지름 − 여백).
    /// 대시보드: 플레이어 카드의 커버 자리(cardArtSize).
    @ViewBuilder
    func sharedArtwork(w: CGFloat) -> some View {
        let inCard = model.dashboard && !model.emojiMode && model.music.hasTrack
        let inInline = !model.dashboard && (model.inline.showsMusic || model.inline == .trackInfo)
        if inCard || inInline {
            let size = inCard ? model.cardArtSize : model.inlineSlotSize
            // 인라인 모서리는 노치 아래 모서리와 동심원: (노치 반지름 − 여백)
            let corner = inCard ? model.cardArtCorner : model.inlineArtCorner
            let inset = model.musicCardInset   // 아일랜드는 플레이어를 카드로 감싸 그 안쪽 여백만큼 들어간다
            let x = inCard ? model.dashEdge(in: w) + model.dashPadH + inset : model.inlineEdge(in: w) + model.inlineSlotInset
            // 오버레이 전체에 inlineTop만큼 위 여백이 있으므로 카드 자리에서는 그만큼 뺀다
            // (아일랜드 인라인은 커버가 작아 위아래 가운데로 내린다)
            let y = inCard ? model.notch.height + model.dashHeaderExtra + model.dashPadTop + model.controlDrawerOffset + inset - model.inlineTop
                           : model.inlineSlotTop
            // 위치 이동(offset) 대신 노치 모양 가장자리에서의 여백(padding)으로 놓는다. 그래야 노치가 넓어지거나
            // 좁아지는 동안 가장자리에 붙어서 정확히 같이 움직인다(offset은 크기 변화와 따로 움직여 어긋났다).
            // 웹 재생의 커버를 미리보기에서 가리면 커버 대신 브라우저 아이콘(대시보드 카드는 커버 그대로)
            Artwork(music: !inCard && model.inlineArtHidden ? model.music.withoutArtwork : model.music, size: size, corner: corner,
                    animatesChange: inCard, direction: model.coverDirection)
                // 음악 카드에서 일시정지하면 커버가 조금 작아지고 흐려진다(2026-12-22 상우님 요청). 클립보드가 열리면 투명도로만 숨겨 복귀 시 재생성을 피한다.
                .scaleEffect(inCard && model.coverPaused ? 0.9 : 1)
                .opacity(inCard && (model.cardLeaving || model.clipboardMode) ? 0 : (inCard && model.coverPaused ? 0.6 : 1))
                .animation(model.clipboardMode ? easeOutAnim(0.1) : dashContentIn, value: model.clipboardMode)
                .allowsHitTesting(!(inCard && model.clipboardMode))
                .padding(.leading, x)
                .padding(.top, y)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .transition(.opacity)
        }
    }

    /// 인라인 파형: 앨범 커버와 좌우 대칭. 커버와 같은 크기의 정사각 영역을 노치 오른쪽 가장자리와 아래쪽에서
    /// inlineArtMargin만큼, 위쪽은 0으로 두고, 막대가 그 영역을 왼쪽 끝부터 오른쪽 끝까지 채우고 영역의 세로 가운데를 기준으로 위아래로 자란다.
    @ViewBuilder
    func inlineWaveform(w: CGFloat) -> some View {
        if !model.dashboard && (model.inline.showsMusic || model.inline == .trackInfo) {
            // 아일랜드는 커버와 같은 크기(앱 아이콘 크기)로 알약 오른쪽 끝 곡선의 중심에 둔다(커버와 좌우 대칭)
            let m = model.inlineSlotInset
            let size = model.inlineSlotSize
            // 평소에는 노치 오른쪽 끝(커버와 대칭), 디스코드와 함께면 왼쪽 커버 바로 옆.
            // 둘 다 왼쪽 가장자리에서의 여백으로 놓아, 자리를 옮길 때 미끄러지듯 움직이고 넓어지는 가장자리도 따라간다.
            let x = model.voiceLayout
                ? model.inlineEdge(in: w) + m + size + model.coverWaveGap
                : (w + model.inlineWidth) / 2 - m - size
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
            // 노치 안에 남은 시간을 넣으면 파형 자리에 온다
            .opacity((model.inline == .trackInfo && model.voiceLayout) || model.timerInside ? 0 : 1)
            .transition(.opacity)
        }
    }

    /// 곡이 바뀐 직후의 제목(왼쪽)·가수(오른쪽). 글자 영역은 노치 가장자리에서 잘라 두고, 글자만 넣고 빼서
    /// 제목은 노치 왼쪽 가장자리에서 왼쪽으로, 가수는 노치 오른쪽 가장자리에서 오른쪽으로 밀려 나오고 들어가게 한다.
    /// 제목은 커버 오른쪽 8pt부터 왼쪽 정렬, 가수는 파형 왼쪽 8pt까지 오른쪽 정렬. 곡 정보 폭에 안 들어가면 끝을 "…"로 줄인다.
    @ViewBuilder
    func trackInfoTexts(w: CGFloat) -> some View {
        let show = !model.dashboard && model.inline == .trackInfo
        let art = model.inlineArtSize
        // 각 글자 영역: 바깥쪽은 노치 가장자리에서 (여백 + 커버/파형 + 8), 안쪽은 노치 자리까지.
        // 위치는 노치 가장자리에서의 여백(padding)으로 잡아 넓어지는 가장자리에 붙어 움직인다.
        // 통화 중이면 왼쪽은 커버와 파형, 오른쪽은 마이크와 헤드셋 두 칸 다음부터 글자를 둔다
        let (roomL, roomR) = model.trackRooms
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
        .padding(.leading, model.inlineEdge(in: w) + model.trackTextLeading)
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
        .padding(.trailing, model.inlineEdge(in: w) + model.trackTextTrailing)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }

    /// 아일랜드의 음악 제목 하나. 음악 캡슐에서는 가운데, 곡이 바뀐 직후(곡 정보)에는 커버 바로 오른쪽에 둔다.
    /// 예전에는 곡 정보 제목과 가운데 제목이 다른 글자여서 하나가 빠지고 다른 하나가 나타나 끊겨 보였다(2026-12-07).
    /// 이제 같은 글자가 두 자리 사이를 캡슐이 줄고 느는 움직임과 함께 미끄러져 오간다.
    /// 넘치는 제목은 "…" 대신 오른쪽 끝을 흐리게 잘라, 자리를 옮기는 동안 잘리는 폭이 함께 부드럽게 바뀌게 한다.
    @ViewBuilder
    func islandTitle(w: CGFloat) -> some View {
        let k = model.inline
        let track = k == .trackInfo
        let active = model.form == .island && !model.dashboard && !model.music.title.isEmpty && !model.inlineTitleHidden
            && (k.showsMusic || track)
        let (x, width, cut) = model.islandTitlePlace(in: w)
        let fade: CGFloat = cut ? 16 : 0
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

    /// 노치가 없는 화면의 가운데 정보: 음악 제목. (디스코드 통화 누적 시간은 2026-12-08 상우님 요청으로 뺐다: 버그가 많았다)
    /// 인라인은 화면 가운데에 놓이므로 오버레이 전체 폭의 가운데에 둔다. 가운데 폭은 컨트롤러가 내용에 맞춰 넓혀 둔다.
    @ViewBuilder
    func inlineCenterInfo() -> some View {
        let k = model.inline
        let active = !model.dashboard && model.showsCenterInfo && (k.showsMusic || k == .voice)
        // 아일랜드의 음악 제목은 islandTitle이 그린다(곡 정보 제목과 하나로 이어 움직이게)
        let showTitle = k.showsMusic && !model.music.title.isEmpty && model.form == .notch && !model.inlineTitleHidden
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
}
