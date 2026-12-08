// OSDFeature.swift: 화면 표시(OSD) 기능. 볼륨, 밝기, 입력 소스, 집중 모드를 노치에 보이고, fn 키로 이모지 패널을 연다.

import Cocoa

final class OSDFeature: Feature {
    private let notch: NotchHub
    let keys = MediaKeyTap()
    let inputWatcher = InputSourceWatcher()
    let focusWatcher = FocusWatcher()
    let focusHUDHider = FocusHUDHider()
    private var termSource: DispatchSourceSignal?

    init(notch: NotchHub) { self.notch = notch }

    func start() {
        if !args.contains("--no-hud") {
            keys.onHUD = { [weak self] in self?.notch.showHUD($0) }
            keys.volumeEnabled = { AppSettings.isOn("osd.volume") }
            keys.brightnessEnabled = { AppSettings.isOn("osd.brightness") }
            // fn(🌐) 키를 혼자 눌렀다 떼면 노치에 이모지 패널을 연다(--no-emoji로 끈다)
            if !args.contains("--no-emoji") {
                keys.onFnTap = { [weak self] in self?.notch.toggleEmoji() }
                keys.emojiEnabled = { AppSettings.emojiOn }
                keys.isEmojiOpen = { [weak self] in self?.notch.emojiOpen ?? false }
                keys.onEmojiEscape = { [weak self] in self?.notch.closeEmoji() }
            }
            keys.start()
        }
        if !args.contains("--no-input-hud") {
            inputWatcher.onChange = { [weak self] in if AppSettings.isOn("osd.input") { self?.notch.showHUD($0) } }
            inputWatcher.start()
            if let s = inputWatcher.currentState() { notch.setInitialInput(s) }
        }
        if !args.contains("--no-focus-hud") {
            focusWatcher.onChange = { [weak self] in if AppSettings.isOn("osd.focus") { self?.notch.showHUD($0) } }
            if !args.contains("--keep-focus-hud") {
                focusWatcher.onToggle = { [weak self] in if AppSettings.isOn("osd.focus") { self?.focusHUDHider.toggled() } }
                // kill(SIGTERM)로 끝낼 때도 숨겨 둔 창을 돌려놓는다(이때는 applicationWillTerminate가 불리지 않는다)
                signal(SIGTERM, SIG_IGN)
                let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
                term.setEventHandler { [weak self] in
                    self?.focusHUDHider.restore()
                    exit(0)
                }
                term.resume()
                termSource = term
            }
            focusWatcher.start()
        }
    }

    func applySettings() {
        if !AppSettings.emojiOn { notch.closeEmoji() }
    }

    /// 끝날 때 숨겨 둔 시스템 집중 모드 HUD 창을 원래 자리로 돌려놓는다
    func stop() { focusHUDHider.restore() }
}
