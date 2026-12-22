// NotchController+Media.swift: 노치 제어 중 HUD(볼륨, 밝기, 입력 소스, 집중 모드), 음악, 디스코드 통화 표시

import Cocoa
import SwiftUI
import Combine
import CoreAudio

extension NotchController {
    // MARK: HUD, 음악

    func showHUD(_ state: HUDState) {
        hudUntil = Date().addingTimeInterval(1.5)
        let input = state.kind == .input
        if model.inline == .hud && model.hud.kind == state.kind {
            // 같은 HUD면 내용만 바꾼다. 한/A는 원이 미끄러지는 곡선, 볼륨·밝기는 실제 값과 같은 0.18초 감속,
            // 음소거·해제는 막대가 흐려지고 아이콘이 바뀌는 0.2초. (노치가 펼쳐질 때는 transition의 곡선 하나로 함께 움직인다)
            let anim: Animation = input ? .timingCurve(0.3, 0, 0.2, 1, duration: 0.3 * animScale)
                : (state.muted != model.levelState(state.kind).muted ? .easeInOut(duration: 0.2 * animScale)
                   // 막대는 실제 값이 바뀌는 곡선(LevelRamp: 0.18초 ease-out)과 같게 움직인다
                   : .timingCurve(0.33, 1, 0.68, 1, duration: LevelRamp.duration * animScale))
            withAnimation(state.kind == .focus ? .easeInOut(duration: 0.2 * animScale) : anim) {
                model.hud = state
                applyHUD(state)
            }
            scheduleRefresh()
        } else {
            // 볼륨(또는 밝기) 표시가 안 보이던 상태에서 뜨면, 그 표시의 아이콘·막대 값은 애니메이션 없이 먼저 바꿔 둔다.
            // 펼쳐지는 동안 아이콘 모양이 함께 바뀌면 SF Symbols 교체 효과가 이전 아이콘을 이전 자리에 남겨 어긋나 보였다.
            // (한/A는 이전 글자 자리에서 새 글자 자리로 미끄러지는 것이 의도라 그대로 둔다)
            // 같은 HUD가 떠 있는 경우는 위에서 처리했으므로 여기 오면 그 표시는 안 보이는 상태다.
            if !input {
                var tr = Transaction(); tr.disablesAnimations = true
                withTransaction(tr) { applyHUD(state) }
            }
            transition(to: .hud) {
                self.model.hud = state
                self.applyHUD(state)
            }
        }
    }

    /// HUD 종류별로 따로 기억하는 상태에 넣는다(각 표시는 늘 그려 두고 자기 상태만 본다)
    func applyHUD(_ state: HUDState) {
        switch state.kind {
        case .input: applyInput(state)
        case .focus: model.focusHUD = state
        case .volume, .brightness: model.setLevelState(state)
        }
    }

    /// 앱을 켤 때의 입력 소스 글자를 넣어 둔다(첫 전환도 이전 글자 자리에서 출발하게).
    func setInitialInput(_ state: HUDState) { applyInput(state) }

    /// 입력 소스 글자와 칸(또는 이름)을 넣는다. 칸 구성이 그대로면 글자만 바뀌어 원이 미끄러진다.
    func applyInput(_ state: HUDState) {
        if model.inputOptions != state.options { model.inputOptions = state.options }
        if model.inputName != state.name { model.inputName = state.name }
        model.inputGlyph = state.glyph
    }

    /// 디스코드 보이스 상태가 바뀌었을 때(음악이 있으면 음악과 함께, 없으면 보이스만 보인다).
    /// 통화 표시를 숨긴 동안 마이크나 헤드셋이 바뀌면 잠깐(voicePeekSeconds) 보였다가 다시 숨긴다.
    /// 대시보드가 열려 있으면 통화 카드에 상태가 보이므로 잠깐 보이지 않는다.
    func updateVoice(_ v: VoiceState) {
        let old = model.voice
        let peek = model.voiceHidden && !model.dashboard && old.connected && v.connected
            && (v.muted != old.muted || v.deafened != old.deafened)
        if !v.connected { voicePeekEnd?.cancel() }
        changeVoice {
            self.model.voice = v
            if peek { self.model.voicePeek = true } else if !v.connected { self.model.voicePeek = false }
        }
        if peek {
            log("통화 표시: 숨긴 동안 마이크나 헤드셋이 바뀌어 잠깐 보임")
            voicePeekEnd?.cancel()
            let end = DispatchWorkItem { [weak self] in self?.endVoicePeek() }
            voicePeekEnd = end
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.voicePeekSeconds, execute: end)
        }
    }

    /// 숨긴 통화 표시를 잠깐 보이는 시간(초)
    static let voicePeekSeconds: TimeInterval = 2

    /// 잠깐 보인 통화 표시를 다시 숨긴다
    func endVoicePeek() {
        voicePeekEnd?.cancel()
        voicePeekEnd = nil
        guard model.voicePeek else { return }
        changeVoice { self.model.voicePeek = false }
    }

    /// 노치와 아일랜드의 통화 표시를 숨기거나 다시 보인다(통화 카드의 눈 버튼)
    func setVoiceHidden(_ hidden: Bool) {
        guard hidden != model.voiceHidden else { return }
        voicePeekEnd?.cancel()
        changeVoice {
            self.model.voiceHidden = hidden
            self.model.voicePeek = false
        }
    }

    /// 통화 표시에 쓰는 값(통화 상태, 숨김, 잠깐 보임)을 바꾼다.
    /// 보일 표시가 바뀌면 전환으로, 그대로면 부드럽게 바꾼다.
    func changeVoice(_ change: @escaping () -> Void) {
        let saved = (model.voice, model.voiceHidden, model.voicePeek)
        change()
        let k = desiredInline()
        (model.voice, model.voiceHidden, model.voicePeek) = saved
        if k != model.inline {
            transition(to: k, update: change)
        } else {
            withAnimation(.easeInOut(duration: 0.2 * animScale)) { change() }
            scheduleRefresh()
        }
    }

    var frontIsBrowser: Bool { MusicSource.source(of: frontBundle() ?? "") == .web }
    /// 일시정지한 음악을 인라인에 남겨 두는 끝 시각: 설정(안 함, 1분, 5분, 계속)을 따르고,
    /// 웹 브라우저 재생은 설정과 상관없이 바로 내린다(2026-12-08 상우님 요청: 멈춘 영상이 남지 않게)
    var pausedUntil: Date {
        guard let since = pausedSince else { return .distantPast }
        // 웹 브라우저 재생은 일시정지 시간 설정과 상관없이, 웹 브라우저가 맨 앞에 있는 동안만 남기고 다른 앱으로 넘어가면 내린다
        // (2026-12-08 상우님 결정). 예전에는 멈추자마자 내렸는데, 유튜브는 재생바를 눌러 위치를 옮길 때마다 0.1~0.2초
        // "멈춤"을 알려서 그때마다 음악 표시가 접혔다 펼쳐지며 다음 곡으로 넘어가는 것처럼 보였다.
        // 웹 브라우저는 재생한 브라우저와 같지 않아도 된다(사파리 재생은 웹 엔진(WebKit) 이름으로 잡히기도 한다).
        if MusicSource.source(of: pausedBundle) == .web {
            return !webPauseLeft && frontIsBrowser ? .distantFuture : .distantPast
        }
        guard let keep = PauseKeep.current.seconds else { return .distantFuture }
        return since.addingTimeInterval(keep)
    }

    /// 웹 재생의 미리보기 가림이 바뀌면 지금 음악 표시를 다시 잰다(아일랜드 가운데 제목 폭)
    func setWebMask(_ mask: WebPreviewMask) {
        guard mask != model.webMask else { return }
        let k = model.inline
        if model.music.isWeb && (k == .music || k == .musicVoice) {
            transition(to: k) { self.model.webMask = mask }
        } else {
            model.webMask = mask
        }
    }

    func updateMusic(_ m: MusicState) {
        cardLeaveWork?.cancel(); cardLeaveWork = nil
        if m.hasTrack {
            if model.cardLeaving { withAnimation(cardFadeOut) { model.cardLeaving = false } }
        } else if model.dashboard, !model.emojiMode, model.music.hasTrack, !model.cardLeaving {
            // 열린 대시보드에서 음악이 없어지면(닫기 ×, 음악 앱 종료) 카드와 커버를 먼저 흐리고, 다 흐려지면 빈자리를 접는다.
            // 한꺼번에 하면 올라오는 알림 목록과 사라지는 커버가 겹쳐 보였다(2026-12-22).
            withAnimation(cardFadeOut) { model.cardLeaving = true }
            let work = DispatchWorkItem { [weak self] in self?.updateMusic(m) }
            cardLeaveWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + cardFadeSeconds * animScale, execute: work)
            return
        }
        if m.hasTrack && !m.playing {
            if pausedSince == nil { pausedSince = Date() }
            pausedBundle = m.bundle
            if MusicSource.source(of: m.bundle) == .web && !frontIsBrowser { webPauseLeft = true }
        } else {
            pausedSince = nil
            webPauseLeft = false
        }
        let trackChanged = m.title != model.music.title || m.bundle != model.music.bundle
        // 이전 곡 버튼을 누르고 곧 바뀐 곡은 커버를 아래로, 나머지(다음 곡, 저절로 넘어감)는 위로 민다
        if trackChanged { model.coverDirection = Date().timeIntervalSince(backPressedAt) < 3 ? -1 : 1 }
        if m.artwork !== model.music.artwork {
            // 색조 계산은 그림을 줄이고 픽셀을 훑어서 무겁다. 전환이 시작되는 순간 메인 스레드를 막지 않게 별도 스레드에서 하고,
            // 끝나면 그 사이 커버가 또 바뀌지 않았을 때만 색을 부드럽게 바꾼다.
            let art = m.artwork
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let tint = artworkTint(art)
                DispatchQueue.main.async {
                    guard let self, self.model.music.artwork === art else { return }
                    withAnimation(easeOutAnim(0.4)) { self.model.musicTint = tint }
                }
            }
        }
        // 다른 곡이 재생되기 시작하면(넘기기, 다음 곡 자동 재생, 음악 앱에서 다른 곡 고르기) 잠깐 곡 정보를 보인다.
        // 처음 켤 때(이전 곡 없음)나 일시정지 후 다시 재생(곡 그대로)은 해당하지 않는다.
        // 마지막으로 재생된 곡과 견준다: 음악 앱에서 곡을 고르면 새 제목이 "멈춤"으로 먼저 오고 곧 "재생"이 와서
        // (크롬 확인, 2026-12-06) 제목이 바뀌는 순간에는 재생 중이 아니기 때문이다. 예전에는 이때 곡 정보가 뜨지 않고
        // 노치 없는 화면의 가운데 제목이 바뀌며 이전 제목과 겹쳐 보였다.
        // 웹 재생(유튜브 영상 등)은 곡 정보를 띄우지 않는다(2026-12-10 상우님: 영상을 넘길 때마다 펼쳐지지 않게)
        let playingKey = m.bundle + "\u{1}" + m.title
        let startedNew = m.hasTrack && m.playing && !m.isWeb && !lastPlayingKey.isEmpty && playingKey != lastPlayingKey
        if m.hasTrack && m.playing { lastPlayingKey = playingKey }
        if startedNew {
            trackInfoUntil = Date().addingTimeInterval(trackInfoSeconds)
            measureTrack(m)
            log("곡 정보 표시: 양쪽 칸 \(trackWing)")
        }
        // 보일 인라인 종류가 바뀌면(예: 음악 → 곡 정보) 새 음악 정보도 그 전환 애니메이션 안에서 함께 넣는다.
        // 따로 넣으면 바뀐 부분이 애니메이션 없이 먼저 최종 상태로 그려질 수 있다.
        let next = desiredInline(music: m)
        // 열린 대시보드에서 음악 카드가 생기거나 없어지면(닫기 ×, 음악 앱 종료) 노치 줄 표시가 그대로여도 늘 움직임을 준다
        let cardMove: Animation? = model.dashboard && m.hasTrack != model.music.hasTrack ? cardAnim : nil
        if m.hasTrack { setCoverPaused(!m.playing, wait: m.isWeb || trackChanged) }
        if next != model.inline {
            transition(to: next, anim: cardMove) { self.model.music = m }
        } else if trackChanged && (next == .music || next == .trackInfo) {
            transition(to: next) { self.model.music = m }   // 같은 종류면 바꿔 끼우는 전환
        } else {
            if let cardMove { withAnimation(cardMove) { model.music = m } } else { model.music = m }
            scheduleRefresh()
        }
    }

    /// 음악 카드의 커버를 일시정지 모습(조금 작고 흐리게)으로 바꾸거나 되돌린다.
    /// wait: 웹은 재생 위치를 옮길 때 0.1~0.2초 "멈춤"을 알리고, 음악 앱은 새 곡을 "멈춤"으로 먼저 알리기도 해서,
    /// 그때는 0.25초 기다렸다 줄인다(그사이 다시 재생되면 커버가 움찔하지 않는다).
    func setCoverPaused(_ paused: Bool, wait: Bool) {
        guard paused != model.coverPaused else { return }
        let anim = Animation.spring(response: 0.38 * animScale, dampingFraction: 0.8)
        withAnimation(paused && wait ? anim.delay(0.25) : anim) { model.coverPaused = paused }
    }

    /// 곡 정보 인라인의 폭은 대시보드(확장 패널) 폭과 같게 둔다. 제목·가수가 그 폭에 안 들어가면 끝을 "…"로 줄인다.
    func measureTrack(_ m: MusicState) {
        trackWing = max((model.dashboardWidth - model.notch.width) / 2, model.musicWing)
        if model.form == .island {
            // 아일랜드: 대시보드 폭까지 늘 넓히지 않고 커버 + 제목 + 간격 + 가수 + 파형(통화 중이면 마이크, 헤드셋)만큼만
            // 글자 자리(trackTextLeading, trackTextTrailing)는 화면(NotchView.trackRooms)과 같은 값이다.
            // 아일랜드는 통화 중이어도 마이크·헤드셋이 사이드 캡슐에 있어 오른쪽은 파형이다.
            let size = model.inlineTextSize
            let total = model.trackTextLeading + textWidth(m.title, .systemFont(ofSize: size, weight: model.metrics.textNSWeight))
                + Island.trackGap + textWidth(m.artist, .systemFont(ofSize: size)) + model.trackTextTrailing
            // 제목과 가수가 짧아도 음악 캡슐(고정 폭)보다 좁아지지 않게 한다(곡 정보 → 음악으로 돌아갈 때 줄었다 늘지 않게)
            trackWing = islandWing(max(total, Island.musicWidth(height: model.notch.height)))
        }
    }
}
