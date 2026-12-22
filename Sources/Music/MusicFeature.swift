// MusicFeature.swift: 음악 기능. 지금 재생 정보와 음악 앱 직접 읽기를 합쳐 노치에 보내고, 재생 조작, 셔플과 반복, 파형 소리 탭을 맡는다.

import Cocoa

/// 음악 카드의 닫기(×)로 숨긴 앱(2026-12-17 상우님). 다음 곡으로 넘어가거나 일시정지 후 다시 재생해도 다시 보이지 않는다.
/// 다시 보이는 때: 그 앱을 끌 때, 다른 앱이 재생을 시작할 때, NotchNoti를 다시 켤 때(기억하지 않는다).
struct MusicHide {
    var bundle: String?

    /// 노치에 보낼 음악(m)을 거른다. 숨긴 앱이면 비운 것을 돌려주고, 다른 앱이 재생 중이면 숨김을 풀고 그대로 돌려준다.
    mutating func filter(_ m: MusicState) -> MusicState {
        guard let b = bundle else { return m }
        if m.hasTrack && m.playing && m.bundle != b {
            bundle = nil
            log("음악: 다른 앱(\(m.bundle))이 재생해 닫기를 풂")
            return m
        }
        return m.bundle == b ? MusicState() : m
    }
}

/// 재생 막대로 옮긴 직후에 늦게 도착한 옛 위치를 거른다(2026-12-22 상우님 제보).
/// 스포티파이는 한 번 옮길 때마다 위치를 두 번 알린다(0.2초쯤 뒤와 1초쯤 뒤). 0.7~0.95초 간격으로 이곳저곳을 누르면
/// 앞에 누른 곳의 두 번째 알림이 새로 누른 뒤에 와서, 막대가 앞에 누른 곳으로 갔다가 돌아왔다.
struct SeekGuard {
    /// 옮긴 뒤 이만큼(초) 동안 누른 곳과 맞지 않는 위치를 무시한다. 지나면 마지막으로 받은 위치를 그대로 쓴다.
    static let window = 1.5
    /// 이만큼(초)까지는 맞는 위치로 본다(옮기라는 요청이 닿는 시간, 그사이 재생하거나 멈춘 시간)
    static let tolerance = 2.0
    private var target: (position: Double, at: Date, title: String, bundle: String)?
    /// 마지막으로 받은 위치를 무시했는지(기간이 끝나면 다시 맞춰야 한다)
    private(set) var held = false

    mutating func seeked(to position: Double, in m: MusicState, now: Date = Date()) {
        target = (position, now, m.title, m.bundle)
        held = false
    }

    mutating func filter(_ m: MusicState, now: Date = Date()) -> MusicState {
        held = false
        guard let t = target else { return m }
        let passed = now.timeIntervalSince(t.at)
        guard passed < Self.window, m.title == t.title, m.bundle == t.bundle else { target = nil; return m }
        let expected = t.position + (m.playing ? passed * max(m.rate, 0) : 0)
        guard abs(m.position(at: now) - expected) > Self.tolerance else { return m }
        held = true
        var fixed = m
        fixed.elapsed = m.duration > 0 ? min(expected, m.duration) : expected
        fixed.timestamp = now
        return fixed
    }
}

final class MusicFeature: Feature {
    private let notch: NotchHub
    let music = MusicMonitor()
    /// 웹 브라우저가 지금 재생 앱이 되어도 재생 중인 음악 앱(스포티파이, 음악)을 직접 읽어 우선해 보인다
    let scriptedMusic = ScriptedMusic()
    /// 노치에 보이는 음악이 직접 읽은 음악 앱이면 그 번들 ID(재생 조작을 그 앱으로 보낸다)
    private var scriptedShown: String?
    private var modesTimer: Timer?
    private var modesReading = false
    /// 셔플, 반복 버튼을 마지막으로 누른 때. 그 전에 시작한 읽기 결과는 버린다(누른 즉시 바꿔 둔 버튼이 잠깐 되돌아가지 않게).
    private var modesChangedAt = Date.distantPast
    let levelTap = AudioLevelTap()
    private var tapStopWork: DispatchWorkItem?
    private var lastTapMusic = MusicState()
    private var lastTapAttempt = Date.distantPast
    /// 파형용 소리가 계속 0으로 오기 시작한 때(시스템 오디오 녹음 권한 판단용)
    private var silentSince: Date?
    /// 마지막으로 받은, 설정에서 고른 음악 앱의 재생 정보
    private var lastMusicAppState: MusicState?
    /// 음악 카드의 닫기로 숨긴 앱
    private var hide = MusicHide()
    /// 재생 막대로 옮긴 직후의 옛 위치 거르기
    private var seekGuard = SeekGuard()
    private var seekSettle: DispatchWorkItem?

    init(notch: NotchHub) { self.notch = notch }

    func start() {
        applyWebMask()   // 웹 재생 미리보기 가림을 처음부터
        scriptedMusic.onChange = { [weak self] in
            guard let self else { return }
            self.musicChanged(self.lastRawMusic)
        }
        if !LaunchOptions.noMusic {
            // 커버가 없을 때 보일 앱 아이콘을 미리 불러 둔다(곡을 넘기는 순간 불러오면 화면이 잠깐 멈춘다)
            for src in MusicSource.allCases { for id in src.bundles { _ = appIcon(id) } }
            // 노치에는 설정에서 고른 음악 앱의 정보만 보낸다(musicForNotch 참고)
            music.onChange = { [weak self] m in self?.musicChanged(m) }
            // 음악 앱이 켜지면 직접 물어볼지 다시 정한다(지금 재생 정보가 비어 있어도 그 앱을 읽게, 2026-12-17)
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard let self,
                      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      let id = app.bundleIdentifier, ScriptedMusic.bundles.contains(id) else { return }
                self.musicChanged(self.lastRawMusic)
            }
            // 스포티파이가 완전히 꺼지면 일시정지 중이던 인라인도 바로 없앤다
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard let self,
                      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      let id = app.bundleIdentifier, MusicSource.source(of: id) != nil else { return }
                // 닫기로 숨긴 앱을 끄면 숨김을 푼다(다시 켜서 재생하면 보인다)
                if id == self.hide.bundle { self.hide.bundle = nil; log("음악: 닫아 둔 앱(\(id))이 꺼져 닫기를 풂") }
                guard id == self.lastMusicAppState?.bundle else { return }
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
                if !levels.live || (LaunchOptions.traceWave && Date().timeIntervalSince(levels.updated) < 0.1
                                    && Int(Date().timeIntervalSince1970 * 30) % 60 == 0) {
                    log("파형: 세기 " + values.map { String(format: "%.2f", $0) }.joined(separator: " "))
                }
                levels.updated = Date()
                levels.values = values
            }
            music.start()
        }
    }

    func applySettings() {
        applyWebMask()
        musicChanged(lastRawMusic)
    }

    /// 웹 재생의 미리보기 가림(설정 → 지금 재생 중 → 웹: 이름, 앨범 커버)
    private func applyWebMask() {
        notch.setWebMask(WebPreviewMask(hideTitle: AppSettings.string(.musicWebTitle, "show") == "hide",
                                        hideArt: AppSettings.string(.musicWebArt, "show") == "hide"))
    }

    func handle(_ event: NotchEvent) -> Bool {
        switch event {
        case .musicCommand(let c):
            // 노치에 직접 읽은 음악 앱을 보이는 중이면 조작도 그 앱으로 보낸다(지금 재생 앱인 웹 브라우저가 아니라)
            if let b = scriptedShown { scriptedMusic.send(c, to: b) } else { music.send(c) }
        case .musicSeek(let t):
            seekGuard.seeked(to: t, in: notch.model.music)
            // 기간이 끝날 때까지 맞는 위치가 오지 않았으면(옮기지 못함, 그사이 음악 앱에서 옮김) 실제 위치로 맞춘다
            seekSettle?.cancel()
            let settle = DispatchWorkItem { [weak self] in
                guard let self, self.seekGuard.held else { return }
                log("음악: 옮긴 위치로 바뀌지 않아 받은 위치로 맞춤")
                self.musicChanged(self.lastRawMusic)
            }
            seekSettle = settle
            DispatchQueue.main.asyncAfter(deadline: .now() + SeekGuard.window + 0.05, execute: settle)
            if let b = scriptedShown { scriptedMusic.seek(t, in: b) } else { music.seek(t) }
        case .musicClose:
            let b = notch.model.music.bundle
            guard !b.isEmpty else { return true }
            hide.bundle = b
            log("음악: 닫기(\(b)), 그 앱을 끄거나 다른 앱이 재생할 때까지 숨김")
            musicChanged(lastRawMusic)
        case .musicMode(let action):
            let bundle = notch.model.modes.bundle
            guard !bundle.isEmpty else { return true }
            modesChangedAt = Date()
            scriptedMusic.setMode(action, in: bundle)
        case .dashboard(let open):
            // 셔플, 반복: 대시보드가 열려 있는 동안만 1초마다 음악 앱에 묻는다(닫혀 있으면 버튼도 안 보이므로)
            modesTimer?.invalidate(); modesTimer = nil
            guard open else { return true }
            readModes()
            modesTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.readModes() }
        case .waveformVisible:
            guard !LaunchOptions.noMusic else { return true }
            updateLevelTap(lastTapMusic)
        default:
            return false
        }
        return true
    }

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
        guard !LaunchOptions.noWave else { return }
        lastTapMusic = m
        // 설정에서 음악 연동 파형을 끄면 소리를 받지 않는다(파형은 일정한 움직임으로 보인다)
        guard AppSettings.isOn(.musicLiveWave) else {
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
        // 음악 표시(음악 앱)와 웹 재생 표시는 따로 켜고 끈다(설정 → 지금 재생 중의 음악, 웹 탭)
        guard AppSettings.musicOn || MusicSource.web.isOn else {
            scriptedMusic.active = false
            scriptedShown = nil
            notch.updateMusic(MusicState())
            if levelTap.running { levelTap.stop() }
            return
        }
        // 음악 앱을 직접 물어보는 때(ScriptedMusic.shouldAsk): 지금 재생 앱이 웹 브라우저나 설정에서 뺀 앱일 때(2026-12-08 상우님
        // 요청: 웹 유튜브와 음악 앱이 함께 재생되면 음악 앱을 우선), 그리고 지금 재생 앱이 비어 있는데 음악 앱이 켜져 있을 때
        // (2026-12-17: 다른 Mac에서 Apple Music이 뜨지 않는다는 제보. macOS가 재생 정보를 주지 않아도 음악 앱에 직접 묻는다).
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        scriptedMusic.active = ScriptedMusic.shouldAsk(nowPlayingBundle: m.bundle, runningMusicApp: !running.isDisjoint(with: ScriptedMusic.bundles))
        var shown = m
        if let pick = ScriptedMusic.prefer(nowPlaying: m, scripted: [scriptedMusic.playing].compactMap { $0 }) {
            if scriptedShown != pick.bundle { log("음악: 웹 브라우저보다 음악 앱(\(pick.bundle))을 우선해 보임") }
            scriptedShown = pick.bundle
            shown = pick
        } else {
            scriptedShown = nil
        }
        let out = seekGuard.filter(hide.filter(musicForNotch(shown)))
        if seekGuard.held { log("음악: 옮긴 직후에 온 옛 위치라 무시함") }
        notch.updateMusic(out)
        updateLevelTap(out.hasTrack ? shown : MusicState())   // 닫아서 숨겼으면 파형용 소리도 받지 않는다
    }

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
}
