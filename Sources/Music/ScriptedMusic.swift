// ScriptedMusic.swift: 음악 앱(스포티파이, 음악) 직접 읽기와 조작

import Cocoa
import CoreAudio
import AudioToolbox
import Accelerate
import Carbon
import ScriptingBridge

// MARK: - 음악 앱 직접 읽기(AppleScript)

/// 스크립팅 브리지(AppleScript)로 스포티파이와 음악 앱(Apple Music)의 재생 정보를 직접 읽고 조작한다(2026-12-08 상우님 요청).
/// macOS는 "지금 재생 중인 앱"을 하나만 알려 줘서(보통 마지막으로 재생을 시작한 앱), 웹 브라우저 영상이 함께 재생되면
/// 음악 앱 정보를 받지 못했다. 그래서 지금 재생 앱이 웹 브라우저(또는 설정에서 뺀 앱)일 때만 1초마다 켜져 있는 음악 앱을
/// 직접 물어보고, 재생 중이면 그 앱을 노치에 띄우고 조작한다(active).
/// 처음 물어볼 때 macOS가 앱마다 "NotchNoti가 …을(를) 제어하려고 합니다" 권한을 묻는다. 거부한 앱은 이번 실행 동안 묻지 않는다.
/// 꺼져 있는 앱에는 묻지 않는다(묻는 순간 앱이 켜지므로). 지금 재생 앱이 비어 있는데 음악 앱이 켜져 있을 때도 묻는다
/// (2026-12-17: macOS가 Apple Music 재생 정보를 주지 않는 경우를 막는다).
final class ScriptedMusic {
    static let bundles = ["com.spotify.client", "com.apple.Music"]
    var onChange: () -> Void = {}
    /// 번들 ID별 마지막으로 읽은 상태(메인 스레드에서 읽고 쓴다)
    private(set) var states: [String: MusicState] = [:]
    private var denied = Set<String>()
    private let queue = DispatchQueue(label: "notchnoti.scripted")
    private var timer: Timer?
    private var busy = false
    /// 앨범 커버(곡별, queue에서만 다룬다)
    private var artCache: [String: NSImage] = [:]

    var active = false {
        didSet {
            guard active != oldValue else { return }
            if active {
                poll()
                timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
            } else {
                timer?.invalidate(); timer = nil
                if !states.isEmpty { states = [:]; onChange() }
            }
        }
    }

    /// 지금 재생 중인 음악 앱 상태(여럿이면 스포티파이 먼저)
    var playing: MusicState? { Self.bundles.compactMap { states[$0] }.first { $0.playing && $0.hasTrack } }

    /// 음악 앱을 직접 물어볼지: 지금 재생 앱이 웹 브라우저나 설정에서 뺀 앱이면, 또는 지금 재생 앱이 비어 있는데 음악 앱이 켜져 있으면
    static func shouldAsk(nowPlayingBundle b: String, runningMusicApp: Bool) -> Bool {
        if b.isEmpty { return runningMusicApp }
        return MusicSource.source(of: b) == .web || !MusicSource.accepts(b)
    }

    /// 노치의 지금 재생 정보(nowPlaying) 대신 음악 앱을 보일지: 음악 앱이 재생 중이면 그 앱, 아니면 nil(지금 재생 정보 그대로)
    static func prefer(nowPlaying: MusicState, scripted: [MusicState]) -> MusicState? {
        if let src = MusicSource.source(of: nowPlaying.bundle), src != .web, MusicSource.accepts(nowPlaying.bundle) { return nil }
        return scripted.first { $0.playing && $0.hasTrack }
    }

    /// 켜져 있는지. 모든 앱의 정보를 읽으면 오래 걸려(1초마다 약 50ms씩 메인 스레드가 멈췄다, 2027-01-02) 그 앱만 찾는다.
    static func isRunning(_ bundle: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty
    }

    private func poll() {
        guard !busy else { return }
        let asked = Self.bundles.filter { MusicSource.accepts($0) && !denied.contains($0) }
        busy = true
        queue.async { [weak self] in
            guard let self else { return }
            var out: [String: MusicState] = [:]
            var newlyDenied: [String] = []
            for b in asked where Self.isRunning(b) {
                switch self.read(b) {
                case .ok(let s): out[b] = s
                case .denied: newlyDenied.append(b)
                case .fail: break
                }
            }
            DispatchQueue.main.async {
                self.busy = false
                for b in newlyDenied where !self.denied.contains(b) {
                    self.denied.insert(b)
                    log("음악 앱 직접 읽기: \(b) 제어 권한이 없어 이번 실행 동안 묻지 않음")
                }
                guard self.active else { return }
                // 위치는 시간이 지나며 저절로 늘어나므로, 곡·상태가 같고 위치 차이가 1.5초 안이면 바뀐 것으로 보지 않는다
                let same = out.count == self.states.count && out.allSatisfy { b, n in
                    guard let o = self.states[b] else { return false }
                    return o.title == n.title && o.artist == n.artist && o.playing == n.playing && o.duration == n.duration
                        && (o.artwork != nil) == (n.artwork != nil) && abs(o.position(at: Date()) - n.position(at: Date())) < 1.5
                }
                if !same { self.states = out; self.onChange() }
            }
        }
    }

    private enum ReadResult { case ok(MusicState), denied, fail }

    /// 스크립팅 브리지의 오류(권한 거부 -1743 등)를 받아 둔다
    private final class ErrorCatcher: NSObject, SBApplicationDelegate {
        var code = 0
        func eventDidFail(_ event: UnsafePointer<AppleEvent>, withError error: Error) -> Any? {
            code = (error as NSError).code
            return nil
        }
    }

    /// queue에서 부른다. 곡 이름 등은 기록에 남기지 않는다.
    private func read(_ bundle: String) -> ReadResult {
        guard let app = SBApplication(bundleIdentifier: bundle), app.isRunning else { return .fail }
        let catcher = ErrorCatcher()
        app.delegate = catcher
        app.timeout = 120   // 2초(단위 1/60초)
        let stateCode = (app.value(forKey: "playerState") as? NSNumber)?.uint32Value
        if catcher.code == -1743 || catcher.code == errAEEventNotPermitted { return .denied }
        guard let stateCode, let track = app.value(forKey: "currentTrack") as? SBObject else { return .fail }
        var s = MusicState()
        s.bundle = bundle
        s.title = track.value(forKey: "name") as? String ?? ""
        s.artist = track.value(forKey: "artist") as? String ?? ""
        s.album = track.value(forKey: "album") as? String ?? ""
        let rawDuration = (track.value(forKey: "duration") as? NSNumber)?.doubleValue ?? 0
        s.duration = bundle == "com.spotify.client" ? rawDuration / 1000 : rawDuration   // 스포티파이는 밀리초
        s.playing = stateCode == 0x6b50_5350   // 'kPSP' 재생 중
        s.rate = s.playing ? 1 : 0
        s.elapsed = (app.value(forKey: "playerPosition") as? NSNumber)?.doubleValue ?? 0
        s.timestamp = Date()
        guard s.hasTrack else { return .ok(s) }
        let key = "\(bundle)|\(s.title)|\(s.album)"
        if let art = artCache[key] {
            s.artwork = art
        } else if let art = artwork(app, track, bundle) {
            if artCache.count > 20 { artCache.removeAll() }
            artCache[key] = art
            s.artwork = art
        }
        return .ok(s)
    }

    /// 앨범 커버: 음악 앱은 그림을 바로 주고, 스포티파이는 커버 주소를 줘서 내려받는다
    private func artwork(_ app: SBApplication, _ track: SBObject, _ bundle: String) -> NSImage? {
        if bundle == "com.spotify.client" {
            guard let s = track.value(forKey: "artworkUrl") as? String, let url = URL(string: s), url.scheme == "https" else { return nil }
            var image: NSImage?
            let done = DispatchSemaphore(value: 0)
            let task = URLSession.shared.dataTask(with: url) { data, _, _ in
                image = data.flatMap { NSImage(data: $0) }
                done.signal()
            }
            task.resume()
            _ = done.wait(timeout: .now() + 3)
            return image
        }
        guard let first = (track.value(forKey: "artworks") as? SBElementArray)?.firstObject as? SBObject else { return nil }
        if let data = first.value(forKey: "rawData") as? Data { return NSImage(data: data) }
        return first.value(forKey: "data") as? NSImage
    }

    /// 재생 조작. 번호는 MusicMonitor.send와 같다(2 재생/일시정지, 4 다음, 5 이전)
    func send(_ command: Int, to bundle: String) {
        queue.async { [weak self] in
            guard let app = SBApplication(bundleIdentifier: bundle), app.isRunning else { return }
            switch command {
            case 2: app.perform(Selector(("playpause")))
            case 4: app.perform(Selector(("nextTrack")))
            case 5: app.perform(Selector(("previousTrack")))
            default: break
            }
            log("음악 앱 직접 조작: \(bundle) 명령 \(command)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.poll() }
        }
    }

    func seek(_ seconds: Double, in bundle: String) {
        queue.async { [weak self] in
            guard let app = SBApplication(bundleIdentifier: bundle), app.isRunning else { return }
            app.setValue(max(0, seconds), forKey: "playerPosition")
            log("음악 앱 직접 조작: \(bundle) 재생 위치 \(Int(seconds))초")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.poll() }
        }
    }

    // MARK: 셔플, 반복

    /// 음악 앱(Apple Music)의 반복 값('kRpO' 끔, 'kAll' 전체, 'kRp1' 한 곡)
    private static let musicRepeatCodes: [(PlaybackModes.Repeat, UInt32)] = [(.off, 0x6b52_704f), (.all, 0x6b41_6c6c), (.one, 0x6b52_7031)]

    /// 셔플, 반복 상태를 읽어 메인 스레드로 넘긴다. 꺼져 있는 앱, 권한을 거부한 앱은 묻지 않는다(묻는 순간 앱이 켜지므로).
    /// 처음 물을 때 macOS가 "NotchNoti가 …을(를) 제어하려고 합니다" 권한을 묻는다(음악 앱 직접 읽기와 같은 권한).
    func readModes(_ bundle: String, done: @escaping (PlaybackModes) -> Void) {
        guard Self.bundles.contains(bundle), !denied.contains(bundle),
              NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first != nil else {
            done(PlaybackModes()); return
        }
        queue.async { [weak self] in
            var m = PlaybackModes()
            var refused = false
            if let app = SBApplication(bundleIdentifier: bundle), app.isRunning {
                let catcher = ErrorCatcher()
                app.delegate = catcher
                app.timeout = 120
                if bundle == "com.spotify.client" {
                    m.shuffle = (app.value(forKey: "shuffling") as? NSNumber)?.boolValue
                    m.repeatMode = (app.value(forKey: "repeating") as? NSNumber).map { $0.boolValue ? .all : .off }
                } else {
                    m.shuffle = (app.value(forKey: "shuffleEnabled") as? NSNumber)?.boolValue
                    let code = (app.value(forKey: "songRepeat") as? NSNumber)?.uint32Value
                    m.repeatMode = Self.musicRepeatCodes.first { $0.1 == code }?.0
                }
                refused = catcher.code == -1743 || catcher.code == errAEEventNotPermitted
                if m.shuffle != nil || m.repeatMode != nil { m.bundle = bundle }
            }
            DispatchQueue.main.async {
                if refused, let self, !self.denied.contains(bundle) {
                    self.denied.insert(bundle)
                    log("음악 앱 셔플, 반복 읽기: \(bundle) 제어 권한이 없어 이번 실행 동안 묻지 않음(버튼 숨김)")
                }
                done(refused ? PlaybackModes() : m)
            }
        }
    }

    /// 셔플이나 반복을 바꾼다
    func setMode(_ action: MusicModeAction, in bundle: String) {
        queue.async {
            guard let app = SBApplication(bundleIdentifier: bundle), app.isRunning else { return }
            let spotify = bundle == "com.spotify.client"
            switch action {
            case .shuffle(let on):
                app.setValue(on, forKey: spotify ? "shuffling" : "shuffleEnabled")
            case .repeatMode(let r):
                if spotify {
                    app.setValue(r != .off, forKey: "repeating")
                } else if let code = Self.musicRepeatCodes.first(where: { $0.0 == r })?.1 {
                    app.setValue(NSNumber(value: code), forKey: "songRepeat")
                }
            }
            log("음악 앱 직접 조작: \(bundle) \(action)")
        }
    }
}
