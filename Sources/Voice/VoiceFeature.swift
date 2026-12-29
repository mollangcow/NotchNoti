// VoiceFeature.swift: 디스코드 통화 기능. 보이스 채널 상태를 노치에 보이고, 노치의 통화 버튼을 디스코드로 보낸다.
// 통화 파형(VoiceWave.swift)에 쓸 소리 받기도 여기서 켜고 끈다: 상대 목소리는 디스코드 소리, 내 목소리는 마이크 입력.

import Cocoa
import CoreAudio

final class VoiceFeature: Feature {
    private let notch: NotchHub
    let discordVoice = DiscordVoice()
    private var running = false

    // 통화 파형
    /// 디스코드 소리(상대 목소리). 조용한 소리가 가득 찬 파형으로 펴지지 않게 기준에 바닥을 둔다
    /// (바닥값은 세기를 아는 신호로 잰 눈금으로 정했다: 목소리 RMS -30dBFS가 대역 값 약 -35dB).
    private let speakerTap = AudioLevelTap(options: .init(label: "통화 파형(상대)", emitsSilence: true, refFloor: -48))   // 번역 안 함: 로그 머리말
    /// 마이크(내 목소리). 방 소음(RMS -50dBFS 안팎)이 0 근처에 오게 바닥을 더 높게 둔다.
    private let micTap = AudioLevelTap(options: .init(label: "통화 파형(나)", emitsSilence: true, refFloor: -36))   // 번역 안 함: 로그 머리말
    private var voice = VoiceState()
    private var waveVisible = false
    /// 파형이 안 보이게 된 뒤 소리 받기를 끄기까지 기다리는 일(알림이 잠깐 가렸다 돌아올 때마다 껐다 켜지 않게)
    private var stopWork: DispatchWorkItem?
    /// 통화 중에 프로세스와 입력 장치가 바뀌었는지 다시 보는 타이머
    private var watch: Timer?
    /// 소리 받기를 시작하지 못했으면 이때까지 다시 시도하지 않는다(5초에 한 번만)
    private var speakerRetryAfter = Date.distantPast
    private var micRetryAfter = Date.distantPast
    /// 마이크 권한을 이미 물었는지(한 번만 묻는다)
    private var askedMic = false

    init(notch: NotchHub) { self.notch = notch }

    func start() {
        discordVoice.onChange = { [weak self] v in
            guard let self else { return }
            self.voice = v
            self.notch.updateVoice(v)
            self.updateWave()
        }
        let levels = notch.model.voiceLevels
        speakerTap.onLevels = { values in
            levels.speaker = values; levels.speakerUpdated = Date()
            // 소리가 실제로 들어왔으면 시스템 오디오 녹음 권한이 있는 것이다(설정의 권한 표시). 통화는 무음이 정상이라 반대로는 판단하지 않는다.
            if (values.max() ?? 0) > 0.02, !AppSettings.shared.heardAudio { AppSettings.shared.heardAudio = true }
        }
        micTap.onLevels = { values in levels.mic = values; levels.micUpdated = Date() }
        applySettings()
    }

    /// 디스코드 보이스 감시를 설정에 맞게 켜고 끈다
    func applySettings() {
        let want = AppSettings.isOn(.discordVoice) && !LaunchOptions.noVoice
        if want != running {
            running = want
            if want { discordVoice.start() } else { discordVoice.stop(); voice = VoiceState() }
        }
        updateWave()
    }

    func handle(_ event: NotchEvent) -> Bool {
        switch event {
        case .voice(let action):
            discordVoice.perform(action)
        case .voiceWaveVisible(let v):
            waveVisible = v
            updateWave()
        default:
            return false
        }
        return true
    }

    func stop() {
        stopWork?.cancel(); stopWork = nil
        watch?.invalidate(); watch = nil
        stopTaps()
    }

    // MARK: 통화 파형용 소리 받기

    private var waveRule: VoiceWaveRule {
        VoiceWaveRule(enabled: running && voiceWaveOn, visible: waveVisible, voice: voice,
                      micAllowed: MicPermission.granted == true)
    }

    private func stopTaps() {
        if speakerTap.running { speakerTap.stop() }
        if micTap.running { micTap.stop() }
        notch.model.voiceLevels.clearSpeaker()
        notch.model.voiceLevels.clearMic()
    }

    private func stopMic() {
        if micTap.running { micTap.stop() }
        notch.model.voiceLevels.clearMic()
    }

    /// 통화 상태, 파형이 보이는지, 설정이 바뀔 때마다 부른다. 통화 중에는 2초마다 다시 부른다(프로세스와 입력 장치가 바뀌었는지).
    private func updateWave() {
        let rule = waveRule
        // 통화가 아니거나 헤드셋 음소거, 설정 끔: 바로 모두 끈다
        guard rule.active else {
            stopWork?.cancel(); stopWork = nil
            watch?.invalidate(); watch = nil
            stopTaps()
            return
        }
        if watch == nil {
            watch = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.updateWave() }
        }
        // 파형이 안 보이면(알림, 알림 센터, 음악과 함께, 화면 잠금 등) 10초 뒤에 끈다
        guard rule.visible else {
            if (speakerTap.running || micTap.running) && stopWork == nil {
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.stopWork = nil
                    if !self.waveVisible {
                        log("통화 파형: 10초 동안 안 보여 소리 받기를 끕니다")
                        self.stopTaps()
                    }
                }
                stopWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
            }
            return
        }
        stopWork?.cancel(); stopWork = nil

        // 상대 목소리: 디스코드 프로세스의 소리. 못 찾으면 5초에 한 번만 다시 시도하고, 도우미 프로세스가 다시 떴으면 다시 건다.
        if speakerTap.running && speakerTap.targetChanged() {
            log("통화 파형: 디스코드 오디오 프로세스가 바뀌어 다시 겁니다")
            speakerTap.stop()
        }
        if !speakerTap.running, Date() > speakerRetryAfter,
           !speakerTap.start(name: "디스코드", matching: DiscordAudio.matches) {   // 번역 안 함: 로그에 쓰는 이름
            speakerRetryAfter = Date().addingTimeInterval(5)
        }

        // 내 목소리: 권한을 아직 묻지 않았으면 한 번 묻는다(통화 파형이 처음 보일 때)
        if !voice.muted, MicPermission.granted == nil, !askedMic {
            askedMic = true
            MicPermission.request { [weak self] _ in self?.updateWave() }
        }
        guard rule.mic else { stopMic(); return }
        // 디스코드가 마이크를 놓았으면(통화가 끝남) 우리도 바로 놓는다. 블루투스 이어폰이 통화 음질에 머물지 않게.
        guard let device = DiscordAudio.inputDevice() else { stopMic(); return }
        if micTap.running && micTap.inputDevice != device {
            log("통화 파형: 디스코드의 입력 장치가 바뀌어 다시 겁니다")
            micTap.stop()
        }
        if !micTap.running, Date() > micRetryAfter, !micTap.start(inputDevice: device) {
            micRetryAfter = Date().addingTimeInterval(5)
        }
    }
}
