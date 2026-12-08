// NotchNoti: 카카오톡과 디스코드의 macOS 알림을 노치 위치의 창에 띄운다.
//
// 기본 방식(배너 읽기): 두 앱의 배너를 켜 둔 채 손쉬운 사용 API로 배너를 읽는다. 읽자마자 배너가 든
//   알림 센터 창을 화면 밖으로 옮겨 가리고 '닫기' 동작으로 끝낸다. 손쉬운 사용 권한이 필요하다.
// --db 방식(알림 기록): 두 앱의 배너를 끄고(알림 센터에는 남김), macOS 알림 센터 기록
//   (~/Library/Group Containers/group.com.apple.usernoted/db2/db)에 새로 들어오는 알림을 읽는다.
//   전체 디스크 접근 권한이 필요하다. macOS가 기록을 약 5초 늦게 써서 노치에도 그만큼 늦게 뜬다.
//
// 실행 옵션
//   --db                  알림 기록 방식으로 실행한다.
//   --trace-db            (알림 기록 방식) 기록 파일이 바뀐 시각을 로그에 남긴다.
//   --dismiss-method <방법> (배너 읽기 방식, 진단) 닫는 방법 하나만 시험한다. none, close, close-late, cancel, move-window
//   --target-bundle <ID>  테스트용 대상 앱을 번들 ID로 추가한다(알림 기록 방식). 예: com.apple.ScriptEditor2
//   --target <앱 이름>    테스트용 대상 앱을 배너의 앱 이름으로 추가한다(배너 읽기 방식).
//   --probe-db            알림 기록의 구조를 로그에 적고 끝낸다(내용은 적지 않음).
//   --demo                권한 없이 가짜 알림 두 개로 노치 화면만 확인한다.
//   --snap <폴더>         데모에서 인라인 모습과 마우스를 올려 펼친 모습을 PNG로 저장한다.
//   --no-dismiss          (배너 읽기 방식) 원래 배너를 숨기지 않는다(비교용).
//   --close-banner        (배너 읽기 방식) 원래 배너에 '닫기'도 보낸다. 빨리 사라지지만 알림 센터에서도 지워진다.
//   --log <경로>          로그 파일 위치. 기본값 ~/Library/Logs/NotchNoti/notchnoti.log
// 진단, 확인용 옵션(--probe-*, --settings-snap 등)은 Diagnostics.swift, 데모(--demo, --frames-*)는 Demo.swift에 있다.

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

// MARK: - 실행

final class AppDelegate: NSObject, NSApplicationDelegate {
    let notch = NotchHub()   // 화면마다 노치를 두고 내용을 함께 보낸다(Screens.swift)
    let watcher = BannerWatcher()
    let records = RecordWatcher()
    let learner = AvatarLearner()
    let music = MusicMonitor()
    /// 웹 브라우저가 지금 재생 앱이 되어도 재생 중인 음악 앱(스포티파이, 음악)을 직접 읽어 우선해 보인다
    let scriptedMusic = ScriptedMusic()
    /// 노치에 보이는 음악이 직접 읽은 음악 앱이면 그 번들 ID(재생 조작을 그 앱으로 보낸다)
    private var scriptedShown: String?
    private var modesTimer: Timer?
    private var modesReading = false
    /// 셔플, 반복 버튼을 마지막으로 누른 때. 그 전에 시작한 읽기 결과는 버린다(누른 즉시 바꿔 둔 버튼이 잠깐 되돌아가지 않게).
    private var modesChangedAt = Date.distantPast
    let keys = MediaKeyTap()
    let inputWatcher = InputSourceWatcher()
    let focusWatcher = FocusWatcher()
    let settingsController = SettingsController()
    let discordVoice = DiscordVoice()
    private var discordVoiceRunning = false
    let focusHUDHider = FocusHUDHider()
    private var termSource: DispatchSourceSignal?
    let centerList = NotificationCenterList()
    let levelTap = AudioLevelTap()
    private var tapStopWork: DispatchWorkItem?
    private var lastTapMusic = MusicState()
    private var lastTapAttempt = Date.distantPast
    /// 파형용 소리가 계속 0으로 오기 시작한 때(시스템 오디오 녹음 권한 판단용)
    private var silentSince: Date?
    /// 마지막으로 받은, 설정에서 고른 음악 앱의 재생 정보
    private var lastMusicAppState: MusicState?

    private func musicAppRunning(_ bundle: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty
    }

    /// 노치에 보낼 음악 정보를 고른다.
    /// 스포티파이면 그대로. 다른 앱이 "지금 재생 중"이 되면(예: 스포티파이 일시정지 중 Chrome 영상),
    /// 스포티파이가 켜져 있는 동안은 마지막 스포티파이 곡을 일시정지 상태로 계속 보인다. 스포티파이가 꺼지면 비운다.
    private func musicForNotch(_ m: MusicState) -> MusicState {
        if MusicSource.accepts(m.bundle) {
            lastMusicAppState = m
            return m
        }
        // 설정에서 그 앱을 끄면 일시정지 상태로 남겨 둔 표시도 바로 지운다
        guard var last = lastMusicAppState, MusicSource.accepts(last.bundle), musicAppRunning(last.bundle) else {
            lastMusicAppState = nil
            return MusicState()
        }
        if last.playing {
            last.elapsed = last.position(at: Date())
            last.timestamp = Date()
            last.playing = false
            last.rate = 0
            lastMusicAppState = last
        }
        return last
    }

    /// 스포티파이가 재생 중이고 파형이 보이면 소리 탭을 켜고(실패하면 5초에 한 번만 다시 시도), 재생이 멈추면 바로 끈다.
    /// 재생 중이지만 파형이 안 보이면(알림·대시보드·화면 잠금 등) 10초 뒤에 끈다. 잠깐 가려졌다 돌아올 때마다
    /// 탭을 끄고 켜지 않으려는 것이다.
    private func updateLevelTap(_ m: MusicState) {
        guard !args.contains("--no-wave") else { return }
        lastTapMusic = m
        // 설정에서 음악 연동 파형을 끄면 소리를 받지 않는다(파형은 일정한 움직임으로 보인다)
        guard AppSettings.isOn("music.liveWave") else {
            tapStopWork?.cancel(); tapStopWork = nil
            if levelTap.running { levelTap.stop() }
            return
        }
        let playing = MusicSource.accepts(m.bundle) && m.playing
        if playing && notch.waveformVisible {
            tapStopWork?.cancel(); tapStopWork = nil
            guard !levelTap.running, Date().timeIntervalSince(lastTapAttempt) > 5 else { return }
            lastTapAttempt = Date()
            silentSince = nil   // 멈췄던 동안은 0이 이어진 시간에 넣지 않는다
            levelTap.start(bundlePrefix: m.bundle)
        } else if !playing {
            tapStopWork?.cancel(); tapStopWork = nil
            if levelTap.running { levelTap.stop() }
        } else if levelTap.running && tapStopWork == nil {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.tapStopWork = nil
                if !self.notch.waveformVisible && self.levelTap.running {
                    log("파형: 10초 동안 안 보여 소리 탭을 끕니다")
                    self.levelTap.stop()
                }
            }
            tapStopWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
        }
    }

    /// 마지막으로 받은 음악 정보(설정에서 음악을 다시 켜면 바로 보이게)
    private var lastRawMusic = MusicState()

    private func musicChanged(_ m: MusicState) {
        lastRawMusic = m
        guard AppSettings.musicOn else {
            scriptedMusic.active = false
            scriptedShown = nil
            notch.updateMusic(MusicState())
            if levelTap.running { levelTap.stop() }
            return
        }
        // 지금 재생 앱이 웹 브라우저(또는 설정에서 뺀 앱)일 때만 음악 앱을 직접 물어본다(2026-12-08 상우님 요청:
        // 웹 유튜브와 음악 앱이 함께 재생되면 음악 앱을 우선). 아무것도 재생하지 않을 때는 묻지 않는다.
        let src = MusicSource.source(of: m.bundle)
        scriptedMusic.active = !m.bundle.isEmpty && (src == .web || !MusicSource.accepts(m.bundle))
        var shown = m
        if let pick = ScriptedMusic.prefer(nowPlaying: m, scripted: [scriptedMusic.playing].compactMap { $0 }) {
            if scriptedShown != pick.bundle { log("음악: 웹 브라우저보다 음악 앱(\(pick.bundle))을 우선해 보임") }
            scriptedShown = pick.bundle
            shown = pick
        } else {
            scriptedShown = nil
        }
        notch.updateMusic(musicForNotch(shown))
        updateLevelTap(shown)
    }

    /// 설정이 바뀌면 바로 반영해야 하는 것들(나머지 기능은 쓸 때마다 설정을 읽는다)
    /// 디스코드 보이스 감시를 설정에 맞게 켜고 끈다
    /// 지금 노치에 보이는 음악 앱의 셔플, 반복 상태를 읽어 대시보드에 보낸다. 스포티파이, 음악 앱이 아니면 버튼을 숨긴다.
    private func readModes() {
        let bundle = notch.model.music.bundle
        guard AppSettings.musicOn, notch.model.music.hasTrack, ScriptedMusic.bundles.contains(bundle) else {
            notch.updateModes(PlaybackModes()); return
        }
        guard !modesReading else { return }
        modesReading = true
        let started = Date()
        scriptedMusic.readModes(bundle) { [weak self] m in
            guard let self else { return }
            self.modesReading = false
            if started < self.modesChangedAt { return }
            self.notch.updateModes(m)
        }
    }

    private func updateDiscordVoice() {
        let want = AppSettings.isOn("discord.voice") && !args.contains("--no-voice")
        guard want != discordVoiceRunning else { return }
        discordVoiceRunning = want
        if want { discordVoice.start() } else { discordVoice.stop() }
    }

    private func applySettings() {
        updateDiscordVoice()
        musicChanged(lastRawMusic)
        notch.refresh()     // 파형 모양 같은 화면 설정을 바로 다시 그린다
        notch.configure()   // 노치를 띄울 화면 설정
        notch.checkFullscreen()   // "전체 화면에서 숨기기"를 바꾸면 바로 반영
        if !AppSettings.emojiOn { notch.closeEmoji() }
    }

    // MARK: 노치가 알리는 일

    /// 노치가 알린 일(NotchActions.swift)을 처리한다. 노치 밖에 맡길 새 일은 NotchEvent에 넣고 여기서 처리한다.
    /// (데모와 진단 실행에서는 startExtras를 거치지 않아 연결되지 않는다)
    private func handle(_ event: NotchEvent) {
        switch event {
        case .musicCommand(let c):
            // 노치에 직접 읽은 음악 앱을 보이는 중이면 조작도 그 앱으로 보낸다(지금 재생 앱인 웹 브라우저가 아니라)
            if let b = scriptedShown { scriptedMusic.send(c, to: b) } else { music.send(c) }
        case .musicSeek(let t):
            if let b = scriptedShown { scriptedMusic.seek(t, in: b) } else { music.seek(t) }
        case .musicMode(let action):
            let bundle = notch.model.modes.bundle
            guard !bundle.isEmpty else { return }
            modesChangedAt = Date()
            scriptedMusic.setMode(action, in: bundle)
        case .dashboard(let open):
            // 셔플, 반복: 대시보드가 열려 있는 동안만 1초마다 음악 앱에 묻는다(닫혀 있으면 버튼도 안 보이므로)
            modesTimer?.invalidate(); modesTimer = nil
            guard open else { return }
            readModes()
            modesTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.readModes() }
        case .waveformVisible:
            guard !args.contains("--no-music") else { return }
            updateLevelTap(lastTapMusic)
        case .voice(let action):
            discordVoice.perform(action)   // 디스코드 보이스 채널: 노치 버튼으로 디스코드를 제어한다
        case .openSettings:
            settingsController.openSettings()
        case .voiceHidden:
            break   // 허브가 모든 화면에 적용한다(NotchHub.route)
        }
    }

    /// 음악 표시, 볼륨·밝기 HUD, 대시보드 알림 목록을 연결한다.
    private func startExtras() {
        notch.listProvider = { [weak self] in self?.centerList.items() }
        notch.onEvent = { [weak self] in self?.handle($0) }
        scriptedMusic.onChange = { [weak self] in
            guard let self else { return }
            self.musicChanged(self.lastRawMusic)
        }
        if !args.contains("--no-music") {
            // 커버가 없을 때 보일 앱 아이콘을 미리 불러 둔다(곡을 넘기는 순간 불러오면 화면이 잠깐 멈춘다)
            for src in MusicSource.allCases { for id in src.bundles { _ = appIcon(id) } }
            // 노치에는 설정에서 고른 음악 앱의 정보만 보낸다(musicForNotch 참고)
            music.onChange = { [weak self] m in self?.musicChanged(m) }
            // 스포티파이가 완전히 꺼지면 일시정지 중이던 인라인도 바로 없앤다
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard let self,
                      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      let id = app.bundleIdentifier, MusicSource.source(of: id) != nil,
                      id == self.lastMusicAppState?.bundle else { return }
                log("음악: \(id) 종료됨, 음악 표시를 지웁니다")
                self.lastMusicAppState = nil
                self.notch.updateMusic(MusicState())
                if self.levelTap.running { self.levelTap.stop() }
            }
            levelTap.onLevels = { [weak self] values in
                guard let levels = self?.notch.model.audioLevels else { return }
                // 시스템 오디오 녹음 권한 판단: 소리가 오면 허용됨. 권한이 꺼져 있으면 macOS가 0만 보내므로,
                // 재생 중(탭은 재생 중에만 켜진다)인데 30초 넘게 계속 0이면 기억해 둔 "허용됨"을 잊는다.
                let peak = values.max() ?? 0
                if peak > 0.02 {
                    self?.silentSince = nil
                    if !AppSettings.shared.heardAudio { AppSettings.shared.heardAudio = true }
                } else if peak <= 0.0001 {
                    let since = self?.silentSince ?? Date()
                    self?.silentSince = since
                    if AppSettings.shared.heardAudio, Date().timeIntervalSince(since) > 30 { AppSettings.shared.heardAudio = false }
                }
                // 처음 받을 때, 그리고 --trace-wave면 2초마다 값을 남긴다
                if !levels.live || (args.contains("--trace-wave") && Date().timeIntervalSince(levels.updated) < 0.1
                                    && Int(Date().timeIntervalSince1970 * 30) % 60 == 0) {
                    log("파형: 세기 " + values.map { String(format: "%.2f", $0) }.joined(separator: " "))
                }
                levels.updated = Date()
                levels.values = values
            }
            music.start()
        }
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

    /// 끝날 때 숨겨 둔 시스템 집중 모드 HUD 창을 원래 자리로 돌려놓는다
    func applicationWillTerminate(_ notification: Notification) {
        focusHUDHider.restore()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 응용 프로그램 폴더 밖에서 처음 켰으면 옮길지 먼저 묻는다(옮기면 옮긴 앱을 다시 켜고 이 앱은 끝난다)
        if !demoMode, AppMover.offerMoveIfNeeded() { return }
        _ = AvatarStore.shared   // 시작할 때 기억해 둔 프로필 사진 목록을 읽고 잘못된 것을 정리한다
        if !demoMode {
            settingsController.start()   // 메뉴 막대 아이콘(설정…, 업데이트 확인…, 종료)
            // 디스코드 보이스 채널: 상태를 노치에 보인다(노치의 통화 버튼은 handle(_:)이 디스코드로 보낸다)
            discordVoice.onChange = { [weak self] in self?.notch.updateVoice($0) }
            updateDiscordVoice()
            if args.contains("--voice-cycle") { voiceCycleCheck() }
            UpdateChecker.shared.checkDailyInBackground()
            NotificationCenter.default.addObserver(forName: AppSettings.changed, object: nil, queue: .main) { [weak self] _ in
                self?.applySettings()
            }
            if args.contains("--open-settings") { settingsController.openSettings() }
            // 업데이트로 버전이 바뀐 뒤 처음 켜지면 설정 창(일반: 버전이 보이는 곳)을 연다(2026-12-07 상우님 요청).
            // 업데이트 기능이 다시 켤 때 따로 알리지 않고, 지난번 켠 버전과 비교한다. 그래서 이 기능이 없던 이전 버전의
            // 업데이트 기능으로 올라와도 열리고, 처음 설치해 켰을 때도 열린다(권한을 바로 볼 수 있다).
            // 개발용 빌드(NotchNoti(Dev))는 기록하지도 비교하지도 않는다(배포판과 설정을 같이 써서, 개발용이 버전을 먼저
            // 적어 두면 배포판 업데이트 뒤에 열리지 않게 된다).
            if Bundle.main.infoDictionary?["CFBundleName"] as? String == "NotchNoti" {
                let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
                let last = UserDefaults.standard.string(forKey: "app.lastVersion")
                if last != ver {
                    UserDefaults.standard.set(ver, forKey: "app.lastVersion")
                    log("버전 바뀜: \(last ?? "처음") → \(ver), 설정 창을 엶")
                    SettingsNav.shared.page = .general
                    settingsController.openSettings()
                }
            }
            // 확인용: --settings-snap <파일>이면 설정 창을 열어 찍고 끝낸다(Diagnostics.swift)
            if let path = optionValues("--settings-snap").first { snapSettings(to: path) }
        }
        log("NotchNoti 시작 (방식=\(axMode ? "배너 읽기" : "알림 기록"), demo=\(demoMode)). 로그: \(Log.shared.path)")
        logEnvironment()
        if runDiagnosticOption() { return }
        notch.start()
        if demoMode {
            runDemo()
            return
        }
        startExtras()
        if !axMode {
            records.onItem = { [weak self] item in self?.notch.show(item) }
            records.start()
            return
        }
        log("원래 배너 숨기기=\(dismissOriginal)")
        learner.start()
        watcher.onBanner = { [weak self] item, banner in
            // 확인용(--no-banner-read): 배너를 못 읽은 것처럼 해 예비 경로(알림 기록)를 시험한다
            if args.contains("--no-banner-read") { return }
            // 설정에서 이 앱의 알림을 끄면 원래 배너를 그대로 두고 노치에도 띄우지 않는다
            guard AppSettings.appEnabled(item.bundleID) else { return }
            // axQueue에서 불린다. 원래 배너는 여기서 바로 숨기고(접근성 작업), 노치 화면 갱신은 메인 스레드로 넘긴다.
            if let method = optionValues("--dismiss-method").first {
                DispatchQueue.main.async { trialDismiss(banner, method) }
            } else if dismissOriginal {
                dismissBanner(banner)
            }
            DispatchQueue.main.async { self?.noteBanner(item); self?.presentBanner(item) }
        }
        watcher.start()
        // 예비 경로: 배너를 못 읽은 알림도 알림 기록(전체 디스크 접근 필요)에서 받아 띄운다.
        // macOS 버전, 언어, 알림 스타일에 따라 배너 화면 구조가 달라 배너 읽기가 실패해도 알림이 빠지지 않게 한다.
        // 기록은 몇 초 늦게 들어오므로, 같은 알림을 배너로 이미 띄웠으면 건너뛴다.
        records.onItem = { [weak self] item in self?.recordArrived(item) }
        records.start()
        if args.contains("--open-nc-test") { openNCTest() }
    }

    // MARK: 알림 받은 기록(같은 알림 거르기)

    struct Delivery { let bundle: String; let title: String; let body: String; let at: Date }
    /// 배너로 띄운 최근 알림(기록 예비 경로에서 같은 알림을 거르는 데 쓴다. 메모리에만, 1분 지나면 버린다)
    private var recentBanners: [Delivery] = []

    private func noteBanner(_ item: NotiItem) {
        let now = Date()
        recentBanners.removeAll { now.timeIntervalSince($0.at) > 60 }
        recentBanners.append(Delivery(bundle: item.bundleID.lowercased(), title: item.title, body: item.body, at: now))
    }

    /// 알림 기록에 새 알림이 들어왔을 때(메인 스레드): 배너로 이미 띄운 알림이 아니면 띄운다
    private func recordArrived(_ item: NotiItem) {
        let key = item.bundleID.lowercased(), now = Date()
        recentBanners.removeAll { now.timeIntervalSince($0.at) > 60 }
        if recentBanners.contains(where: { $0.bundle == key && ($0.title == item.title || $0.body == item.body) }) { return }
        guard AppSettings.appEnabled(item.bundleID) else { return }
        // 집중 모드 중에는 시스템도 배너를 띄우지 않으므로 노치에도 띄우지 않는다
        if focusWatcher.isOn { log("기록 예비 경로: 집중 모드라 띄우지 않음"); return }
        log("기록 예비 경로: 배너로 받지 못한 알림을 기록에서 띄움(\(item.appName))")
        presentBanner(item)
    }

    /// 배너에서 읽은 알림을 노치에 띄운다(메인 스레드).
    private func presentBanner(_ item: NotiItem) {
        var item = item
        item.avatar = AvatarStore.shared.avatar(for: item)
        notch.show(item)
        // 사진을 못 찾았으면 0.5, 1.5, 3초 뒤에 다시 찾아 떠 있는 노치에 넣는다.
        guard item.avatar == nil else { return }
        for delay in [0.5, 1.5, 3.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard let img = AvatarStore.shared.lateAvatar(for: item, within: delay + 3) else { return }
                self.notch.setAvatar(img, itemID: item.id)   // 그 알림이 아직 떠 있는 노치에만 들어간다
            }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

