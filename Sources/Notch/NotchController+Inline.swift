// NotchController+Inline.swift: 노치 제어 중 인라인 표시 고르기와 전환(폭과 자리는 InlineLayout.swift)

import Cocoa
import SwiftUI
import Combine
import CoreAudio

extension NotchController {
    // MARK: 인라인 전환

    /// music: 아직 화면 상태에 넣지 않은 새 음악 정보로 판단할 때(곡 바뀜 전환을 고를 때)
    /// (점검(SelfTest)이 지금 보이는 표시와 견주려고 밖에서도 부른다)
    func desiredInline(music: MusicState? = nil, timer: TimerState? = nil) -> InlineKind {
        let now = Date()
        let mu = music ?? model.music, ti = timer ?? model.timer
        if hudUntil > now { return .hud }
        if notiUntil > now, model.item != nil { return .notification }
        if ti.done { return .timerDone }
        // 전체 화면에서는 알림(끝난 타이머도)과 OSD만 띄운다(음악, 곡 정보, 통화는 숨김)
        if model.fullscreen { return .none }
        if trackInfoUntil > now, !model.playingHidden, mu.hasTrack, mu.playing { return .trackInfo }
        // 메뉴 막대의 메뉴나 아이콘이 노치 옆 칸까지 오면 계속 떠 있는 표시는 양쪽 다 접고 노치만 남긴다
        // (2027-01-02 상우님과 시안으로 정함. 도는 타이머는 옆에 자리가 있으면 알약으로 남는다: NotchModel.sideTimer)
        if model.sidesBlocked { return .none }
        return lastingInline(mu, ti)
    }

    /// 계속 떠 있는 표시(음악, 통화, 타이머)
    private func lastingInline(_ mu: MusicState, _ ti: TimerState) -> InlineKind {
        // 재생 중이거나, 일시정지한 지 10분이 안 됐으면 음악을 보인다(스포티파이를 끄면 곡 정보가 비어 사라진다).
        // 디스코드 보이스 채널에도 연결돼 있으면 둘을 함께 보인다.
        if mu.hasTrack && !model.playingHidden && (mu.playing || pausedUntil > Date()) { return model.voiceShown ? .musicVoice : .music }
        // 음악이 없을 때는 보이스 채널에 연결돼 있는 동안 계속 보인다
        if model.voiceShown { return .voice }
        if ti.active { return .timer }
        return .none
    }

    /// 메뉴 막대에 자리가 있으면 계속 떠 있을 표시가 있는지(접혀 있어도). 있을 때만 메뉴 막대 자리를 2초마다 읽는다.
    var hasLastingInline: Bool { lastingInline(model.music, model.timer) != .none }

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
        let anim = custom ?? ((!involvesHUD && (fromNone || toNone || model.peekShown || k == .timerDone)) ? model.style.inlineAnim : model.style.quickAnim)
        withAnimation(anim) {
            update?()
            model.inline = k
            model.wing = model.wing(for: k)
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
