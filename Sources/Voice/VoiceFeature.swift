// VoiceFeature.swift: 디스코드 통화 기능. 보이스 채널 상태를 노치에 보이고, 노치의 통화 버튼을 디스코드로 보낸다.

import Cocoa

final class VoiceFeature: Feature {
    private let notch: NotchHub
    let discordVoice = DiscordVoice()
    private var running = false

    init(notch: NotchHub) { self.notch = notch }

    func start() {
        discordVoice.onChange = { [weak self] in self?.notch.updateVoice($0) }
        applySettings()
    }

    /// 디스코드 보이스 감시를 설정에 맞게 켜고 끈다
    func applySettings() {
        let want = AppSettings.isOn("discord.voice") && !args.contains("--no-voice")
        guard want != running else { return }
        running = want
        if want { discordVoice.start() } else { discordVoice.stop() }
    }

    func handle(_ event: NotchEvent) -> Bool {
        guard case .voice(let action) = event else { return false }
        discordVoice.perform(action)
        return true
    }
}
