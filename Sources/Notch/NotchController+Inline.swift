// NotchController+Inline.swift: 노치 제어 중 인라인 표시 고르기와 전환, 폭 계산

import Cocoa
import SwiftUI
import Combine
import CoreAudio

extension NotchController {
    // MARK: 인라인 전환

    /// music: 아직 화면 상태에 넣지 않은 새 음악 정보로 판단할 때(곡 바뀜 전환을 고를 때)
    /// (점검(SelfTest)이 지금 보이는 표시와 견주려고 밖에서도 부른다)
    func desiredInline(music: MusicState? = nil) -> InlineKind {
        let now = Date()
        let mu = music ?? model.music
        if hudUntil > now { return .hud }
        if notiUntil > now, model.item != nil { return .notification }
        // 전체 화면에서는 알림과 OSD만 띄운다(음악, 곡 정보, 통화는 숨김)
        if model.fullscreen { return .none }
        if trackInfoUntil > now, mu.hasTrack, mu.playing { return .trackInfo }
        // 재생 중이거나, 일시정지한 지 10분이 안 됐으면 음악을 보인다(스포티파이를 끄면 곡 정보가 비어 사라진다).
        // 디스코드 보이스 채널에도 연결돼 있으면 둘을 함께 보인다.
        if mu.hasTrack && (mu.playing || pausedUntil > now) { return model.voiceShown ? .musicVoice : .music }
        // 음악이 없을 때는 보이스 채널에 연결돼 있는 동안 계속 보인다
        if model.voiceShown { return .voice }
        return .none
    }

    /// 노치가 없는 화면에서 가운데 정보(음악 제목)가 들어갈 만큼 양쪽 칸에 더할 폭
    func centerExtra(_ k: InlineKind) -> CGFloat {
        guard model.showsCenterInfo, k == .music || k == .voice || k == .musicVoice else { return 0 }
        let title = centerTitleWidth(k)
        guard title > 0 else { return 0 }
        // 양쪽 칸에는 이미 노치 쪽 간격(musicInnerGap)이 들어 있으므로 내용 폭만 맞추고, 양끝에 2pt씩만 더 띄운다
        return max(0, (title + 4 - model.notch.width) / 2)
    }

    /// 가운데에 보일 음악 제목의 폭(최대 centerTitleMax). 제목이 없거나 보이스만 있으면 0.
    func centerTitleWidth(_ k: InlineKind) -> CGFloat {
        guard k != .voice, !model.music.title.isEmpty, !model.inlineTitleHidden else { return 0 }
        return min(textWidth(model.music.title, .systemFont(ofSize: model.inlineTextSize, weight: model.metrics.textNSWeight)), InlineMetrics.centerTitleMax)
    }

    func wing(for k: InlineKind) -> CGFloat {
        if model.form == .island, let total = islandTotal(k) { return islandWing(total) }
        let extra = centerExtra(k)
        switch k {
        case .none: return 0
        case .music: return model.musicWing + extra
        case .musicVoice: return model.musicVoiceWing + extra
        case .trackInfo: return trackWing
        // 입력 소스는 지구본과 입력 소스 칸(28pt 칸 수만큼, 또는 지금 글자와 이름)만 들어가는 폭으로 좁힌다
        case .hud:
            switch model.hud.kind {
            case .input: return model.inputHUDWing
            case .focus: return model.musicWing   // 아이콘 칸 + 켬/끔 한 칸
            default: return model.hudWing
            }
        case .notification: return notiWing
        case .voice: return model.inputWing + extra   // 왼쪽 디스코드 아이콘, 오른쪽 마이크와 헤드셋 두 칸
        }
    }

    /// 아일랜드 인라인의 전체 폭. 노치처럼 가운데(카메라) 자리를 비우지 않고 내용만큼만 넓힌다.
    /// 왼쪽 묶음, 가운데 글자(음악 제목), 오른쪽 묶음 순서이고, 가운데 글자가 알약 가운데에 오도록
    /// 양쪽 묶음은 더 긴 쪽에 맞춘다. nil이면 따로 재는 종류(곡 정보, 알림: measureTrack, measure).
    func islandTotal(_ k: InlineKind) -> CGFloat? {
        let mg = model.inlineArtMargin, art = model.inlineArtSize, gap = model.musicInnerGap
        let icon = model.inlineSlotInset + model.inlineSlotSize   // 왼쪽 칸(디스코드 아이콘)
        func sides(_ l: CGFloat, _ r: CGFloat, _ c: CGFloat) -> CGFloat { max(l, r) * 2 + c }
        switch k {
        case .none: return model.notch.width
        // 음악 캡슐은 제목 길이와 상관없이 고정 폭(넘치는 제목은 자른다). 통화가 함께여도 가운데 캡슐은 음악만(통화는 사이드 캡슐).
        case .music, .musicVoice: return Island.musicWidth(height: model.notch.height)
        case .voice: return sides(icon + gap, gap + model.voiceRightBlock, centerTitleWidth(k))
        case .hud:
            switch model.hud.kind {
            case .input: return mg + art + Island.hudGap + model.inputBlock + mg    // 지구본, 간격, 입력 소스 칸
            case .focus: return mg + art + Island.hudGap + art + mg                        // 아이콘, 간격, 켬/끔
            default: return Island.levelWidth
            }
        case .trackInfo, .notification: return nil
        }
    }

    /// 지금 보여야 할 내용이 바뀌었으면 전환한다.
    func refresh() {
        let k = desiredInline()
        if k != model.inline { transition(to: k) }
        scheduleRefresh()
    }

    /// 인라인 내용을 바꿔 끼운다. 내용과 폭은 같은 애니메이션 안에서 바뀐다.
    /// 곡선: 빈 노치가 펼쳐지거나 다시 접힐 때는 대시보드와 같은 ease-out(easeOutQuint, 0.36초).
    /// 볼륨·밝기 HUD가 끼어들거나 빠질 때, 떠 있는 내용이 다른 내용으로 바뀔 때(연달아 오는 알림 등)는
    /// 바로 반응하는 빠른 감속 곡선(0.24초)을 써서 키 입력이나 알림보다 전환이 늦게 밀려 보이지 않게 한다.
    /// anim: 곡선을 따로 정할 때(열린 대시보드에서 음악 카드가 생기고 없어질 때)
    func transition(to k: InlineKind, anim custom: Animation? = nil, update: (() -> Void)? = nil) {
        // 알림 인라인이 끝나면 몇 초 떠 있었는지, 무엇으로 바뀌었는지 남긴다("너무 빨리 닫힌다"를 확인하려고)
        if model.inline == .notification, k != .notification, let at = notiShownAt {
            let why = Date() >= notiUntil ? "시간이 다 됨" : (k == .hud ? "볼륨, 밝기 등 표시가 덮음" : "다른 표시로 바뀜")   // 번역 안 함: 로그용 까닭
            log("알림 인라인 끝: \(String(format: "%.1f", Date().timeIntervalSince(at)))초 떠 있음(\(why), 다음 \(k))")
            notiShownAt = nil
        }
        let fromNone = model.inline == .none, toNone = k == .none
        let involvesHUD = k == .hud || model.inline == .hud
        let anim = custom ?? ((!involvesHUD && (fromNone || toNone)) ? model.style.inlineAnim : model.style.quickAnim)
        withAnimation(anim) {
            update?()
            model.inline = k
            model.wing = wing(for: k)
            model.seq += 1
        }
        scheduleRefresh()
    }

    /// HUD와 알림이 끝나는 시각에 다시 확인한다.
    func scheduleRefresh() {
        refreshWork?.cancel()
        let now = Date()
        // 계속 남겨 두는 설정(distantFuture)은 다시 확인할 때가 없으므로 뺀다
        guard let next = [hudUntil, notiUntil, pausedUntil, trackInfoUntil].filter({ $0 > now && $0 < .distantFuture }).min() else { return }
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        refreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + next.timeIntervalSince(now) + 0.01, execute: work)
    }
}
