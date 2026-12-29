// NotificationInline.swift: 노치 화면(NotchView) 중 알림: 아이콘과 글자 줄

import Cocoa
import SwiftUI

extension NotchView {
    /// 인라인 알림 아이콘: 음악 커버와 같은 자리·크기(위 0, 왼쪽·아래 inlineArtMargin, inlineArtSize).
    /// 이어서 오는 알림은 인라인 줄과 같은 위아래 교체 전환을 쓴다.
    @ViewBuilder
    func inlineNotiIcon(w: CGFloat) -> some View {
        if !model.dashboard && model.inline == .notification && !model.peekShown, let item = model.item {
            // 음악 커버와 같은 칸. 아일랜드는 알약 끝 반원과 동심원인 작은 원형 아이콘(반원의 중심에 둔다)
            SenderIcon(item: NotiPrivacy.apply(item, inline: true), size: model.inlineSlotSize, fillAppIcon: true,
                       circle: model.form == .island)
                .padding(.leading, model.inlineEdge(in: w) + model.inlineSlotInset)
                .padding(.top, model.inlineSlotTop)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .id(model.seq)
                .transition(Self.swap)
        }
    }

    @ViewBuilder
    var inlineRow: some View {
        switch model.inline {
        case .none:
            Color.clear
        case .notification:
            // 아이콘 자리만 비워 둔다(아이콘은 inlineNotiIcon이 음악 커버와 같은 자리에 그린다).
            // 바깥 여백은 음악과 같은 inlineArtMargin, 노치 쪽 간격은 musicInnerGap.
            // 글자는 아이콘 중심 높이에 맞추려고 위에서 아이콘 높이만큼의 줄 안에서 가운데 정렬한다.
            if model.peekShown, let item = model.item {
                peekCard(item)
            } else if model.item != nil, model.form == .island {
                // 아일랜드: 가운데에 피할 자리가 없어 아이콘, 보낸 사람, 본문을 한 줄로 잇는다(폭이 내용에 맞아 사이는 Island.textGap)
                HStack(spacing: 0) {
                    Text(model.displayTitle)
                        .font(.system(size: model.inlineTextSize, weight: model.metrics.textWeight))
                        .lineLimit(1)
                        .layoutPriority(1)
                    Spacer(minLength: model.islandBodyFits ? model.islandNotiGap : 0)
                    if model.islandBodyFits {
                        Text(model.displayBody)
                            .font(.system(size: model.inlineTextSize))
                            .foregroundStyle(Color.white.opacity(0.85))
                            .lineLimit(1)
                    }
                }
                .padding(.leading, model.metrics.notiTextLeading)
                .padding(.trailing, model.metrics.notiTextTrailing)
                .frame(height: model.inlineArtSize)
                // ×가 나오면 그 밑의 본문 끝을 흐린다(알약 폭은 그대로)
                .mask {
                    ZStack {
                        Color.black.opacity(model.previewCloseShown ? 0 : 1)
                        HStack(spacing: 0) {
                            Color.black
                            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 14)
                            Color.clear.frame(width: Island.closeSize + Island.closeInset(height: model.notch.height) + 2)
                        }
                    }
                }
                .overlay(alignment: .trailing) {
                    previewClose(size: Island.closeSize).padding(.trailing, Island.closeInset(height: model.notch.height))
                }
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
                        .padding(.trailing, model.previewCloseShown ? 26 : 0)   // × 자리
                }
                .frame(height: model.inlineArtSize)
                .overlay(alignment: .trailing) { previewClose(size: 18).padding(.trailing, m) }
                .padding(.top, model.inlineTop)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        case .timerDone:
            timerDoneCard
        case .timer:
            Color.clear   // 남은 시간은 inlineTimer가 그린다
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

    /// 미리보기에 마우스를 올렸을 때 나오는 ×(알림 센터의 ×와 같은 모양)
    @ViewBuilder
    private func previewClose(size: CGFloat) -> some View {
        if model.previewCloseShown {
            DismissButton(size: size, hit: 5) { send(.closePreview) }
                .transition(.opacity.combined(with: .scale(scale: 0.7)))
        }
    }

    /// 살짝 펼친 알림: 프로필 사진(또는 앱 아이콘), 보낸 사람, 받은 시각, 본문 두 줄.
    /// 늘 다 펼친 크기로 그려 두어, 모양이 커지는 동안 글자 줄이 다시 나뉘지 않는다.
    private func peekCard(_ item: NotiItem) -> some View {
        let p = model.peek, notch = model.form == .notch
        return HStack(alignment: notch ? .top : .center, spacing: p.gap) {
            SenderIcon(item: NotiPrivacy.apply(item, inline: true), size: p.icon, fillAppIcon: true)
                .padding(.top, notch ? 4 : 0)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(model.displayTitle)
                        .font(.system(size: p.titleSize, weight: model.metrics.textWeight))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(agoText(item.date))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .fixedSize()
                        .opacity(model.previewCloseShown ? 0 : 1)
                        .overlay(alignment: .trailing) { previewClose(size: 18) }
                }
                Text(model.displayBody)
                    .font(.system(size: p.bodySize))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: model.peekTextWidth)
        }
        .padding(.leading, p.leading)
        .padding(.trailing, p.trailing)
        .padding(.top, notch ? p.top : 0)
        .frame(width: model.inlineWidth, height: model.peekHeight, alignment: notch ? .top : .center)
    }
}
