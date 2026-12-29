// VoiceInline.swift: 노치 화면(NotchView) 중 디스코드 통화: 노치 줄의 표시와 아일랜드 사이드 캡슐

import Cocoa
import SwiftUI

extension NotchView {
    /// 디스코드 보이스 표시: 왼쪽은 통화 파형(설정에서 끄면 디스코드 아이콘), 오른쪽은 마이크와 헤드셋(음소거면 빨간색에 사선).
    /// 다른 인라인 표시처럼 늘 그려 두고 투명도만 바꿔, 노치가 펼쳐질 때 가장자리를 따라 움직이게 한다.
    @ViewBuilder
    func inlineVoice(w: CGFloat) -> some View {
        let active = !model.dashboard && (model.inline == .voice || model.voiceLayout)
        let island = model.form == .island
        // 아일랜드: 디스코드 아이콘과 마이크·헤드셋을 작은 원형 칸에 두고, 양 끝 칸을 알약 끝 반원의 중심에 둔다(동심원)
        let slot = model.inlineSlotSize
        let edge = model.inlineEdge(in: w) + model.inlineSlotInset
        let down = model.inlineSlotTop
        let symbol = island ? Island.symbolSize(height: model.notch.height) : model.inlineIconSize
        let v = model.voice
        // 통화 파형: 왼쪽 두 칸 폭(오른쪽 마이크와 헤드셋 묶음과 같은 폭)
        let wave = voiceWaveOn
        let pair = slot * 2 + (island ? Island.iconGap : 0)
        // 음악과 함께일 때는 왼쪽에 커버와 음악 파형이 있고, 노치 안에 타이머를 넣으면 그 자리에 오므로 숨긴다
        let leftShown = model.inline == .voice && !model.timerInside
        ZStack {
            VoiceWaveBars(levels: model.voiceLevels, muted: v.muted, deafened: v.deafened,
                          onScreen: model.panelOnScreen && active && leftShown && wave, box: slot, width: pair)
                .padding(.leading, edge)
                .padding(.top, down)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .opacity(leftShown && wave ? 1 : 0)
            Image(nsImage: appIcon("com.hnc.Discord"))
                .resizable()
                .frame(width: SenderIcon.drawnSize(slot, fill: true, circle: island),
                       height: SenderIcon.drawnSize(slot, fill: true, circle: island))
                .frame(width: slot, height: slot)
                .clipShape(island ? AnyShape(SenderIcon.islandClip(slot)) : AnyShape(Rectangle()))   // 알약 끝과 같은 곡선
                .padding(.leading, edge)
                .padding(.top, down)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .opacity(leftShown && !wave ? 1 : 0)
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

    @ViewBuilder
    func sideCapsule(mainWidth w: CGFloat) -> some View {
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
}
