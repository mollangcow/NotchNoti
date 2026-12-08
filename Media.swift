// Media.swift: 지금 재생 중인 음악 정보, 볼륨·밝기 조절과 HUD 표시용 키 가로채기.

import Cocoa
import CoreAudio
import AudioToolbox
import Accelerate
import Carbon
import ScriptingBridge

// MARK: - 음악

struct MusicState: Equatable {
    var title = ""
    var artist = ""
    var album = ""
    var playing = false
    var duration: Double = 0
    var elapsed: Double = 0
    var rate: Double = 0
    var timestamp = Date()
    var bundle = ""
    var artwork: NSImage?

    var hasTrack: Bool { !title.isEmpty }

    /// now 시점의 재생 위치(초)
    func position(at now: Date) -> Double {
        guard playing else { return elapsed }
        let p = elapsed + now.timeIntervalSince(timestamp) * max(rate, 0)
        return duration > 0 ? min(p, duration) : p
    }
}

/// 셔플과 반복 상태(2026-12-08 상우님 요청: 대시보드 음악 카드의 제어 버튼 아래 오른쪽 버튼).
/// macOS의 지금 재생 정보에는 이 상태가 없어(스포티파이 확인) 스포티파이와 음악 앱에 AppleScript로 직접 묻는다.
/// 알 수 없으면(웹 브라우저, 다른 앱, 제어 권한 거부) nil이고 버튼을 숨긴다.
struct PlaybackModes: Equatable {
    enum Repeat: Equatable { case off, all, one }
    /// 이 상태를 읽은 앱(지금 보이는 음악과 같은 앱일 때만 버튼을 보인다)
    var bundle = ""
    var shuffle: Bool?
    var repeatMode: Repeat?
    var known: Bool { !bundle.isEmpty && (shuffle != nil || repeatMode != nil) }

    /// 반복 버튼을 눌렀을 때 다음 상태. 음악 앱은 끔 → 전체 → 한 곡 → 끔(앱의 반복 버튼과 같은 순서),
    /// 스포티파이는 끔 ↔ 켬 두 단계(2026-12-08 상우님 결정). 스포티파이는 AppleScript로 켬과 끔만 바꾸고 읽을 수 있고
    /// (「한 곡」도 「켬」으로 보인다), 한 곡으로 바꾸는 "재생하기 → 반복하기" 메뉴는 스포티파이가 맨 앞 앱일 때만 눌린다.
    /// 창 속 반복 버튼은 스포티파이(CEF)가 손쉬운 사용에 내놓지 않아 누를 수 없었다(v1.10에서 메뉴로 하다 한 곡에서 멈췄다).
    static func nextRepeat(_ r: Repeat, bundle: String) -> Repeat {
        guard bundle == "com.apple.Music" else { return r == .off ? .all : .off }
        switch r {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

/// 셔플, 반복 버튼을 눌렀을 때 바꿀 값
enum MusicModeAction { case shuffle(Bool), repeatMode(PlaybackModes.Repeat) }

/// /usr/bin/perl에 MediaHelper.dylib을 불러들여(media-helper.pl) 지금 재생 정보를 JSON 줄로 받는다.
/// macOS 15.4부터 일반 앱은 MediaRemote의 재생 정보를 읽을 수 없어서 Apple이 서명한 perl을 거친다.
final class MusicMonitor {
    var onChange: (MusicState) -> Void = { _ in }
    private(set) var state = MusicState()
    private var process: Process?
    private var stdinPipe: Pipe?
    private var buffer = Data()
    private var restarts = 0

    private var helperPaths: (dylib: String, script: String)? {
        guard let res = Bundle.main.resourcePath else { return nil }
        let d = res + "/MediaHelper.dylib", s = res + "/media-helper.pl"
        let fm = FileManager.default
        return fm.fileExists(atPath: d) && fm.fileExists(atPath: s) ? (d, s) : nil
    }

    func start() {
        guard let p = helperPaths else {
            log("음악: 앱 안에 도우미 파일이 없습니다. build.sh로 빌드한 앱으로 실행해 주세요.")
            return
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        proc.arguments = [p.script, p.dylib]
        let out = Pipe(), inp = Pipe()
        proc.standardOutput = out
        proc.standardInput = inp      // NotchNoti가 끝나면 닫혀서 도우미도 같이 끝난다
        proc.standardError = FileHandle.nullDevice
        // 줄 나누기, JSON 해석, 커버 그림 풀기는 받는 스레드에서 하고, 결과만 메인 스레드로 넘긴다
        // (커버 그림을 처음 그릴 때 압축을 풀면 그 순간 애니메이션이 멈춘다).
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            self?.consume(d)
        }
        proc.terminationHandler = { [weak self] pr in
            DispatchQueue.main.async {
                log("음악: 도우미가 끝났습니다(코드 \(pr.terminationStatus))")
                guard let self, self.restarts < 5 else { return }
                self.restarts += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.start() }
            }
        }
        do {
            try proc.run()
            process = proc
            stdinPipe = inp
            log("음악: 도우미 시작(pid \(proc.processIdentifier))")
        } catch {
            log("음악: 도우미 시작 실패 \(error)")
        }
    }

    /// 받는 스레드에서 불린다(buffer는 이 스레드에서만 다룬다).
    private func consume(_ d: Data) {
        guard !d.isEmpty else { return }
        buffer.append(d)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            let art = (obj["artwork"] as? String).flatMap { Data(base64Encoded: $0) }.flatMap(decodedImage)
            DispatchQueue.main.async { [weak self] in self?.apply(obj, artwork: art) }
        }
    }

    /// 그림 압축을 지금(받는 스레드에서) 풀어 둔 NSImage
    private func decodedImage(_ data: Data) -> NSImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return NSImage(data: data) }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    /// 지금 곡에서 받아들인 재생 위치와 그 기준 시각들(앱이 보낸 그대로, 곡이 바뀌면 비운다)
    private var rawHistory: [(elapsed: Double, timestamp: Date)] = []

    /// 같은 곡을 계속 재생하는 중인데, 재생 위치는 이 곡에서 전에 받은 값 그대로이고 기준 시각만 1초 넘게 늦게 온 정보인지.
    /// 재생 중이면 시간이 지난 만큼 위치도 늘어 있어야 하므로, 이런 정보는 예전 위치를 다시 보낸 것으로 본다.
    /// (일시정지 뒤 다시 재생할 때는 위치가 그대로인 게 맞으므로, 직전에도 재생 중이었을 때만 본다)
    static func isStaleRepublish(sameTrack: Bool, wasPlaying: Bool, playing: Bool,
                                 history: [(elapsed: Double, timestamp: Date)], elapsed: Double, timestamp: Date) -> Bool {
        guard sameTrack, wasPlaying, playing else { return false }
        return history.contains { abs(elapsed - $0.elapsed) < 0.05 && timestamp.timeIntervalSince($0.timestamp) > 1 }
    }

    /// 재생 정보의 위치는 "기준 시각(timestamp)에 elapsed초, 그 뒤로 rate 속도"라는 뜻이다. 멈춤 정보인데 속도가 남아 있고
    /// 기준 시각이 지난 것이면, 기준 시각부터 지금까지 재생된 만큼 더한 위치를 지금 기준으로 돌려준다.
    /// (2026-12-08 기록: 스포티파이는 멈추는 순간 "멈춤, 마지막으로 재생을 시작한 위치, 그때 시각, 속도 1"을 먼저 보내고
    /// 0.8초쯤 뒤에 실제 멈춘 위치를 보낸다. 위치를 그대로 쓰면 재생바가 마지막으로 재생을 시작한 자리로 갔다가 돌아왔다.)
    static func pausedPosition(elapsed: Double, rate: Double?, timestamp: Date, playing: Bool, duration: Double,
                               now: Date = Date()) -> (elapsed: Double, timestamp: Date) {
        guard !playing, let r = rate, r > 0, now.timeIntervalSince(timestamp) > 0.3 else { return (elapsed, timestamp) }
        let p = elapsed + now.timeIntervalSince(timestamp) * r
        return (duration > 0 ? min(p, duration) : p, now)
    }

    private func apply(_ o: [String: Any], artwork: NSImage?) {
        if let e = o["error"] as? String { log("음악: \(e)"); return }
        var s = state
        let prev = state
        let bundle = o["bundle"] as? String
        // 일시정지 때는 정보 일부(길이, 재생 위치 등)가 빠져서 오기도 한다. 같은 앱이면 빠진 값은 이전 값을 그대로 쓴다.
        // 재생 앱이 아예 없으면(bundle 없음) 정보를 비운다.
        let sameApp = bundle != nil && bundle == prev.bundle
        let title = o["title"] as? String ?? (sameApp ? prev.title : "")
        let album = o["album"] as? String ?? (sameApp ? prev.album : "")
        let trackChanged = title != prev.title || album != prev.album
        let keep = sameApp && !trackChanged
        s.title = title
        s.artist = o["artist"] as? String ?? (keep ? prev.artist : "")
        s.album = album
        s.playing = o["playing"] as? Bool ?? false
        s.duration = (o["duration"] as? NSNumber)?.doubleValue ?? (keep ? prev.duration : 0)
        if let el = (o["elapsed"] as? NSNumber)?.doubleValue {
            let ts = (o["timestamp"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) } ?? Date()
            if !keep { rawHistory = [] }
            if Self.isStaleRepublish(sameTrack: keep, wasPlaying: prev.playing, playing: s.playing,
                                     history: rawHistory, elapsed: el, timestamp: ts) {
                // 2026-12-08: 같은 곡을 재생하는 도중에 스포티파이가 예전 재생 위치(곡 처음 등)를 그대로 다시 보내면서
                // 기준 시각만 새로 붙이면, 재생바가 그 위치로 되돌아가 거꾸로 간 것처럼 보였다. 이런 정보는 위치만 무시한다.
                s.elapsed = prev.elapsed
                s.timestamp = prev.timestamp
                log("음악: 이 곡에서 전에 받은 위치(\(Int(el))초)를 기준 시각만 바꿔 다시 보낸 정보라 위치를 무시함")
            } else {
                let fixed = Self.pausedPosition(elapsed: el, rate: (o["rate"] as? NSNumber)?.doubleValue, timestamp: ts,
                                                playing: s.playing, duration: s.duration)
                if fixed.timestamp != ts {
                    log("음악: 멈춤 정보의 위치가 \(String(format: "%.1f", Date().timeIntervalSince(ts)))초 전 기준이라 지금 위치로 고침")
                }
                s.elapsed = fixed.elapsed
                s.timestamp = fixed.timestamp
                rawHistory.append((el, ts))
                if rawHistory.count > 20 { rawHistory.removeFirst() }
                // 같은 곡 재생 중에 위치가 크게 바뀌면 남긴다(사용자가 옮긴 것과 구별하려는 진단용, 곡 정보는 남기지 않는다)
                if keep, prev.playing, s.playing {
                    let jump = s.position(at: Date()) - prev.position(at: Date())
                    if abs(jump) > 3 { log("음악: 재생 위치가 \(Int(jump))초 바뀜(\(Int(el))초, 기준 시각 \(Int(Date().timeIntervalSince(ts)))초 전)") }
                }
            }
        } else if keep {
            s.elapsed = prev.position(at: Date())   // 마지막으로 알던 위치에서 이어서
            s.timestamp = Date()
        } else {
            s.elapsed = 0
            s.timestamp = Date()
        }
        s.rate = (o["rate"] as? NSNumber)?.doubleValue ?? (s.playing ? 1 : 0)
        s.bundle = bundle ?? ""
        if let artwork {
            s.artwork = artwork
        } else if trackChanged {
            s.artwork = nil
        }
        if s.title != state.title || s.playing != state.playing {
            // 곡 제목 자체는 남기지 않는다
            log("음악: \(s.playing ? "재생" : "멈춤") 앱=\(s.bundle) 제목 \(s.title.count)자 앨범 아트=\(s.artwork != nil)")
        }
        state = s
        onChange(s)
    }

    /// 재생 조작. MRCommand 번호: 2 재생/일시정지, 4 다음, 5 이전
    func send(_ command: Int) {
        runHelper(["NN_MEDIA_MODE": "send", "NN_MEDIA_CMD": String(command)])
        log("음악: 조작 명령 \(command) 보냄")
    }

    /// 재생 위치를 seconds초로 옮긴다.
    func seek(_ seconds: Double) {
        runHelper(["NN_MEDIA_MODE": "seek", "NN_MEDIA_POS": String(format: "%.2f", max(0, seconds))])
        log("음악: 재생 위치 \(Int(seconds))초로 이동")
    }

    private func runHelper(_ env: [String: String]) {
        guard let p = helperPaths else { return }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        proc.arguments = [p.script, p.dylib]
        proc.environment = env
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try? proc.run()
    }
}

// MARK: - 음악 앱 직접 읽기(AppleScript)

/// 스크립팅 브리지(AppleScript)로 스포티파이와 음악 앱(Apple Music)의 재생 정보를 직접 읽고 조작한다(2026-12-08 상우님 요청).
/// macOS는 "지금 재생 중인 앱"을 하나만 알려 줘서(보통 마지막으로 재생을 시작한 앱), 웹 브라우저 영상이 함께 재생되면
/// 음악 앱 정보를 받지 못했다. 그래서 지금 재생 앱이 웹 브라우저(또는 설정에서 뺀 앱)일 때만 1초마다 켜져 있는 음악 앱을
/// 직접 물어보고, 재생 중이면 그 앱을 노치에 띄우고 조작한다(active).
/// 처음 물어볼 때 macOS가 앱마다 "NotchNoti가 …을(를) 제어하려고 합니다" 권한을 묻는다. 거부한 앱은 이번 실행 동안 묻지 않는다.
/// 꺼져 있는 앱에는 묻지 않는다(묻는 순간 앱이 켜지므로).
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

    /// 노치의 지금 재생 정보(nowPlaying) 대신 음악 앱을 보일지: 음악 앱이 재생 중이면 그 앱, 아니면 nil(지금 재생 정보 그대로)
    static func prefer(nowPlaying: MusicState, scripted: [MusicState]) -> MusicState? {
        if let src = MusicSource.source(of: nowPlaying.bundle), src != .web, MusicSource.accepts(nowPlaying.bundle) { return nil }
        return scripted.first { $0.playing && $0.hasTrack }
    }

    private func poll() {
        guard !busy else { return }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let targets = Self.bundles.filter { MusicSource.accepts($0) && !denied.contains($0) && running.contains($0) }
        busy = true
        queue.async { [weak self] in
            guard let self else { return }
            var out: [String: MusicState] = [:]
            var newlyDenied: [String] = []
            for b in targets {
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

// MARK: - 볼륨·밝기

enum HUDKind: Equatable { case volume, brightness, input, focus }

struct HUDState: Equatable {
    var kind: HUDKind
    var level: Float
    var muted = false
    /// 입력 소스(input): 지금 입력 소스의 글자("한", "A", "あ")
    var glyph = ""
    /// 입력 소스(input): 칸으로 보일 글자들(켜 둔 입력 소스 순서). 비어 있으면 칸 대신 지금 글자와 이름(name)을 보인다.
    var options = ["한", "A"]
    /// 입력 소스(input): 칸으로 보이지 못할 때(다섯 개 이상, 같은 글자가 겹침) 지금 글자 옆에 쓸 입력 소스 이름
    var name = ""
    /// 집중 모드(focus): 켜졌는지와 그 모드의 SF Symbol 이름
    var focusOn = false
    var symbol = ""
}

// MARK: - 집중 모드(방해금지)

/// 집중 모드(방해금지, 수면 등)가 켜지고 꺼지는 것을 알린다. 표시만 하고 켜고 끄지는 않는다.
/// macOS가 집중 모드 상태를 적어 두는 파일(~/Library/DoNotDisturb/DB)을 1초마다 수정 시각으로 확인해, 바뀌었을 때만 읽는다.
/// - Assertions.json: 지금 켜져 있는 집중 모드 기록(비어 있으면 꺼짐)
/// - ModeConfigurations.json: 모드별 이름과 아이콘(SF Symbol)
/// 전체 디스크 접근 권한이 필요하다(알림 기록을 읽느라 이미 켜 둔 권한).
final class FocusWatcher {
    var onChange: (HUDState) -> Void = { _ in }
    /// 켜짐·꺼짐이 바뀐 순간(시스템 집중 모드 HUD를 숨기는 데 쓴다)
    var onToggle: () -> Void = {}
    private var dirSource: DispatchSourceFileSystemObject?
    private let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/DoNotDisturb/DB")
    private var timer: Timer?
    private var lastMod: Date?
    private var lastOn: Bool?
    /// 지금 집중 모드(방해금지)가 켜져 있는지(모르면 false)
    var isOn: Bool { lastOn ?? false }
    private var loggedShape = false

    func start() {
        check(initial: true)
        // 폴더가 바뀌면(파일을 새로 써 넣으면) 바로 확인한다. 1초 확인은 놓쳤을 때를 위한 예비다.
        let fd = open(dir.path, O_EVTONLY)
        if fd >= 0 {
            let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .extend],
                                                                queue: .main)
            src.setEventHandler { [weak self] in self?.check(initial: false) }
            src.setCancelHandler { close(fd) }
            src.resume()
            dirSource = src
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.check(initial: false) }
    }

    private func check(initial: Bool) {
        let file = dir.appendingPathComponent("Assertions.json")
        guard let mod = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else {
            if initial { log("집중 모드: \(file.path)를 읽지 못했습니다(전체 디스크 접근 권한 확인)") }
            return
        }
        guard mod != lastMod else { return }
        lastMod = mod
        guard let (on, modeID) = readAssertions(file) else { return }
        let info = modeInfo(modeID)
        if initial {
            log("집중 모드: 감시 시작 (지금 \(on ? "켜짐" : "꺼짐")\(on ? ", 모드 \(modeID ?? "?")" : ""))")
        } else if on != lastOn {
            log("집중 모드: \(on ? "켜짐" : "꺼짐")\(on ? " (모드 \(modeID ?? "?"))" : "")")
            onToggle()
            if args.contains("--trace-focus-hud") {
                for d in [0.1, 0.5, 1.0] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + d) { Self.logOverlayWindows(d) }
                }
            }
            onChange(HUDState(kind: .focus, level: 0, focusOn: on, symbol: info ?? "moon.fill"))
        }
        lastOn = on
    }

    /// 켜져 있는지와 켜진 모드 식별자. 구조를 모르면 처음 한 번 키 구조만 로그에 남긴다(내용은 남기지 않는다).
    private func readAssertions(_ file: URL) -> (Bool, String?)? {
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if !loggedShape {
            loggedShape = true
            log("집중 모드: Assertions.json 구조 \(Self.keyShape(json))")
        }
        let first = (json["data"] as? [[String: Any]])?.first
        let records = first?["storeAssertionRecords"] as? [[String: Any]] ?? []
        let details = records.first?["assertionDetails"] as? [String: Any]
        let modeID = details?["assertionDetailsModeIdentifier"] as? String
        return (!records.isEmpty, modeID)
    }

    /// 모드의 SF Symbol 이름(ModeConfigurations.json)
    private func modeInfo(_ modeID: String?) -> String? {
        guard let modeID,
              let data = try? Data(contentsOf: dir.appendingPathComponent("ModeConfigurations.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let first = (json["data"] as? [[String: Any]])?.first,
              let configs = first["modeConfigurations"] as? [String: Any],
              let config = configs[modeID] as? [String: Any],
              let mode = config["mode"] as? [String: Any] else { return nil }
        return mode["symbolImageName"] as? String
    }

    /// 진단: 화면에 떠 있는 창 중 일반 창보다 위층(layer > 0)인 것의 앱 이름·층·위치·크기를 남긴다(창 제목은 남기지 않는다).
    static func logOverlayWindows(_ after: Double) {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return }
        let me = ProcessInfo.processInfo.processIdentifier
        let rows = list.compactMap { w -> String? in
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            let pid = w[kCGWindowOwnerPID as String] as? Int32 ?? 0
            guard layer > 0, pid != me else { return nil }
            let owner = w[kCGWindowOwnerName as String] as? String ?? "?"
            let b = w[kCGWindowBounds as String] as? [String: CGFloat] ?? [:]
            let alpha = w[kCGWindowAlpha as String] as? CGFloat ?? 1
            return "\(owner)(pid \(pid)) 층 \(layer) 위치 \(Int(b["X"] ?? 0)),\(Int(b["Y"] ?? 0)) 크기 \(Int(b["Width"] ?? 0))×\(Int(b["Height"] ?? 0)) 투명도 \(String(format: "%.2f", alpha))"
        }
        log("집중 모드 진단(\(after)초 뒤) 위층 창 \(rows.count)개: " + rows.joined(separator: " | "))
    }

    /// 키 이름과 값의 종류만(깊이 5, 배열은 첫 항목)
    private static func keyShape(_ v: Any, _ depth: Int = 0) -> String {
        switch v {
        case let d as [String: Any]:
            guard depth < 5 else { return "{…}" }
            return "{" + d.keys.sorted().map { "\($0): \(keyShape(d[$0]!, depth + 1))" }.joined(separator: ", ") + "}"
        case let a as [Any]: return a.isEmpty ? "[]" : "[\(keyShape(a[0], depth + 1)) ×\(a.count)]"
        case is String: return "문자열"
        case is NSNumber: return "숫자"
        default: return "\(type(of: v))"
        }
    }
}

// MARK: - 입력 소스(한/영)

/// 키보드 입력 소스가 바뀌면 알린다. 한/영 키, Caps Lock 전환, 메뉴 막대 선택 모두 같은 알림이 온다.
/// 표시는 켜 둔 입력 소스(메뉴 막대의 입력 메뉴와 같은 목록, 같은 순서)로 칸을 만든다(2026-12-08 상우님 결정).
/// - 두 개에서 네 개까지는 칸으로 보이고 지금 칸에 흰 원을 둔다(영/일이면 A | あ, 한/중이면 한 | 中).
/// - 다섯 개 이상이거나 같은 글자가 겹치면(ABC와 Dvorak은 둘 다 A) 지금 글자와 입력 소스 이름을 보인다.
/// - 입력 소스가 하나면 바뀔 일이 없어 표시가 뜨지 않는다.
/// 이름은 macOS가 주는 그대로 쓴다(앱이 한국어 지역화를 두지 않아 영어 이름).
final class InputSourceWatcher {
    var onChange: (HUDState) -> Void = { _ in }
    private var lastID = ""
    /// 켜 둔 입력 소스(목록이 바뀌면 다시 읽는다)
    private var sources: [Source] = []

    struct Source: Equatable {
        var id: String
        var glyph: String
        var name: String
    }

    /// 칸으로 보일 수 있는 최대 개수(넘으면 지금 글자와 이름)
    static let maxSegments = 4

    func start() {
        lastID = Self.current()?.id ?? ""
        sources = Self.enabled()
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
                           object: nil, queue: .main) { [weak self] _ in self?.check() }
        center.addObserver(forName: NSNotification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String),
                           object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.sources = Self.enabled()
            log("입력 소스: 목록 바뀜(\(self.sources.count)개, \(Self.layoutLabel(self.sources)))")
        }
        log("입력 소스: 감시 시작 (\(lastID), \(sources.count)개, \(Self.layoutLabel(sources)))")
    }

    /// 지금 입력 소스의 표시 상태(앱을 켤 때 첫 전환의 출발 자리로 쓴다)
    func currentState() -> HUDState? {
        guard let cur = Self.current() else { return nil }
        return Self.state(for: cur, in: sources)
    }

    private func check() {
        guard let cur = Self.current(), cur.id != lastID else { return }   // 같은 소스로 여러 번 오는 알림은 무시
        lastID = cur.id
        if !sources.contains(where: { $0.id == cur.id }) { sources = Self.enabled() }   // 목록 알림보다 먼저 온 경우
        onChange(Self.state(for: cur, in: sources))
    }

    /// 칸으로 보일 글자들. 칸으로 보일 수 없으면 nil(지금 글자와 이름을 보인다).
    static func segments(_ sources: [Source], current: Source) -> [String]? {
        let glyphs = sources.map(\.glyph)
        guard (2...maxSegments).contains(glyphs.count), Set(glyphs).count == glyphs.count,
              sources.contains(where: { $0.id == current.id }) else { return nil }
        return glyphs
    }

    static func state(for cur: Source, in sources: [Source]) -> HUDState {
        if let options = segments(sources, current: cur) {
            return HUDState(kind: .input, level: 0, glyph: cur.glyph, options: options)
        }
        return HUDState(kind: .input, level: 0, glyph: cur.glyph, options: [], name: cur.name)
    }

    /// 로그용: 칸이면 글자들, 아니면 "이름 표시"
    private static func layoutLabel(_ sources: [Source]) -> String {
        guard let first = sources.first, let s = segments(sources, current: first) else { return "이름 표시" }
        return s.joined(separator: " | ")
    }

    static func current() -> Source? {
        guard let src = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return nil }
        return source(src)
    }

    /// 켜 둔 키보드 입력 소스(고를 수 있는 것만). 일본어 입력기처럼 모드가 여럿이면 켜 둔 모드마다 하나씩이다.
    static func enabled() -> [Source] {
        let query: [String: Any] = [kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
                                    kTISPropertyInputSourceIsSelectCapable as String: true]
        guard let list = TISCreateInputSourceList(query as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource] else { return [] }
        return list.map(source)
    }

    private static func source(_ src: TISInputSource) -> Source {
        func prop(_ key: CFString) -> AnyObject? {
            guard let p = TISGetInputSourceProperty(src, key) else { return nil }
            return Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue()
        }
        let id = prop(kTISPropertyInputSourceID) as? String ?? ""
        let name = prop(kTISPropertyLocalizedName) as? String ?? id
        let lang = (prop(kTISPropertyInputSourceLanguages) as? [String])?.first ?? ""
        return Source(id: id, glyph: glyph(lang: lang, id: id), name: name)
    }

    /// 입력 소스의 글자: 그 언어의 문자 하나. 라틴 문자를 쓰는 영어 밖의 언어는 언어 코드 두 글자(프랑스어 FR).
    static func glyph(lang: String, id: String) -> String {
        let base = lang.split(separator: "-").first.map { $0.lowercased() } ?? ""
        switch base {
        case "ko": return "한"
        case "ja":
            if id.hasSuffix(".HalfWidthKana") { return "ｱ" }
            if id.hasSuffix(".Katakana") { return "ア" }
            if id.hasSuffix(".FullWidthRoman") { return "Ａ" }
            return "あ"
        case "zh", "yue": return "中"
        case "en", "": return "A"
        default: return scriptGlyphs[base] ?? String(base.prefix(2)).uppercased()
        }
    }

    /// 라틴 문자가 아닌 언어의 글자(그 언어를 대표하는 문자)
    static let scriptGlyphs: [String: String] = [
        // 키릴 문자
        "ru": "Я", "uk": "Ї", "be": "Ў", "bg": "Б", "sr": "Ђ", "mk": "Ѓ", "kk": "Қ", "ky": "Ң", "tg": "Ҷ",
        "mn": "Ө", "tt": "Ә", "ba": "Ҙ",
        // 그리스, 아르메니아, 조지아, 히브리, 아랍 문자
        "el": "Ω", "hy": "Ա", "ka": "ა", "he": "א", "yi": "ײ",
        "ar": "ع", "fa": "ف", "ur": "ے", "ps": "ښ", "ug": "ئ", "ckb": "ڕ", "sd": "ڄ", "dv": "ދ",
        // 인도 문자
        "hi": "अ", "mr": "म", "ne": "न", "sa": "स", "bn": "অ", "as": "অ", "pa": "ਪ", "gu": "અ", "or": "ଓ",
        "ta": "த", "te": "త", "kn": "ಕ", "ml": "മ", "si": "ස",
        // 동남아시아, 티베트, 에티오피아 등
        "th": "ก", "lo": "ກ", "km": "ក", "my": "က", "bo": "ཀ", "dz": "ཀ", "am": "አ", "ti": "ተ",
        "chr": "Ꮳ", "iu": "ᐃ",
    ]
}

/// 기본 출력 장치의 볼륨과 음소거
enum SystemAudio {
    static func device() -> AudioDeviceID? {
        var dev = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        let r = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev)
        return r == noErr && dev != 0 ? dev : nil
    }

    private static var volumeAddr = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private static var muteAddr = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    /// 볼륨을 바꿀 수 있는 장치일 때만 값을 돌려준다(못 바꾸면 시스템에 맡긴다).
    static func volume() -> Float? {
        guard let dev = device() else { return nil }
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(dev, &volumeAddr, &settable) == noErr, settable.boolValue else { return nil }
        var v = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(dev, &volumeAddr, 0, nil, &size, &v) == noErr ? v : nil
    }

    @discardableResult
    static func setVolume(_ v: Float) -> Bool {
        guard let dev = device() else { return false }
        var val = Float32(max(0, min(1, v)))
        return AudioObjectSetPropertyData(dev, &volumeAddr, 0, nil, UInt32(MemoryLayout<Float32>.size), &val) == noErr
    }

    static func isMuted() -> Bool {
        guard let dev = device() else { return false }
        var m = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(dev, &muteAddr, 0, nil, &size, &m) == noErr && m != 0
    }

    @discardableResult
    static func setMuted(_ muted: Bool) -> Bool {
        guard let dev = device() else { return false }
        var m = UInt32(muted ? 1 : 0)
        return AudioObjectSetPropertyData(dev, &muteAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m) == noErr
    }
}

/// 내장 화면 밝기(DisplayServices 비공개 프레임워크)
enum SystemBrightness {
    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private typealias GetFn = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (UInt32, Float) -> Int32

    static func get() -> Float? {
        guard let s = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        var v: Float = 0
        return unsafeBitCast(s, to: GetFn.self)(CGMainDisplayID(), &v) == 0 ? v : nil
    }

    @discardableResult
    static func set(_ v: Float) -> Bool {
        guard let s = dlsym(handle, "DisplayServicesSetBrightness") else { return false }
        return unsafeBitCast(s, to: SetFn.self)(CGMainDisplayID(), max(0, min(1, v))) == 0
    }
}

/// 볼륨·밝기 값을 한 번에 뛰지 않고 짧게(0.18초) 이어서 바꾼다. 키를 누르면 목표값만 정하고,
/// 1초에 120번 실제 값을 목표 쪽으로 옮긴다(처음엔 빠르게, 끝에선 천천히: ease-out).
/// 옮기는 도중에 다시 누르면 지금 값에서 새 목표로 이어 가므로, 키를 꾹 누르고 있어도 끊기지 않고 흐른다.
final class LevelRamp {
    static let duration: Double = 0.18
    private let read: () -> Float?
    private let write: (Float) -> Void
    private var target: Float = 0
    private var current: Float = 0
    private var from: Float = 0
    private var startTime: CFAbsoluteTime = 0
    private var timer: DispatchSourceTimer?

    init(read: @escaping () -> Float?, write: @escaping (Float) -> Void) {
        self.read = read
        self.write = write
    }

    /// 지금 조절할 수 있는지(값을 읽을 수 있는지)
    var available: Bool { read() != nil }

    /// 목표값을 step 칸만큼 옮기고 새 목표값을 돌려준다. 칸 눈금(step의 배수)에 맞춘다.
    func nudge(by delta: Float, step: Float) -> Float? {
        let base: Float
        if timer != nil {
            base = target                    // 옮기는 중이면 이전 목표에 이어서 더한다
        } else {
            guard let v = read() else { return nil }
            base = v; current = v
        }
        let nt = max(0, min(1, ((base + delta) / step).rounded() * step))
        from = current
        target = nt
        startTime = CFAbsoluteTimeGetCurrent()
        if timer == nil {
            let t = DispatchSource.makeTimerSource(queue: .main)
            t.schedule(deadline: .now(), repeating: 1.0 / 120, leeway: .milliseconds(1))
            t.setEventHandler { [weak self] in self?.tick() }
            t.resume()
            timer = t
        }
        return nt
    }

    private func tick() {
        let p = min(1, (CFAbsoluteTimeGetCurrent() - startTime) / Self.duration)
        let eased = Float(1 - pow(1 - p, 3))
        current = from + (target - from) * eased
        write(current)
        if p >= 1 {
            timer?.cancel(); timer = nil
        }
    }
}

/// 볼륨·밝기 키를 가로채 직접 조절하고 노치 HUD를 띄운다. 키를 삼키므로 시스템 HUD는 뜨지 않는다.
/// 직접 조절할 수 없는 경우(외장 화면 밝기, 볼륨 조절이 안 되는 출력 장치)와 Option 키 조합은 시스템에 넘긴다.
/// 손쉬운 사용 권한이 필요하다.
final class MediaKeyTap {
    /// 볼륨 키를 누른 뒤 음소거를 어떻게 할지: 0까지 내리면 켜고(true), 음소거 중에 올리면 끄고(false), 그 밖에는 그대로(nil)
    static func muteAfterVolumeKey(newLevel: Float, up: Bool, muted: Bool) -> Bool? {
        if newLevel <= 0 { return muted ? nil : true }
        if up && muted { return false }
        return nil
    }
    var onHUD: (HUDState) -> Void = { _ in }
    /// fn(🌐) 키를 다른 키 없이 눌렀다 뗐을 때(이모지 패널 열기·닫기)
    var onFnTap: (() -> Void)?
    /// 이모지 패널이 열려 있는지와, 열려 있을 때 Esc를 누르면 부를 것
    var isEmojiOpen: () -> Bool = { false }
    var onEmojiEscape: () -> Void = {}
    /// 설정에서 끄면 해당 키를 가로채지 않고 시스템에 넘긴다
    var volumeEnabled: () -> Bool = { true }
    var brightnessEnabled: () -> Bool = { true }
    var emojiEnabled: () -> Bool = { true }
    private var tap: CFMachPort?
    private var fnDownAt: CFAbsoluteTime?
    private var fnUsed = false
    private let volumeRamp = LevelRamp(read: { SystemAudio.volume() }, write: { SystemAudio.setVolume($0) })
    private let brightnessRamp = LevelRamp(read: { SystemBrightness.get() }, write: { SystemBrightness.set($0) })

    func start() {
        // NX_SYSDEFINED(볼륨·밝기 같은 특수 키). fn 이모지 패널을 쓰면 수정 키 변화(fn)와 키 누름(fn과 함께 누른 키, Esc)도 받는다.
        var mask = CGEventMask(1 << 14)
        if onFnTap != nil { mask |= CGEventMask(1 << CGEventType.flagsChanged.rawValue) | CGEventMask(1 << CGEventType.keyDown.rawValue) }
        tap = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                let me = Unmanaged<MediaKeyTap>.fromOpaque(refcon!).takeUnretainedValue()
                return me.handle(type, event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else {
            log("HUD: 키 가로채기를 만들지 못했습니다(손쉬운 사용 권한 확인). 시스템 HUD를 그대로 씁니다.")
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        log("HUD: 볼륨, 밝기 키 가로채기 시작")
    }

    /// fn(🌐) 키 혼자 눌렀다 떼기를 알아챈다. fn을 누른 채 다른 키나 수정 키를 쓰면(fn+화살표 등) 무시한다.
    /// fn의 눌림·뗌 이벤트는 앱에 넘기지 않는다: 시스템 이모지 창이 함께 뜨지 않게 하려는 것이다.
    /// (다른 키 이벤트에는 fn 눌림 상태가 그대로 실려 가므로 fn+키 조합은 그대로 동작한다)
    private func handleFn(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        guard emojiEnabled() else { fnDownAt = nil; return pass }
        if type == .keyDown {
            if fnDownAt != nil { fnUsed = true }
            // 이모지 패널이 열려 있으면 Esc로 닫는다(Esc는 앱에 넘기지 않는다)
            if event.getIntegerValueField(.keyboardEventKeycode) == 53, isEmojiOpen() {
                DispatchQueue.main.async { self.onEmojiEscape() }
                return nil
            }
            return pass
        }
        let keycode = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags
        guard keycode == 63 else {           // 63 = fn(🌐). 다른 수정 키가 바뀌면 fn 혼자 누른 게 아니다
            if fnDownAt != nil { fnUsed = true }
            return pass
        }
        let others: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        if flags.contains(.maskSecondaryFn) {
            fnDownAt = flags.intersection(others).isEmpty ? CFAbsoluteTimeGetCurrent() : nil
            fnUsed = false
        } else {
            if let t = fnDownAt, !fnUsed, CFAbsoluteTimeGetCurrent() - t < 0.6 {
                DispatchQueue.main.async { self.onFnTap?() }
            }
            fnDownAt = nil
        }
        return nil
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            log("HUD: 키 가로채기가 꺼져 다시 켰습니다")
            return Unmanaged.passUnretained(event)
        }
        if type == .flagsChanged || type == .keyDown, onFnTap != nil {
            return handleFn(type, event)
        }
        guard type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else {
            return Unmanaged.passUnretained(event)
        }
        let key = (ns.data1 & 0xFFFF_0000) >> 16
        let down = ((ns.data1 & 0xFF00) >> 8) == 0xA
        let flags = ns.modifierFlags
        // Option만 누른 조합(시스템 설정 열기 등)은 시스템에 맡긴다
        if flags.contains(.option) && !flags.contains(.shift) { return Unmanaged.passUnretained(event) }
        // Option+Shift는 4분의 1 칸씩
        let step: Float = flags.contains(.option) && flags.contains(.shift) ? 1.0 / 64 : 1.0 / 16

        switch key {
        case 0, 1:   // 볼륨 올림, 내림 (설정에서 볼륨 OSD를 끄면 시스템에 넘긴다)
            guard volumeEnabled(), volumeRamp.available else { return Unmanaged.passUnretained(event) }
            guard down else { return nil }
            // 실제 볼륨은 LevelRamp가 0.18초 동안 이어서 바꾼다. HUD에는 목표값을 바로 보낸다.
            guard let nv = volumeRamp.nudge(by: key == 0 ? step : -step, step: step) else { return nil }
            // macOS처럼 0까지 내리면 음소거도 켜고, 다시 올리면 끈다. 볼륨 값만 0으로 두면 일부 블루투스 스피커는
            // 소리가 계속 났다(2026-12-08 다른 Mac 제보: 볼륨 OSD를 끄면, 즉 시스템이 조절하면 괜찮았다).
            if let m = Self.muteAfterVolumeKey(newLevel: nv, up: key == 0, muted: SystemAudio.isMuted()) { SystemAudio.setMuted(m) }
            onHUD(HUDState(kind: .volume, level: nv, muted: SystemAudio.isMuted()))
            return nil
        case 7:      // 음소거
            guard volumeEnabled(), let v = SystemAudio.volume() else { return Unmanaged.passUnretained(event) }
            guard down else { return nil }
            let muted = !SystemAudio.isMuted()
            SystemAudio.setMuted(muted)
            onHUD(HUDState(kind: .volume, level: v, muted: muted))
            return nil
        case 2, 3:   // 밝기 올림, 내림 (설정에서 밝기 OSD를 끄면 시스템에 넘긴다)
            guard brightnessEnabled(), brightnessRamp.available else { return Unmanaged.passUnretained(event) }
            guard down else { return nil }
            guard let nb = brightnessRamp.nudge(by: key == 2 ? step : -step, step: step) else { return nil }
            onHUD(HUDState(kind: .brightness, level: nb))
            return nil
        default:
            return Unmanaged.passUnretained(event)
        }
    }
}

// MARK: - 파형(스포티파이 소리의 대역별 세기)


/// 스포티파이 프로세스의 소리를 Core Audio 프로세스 탭(macOS 14.2+)으로 받아 5개 대역의 세기를 계산한다.
/// 소리는 스피커로 그대로 나가고(음소거하지 않음), NotchNoti는 세기만 계산할 뿐 저장하지 않는다.
/// "시스템 오디오 녹음" 권한이 필요하다(처음 시작할 때 macOS가 묻는다). 권한이 없으면 소리가 0으로 들어온다.
final class AudioLevelTap {
    var onLevels: ([Float]) -> Void = { _ in }
    private(set) var running = false
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "notchnoti.audiotap", qos: .userInteractive)

    // 분석(아래 값들은 queue에서만 다룬다)
    private let n = 1024
    private let log2n: vDSP_Length = 10
    private var ring = [Float](repeating: 0, count: 1024)
    private var fill = 0
    private var sampleRate: Double = 48000
    private let fft: FFTSetup?
    private var window = [Float](repeating: 0, count: 1024)
    private var smoothed = [Float](repeating: 0, count: 5)
    private var lastEmit: CFAbsoluteTime = 0
    private var silentSince: CFAbsoluteTime?
    private var silentLogged = false
    private let traceWave = args.contains("--trace-wave")
    /// 자동 기준 dB(최근 가장 큰 대역 값)
    private var refDb: Float = -90
    private var lastTrace: CFAbsoluteTime = 0

    init() {
        vDSP_hann_window(&window, vDSP_Length(n), Int32(vDSP_HANN_NORM))
        fft = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
    }

    /// bundlePrefix로 시작하는 번들 ID의 오디오 프로세스(스포티파이 본체와 도우미)를 탭한다.
    @discardableResult
    func start(bundlePrefix: String) -> Bool {
        guard !running else { return true }
        guard #available(macOS 14.2, *) else {
            log("파형: macOS 14.2 이상이 필요합니다")
            return false
        }
        let procs = audioProcesses(bundlePrefix: bundlePrefix)
        guard !procs.isEmpty else {
            log("파형: \(bundlePrefix)의 오디오 프로세스를 아직 찾지 못했습니다")
            return false
        }
        let desc = CATapDescription(stereoMixdownOfProcesses: procs)
        desc.uuid = UUID()
        desc.name = "NotchNoti 파형"
        desc.isPrivate = true
        desc.muteBehavior = .unmuted
        var tap = AudioObjectID(kAudioObjectUnknown)
        var err = AudioHardwareCreateProcessTap(desc, &tap)
        guard err == noErr else {
            log("파형: 프로세스 탭을 만들지 못했습니다(\(err))")
            return false
        }
        tapID = tap

        var fmt = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        if AudioObjectGetPropertyData(tap, &addr, 0, nil, &size, &fmt) == noErr, fmt.mSampleRate > 0 {
            sampleRate = fmt.mSampleRate
        }

        // 탭을 입력으로 가진 비공개 묶음 장치를 만들어 그 입력을 읽는다.
        let dict: [String: Any] = [
            kAudioAggregateDeviceNameKey: "NotchNoti 파형",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                              kAudioSubTapUIDKey: desc.uuid.uuidString]],
        ]
        // 묶음 장치에는 탭만 넣고 지금 출력 기기(스피커, 헤드폰 등)는 넣지 않는다(2026-12-08).
        // 예전엔 출력 기기를 함께 넣었는데, 다른 Mac에서 NotchNoti가 켜져 있으면 소리를 0으로 내려도(제어 센터 포함)
        // 음악 소리가 계속 났다는 제보가 있었다. 출력 기기를 빼도 탭 소리는 그대로 받는 것을 확인했다(작은 시험음으로 세기 수신).
        var agg = AudioObjectID(kAudioObjectUnknown)
        err = AudioHardwareCreateAggregateDevice(dict as CFDictionary, &agg)
        guard err == noErr else {
            log("파형: 묶음 장치를 만들지 못했습니다(\(err))")
            stop()
            return false
        }
        aggID = agg
        var pid: AudioDeviceIOProcID?
        err = AudioDeviceCreateIOProcIDWithBlock(&pid, agg, queue) { [weak self] _, input, _, _, _ in
            self?.process(input)
        }
        guard err == noErr, let pid else {
            log("파형: 입력 처리기를 만들지 못했습니다(\(err))")
            stop()
            return false
        }
        procID = pid
        err = AudioDeviceStart(agg, pid)
        guard err == noErr else {
            log("파형: 소리 받기를 시작하지 못했습니다(\(err))")
            stop()
            return false
        }
        running = true
        silentSince = nil
        silentLogged = false
        log("파형: 스포티파이 소리 받기 시작(프로세스 \(procs.count)개, \(Int(sampleRate))Hz)")
        return true
    }

    func stop() {
        let wasRunning = running
        if let procID, aggID != kAudioObjectUnknown {
            AudioDeviceStop(aggID, procID)
            AudioDeviceDestroyIOProcID(aggID, procID)
        }
        procID = nil
        if aggID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggID)
            aggID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown {
            if #available(macOS 14.2, *) { AudioHardwareDestroyProcessTap(tapID) }
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
        running = false
        if wasRunning { log("파형: 소리 받기 멈춤") }
    }

    // MARK: 장치·프로세스 찾기

    private func stringProperty(_ obj: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var ref: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, &ref) == noErr, let ref else { return nil }
        return ref.takeRetainedValue() as String
    }

    private func audioProcesses(bundlePrefix: String) -> [AudioObjectID] {
        let sys = AudioObjectID(kAudioObjectSystemObject)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(sys, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(sys, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.filter { stringProperty($0, kAudioProcessPropertyBundleID)?.hasPrefix(bundlePrefix) == true }
    }

    // MARK: 분석

    private func process(_ input: UnsafePointer<AudioBufferList>) {
        let abl = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let first = abl.first, let data = first.mData else { return }
        let ch = max(Int(first.mNumberChannels), 1)
        let frames = Int(first.mDataByteSize) / (MemoryLayout<Float>.size * ch)
        let p = data.assumingMemoryBound(to: Float.self)
        for f in 0..<frames {
            var s: Float = 0
            for c in 0..<ch { s += p[f * ch + c] }
            ring[fill] = s / Float(ch)
            fill += 1
            if fill == n {
                analyze()
                fill = 0
            }
        }
    }

    private func analyze() {
        guard let fft else { return }
        // 소리가 계속 0이면(권한이 없거나 무음) 값을 보내지 않아 화면은 임의 막대로 돌아간다.
        var peakAbs: Float = 0
        vDSP_maxmgv(ring, 1, &peakAbs, vDSP_Length(n))
        let now = CFAbsoluteTimeGetCurrent()
        if peakAbs < 1e-6 {
            if silentSince == nil { silentSince = now }
            if let s = silentSince, now - s > 3, !silentLogged {
                silentLogged = true
                log("파형: 3초 넘게 소리가 0으로 들어옵니다. 무음이 아니라면 시스템 오디오 녹음 권한을 확인해 주세요.")
            }
            return
        }
        silentSince = nil

        var windowed = [Float](repeating: 0, count: n)
        vDSP_vmul(ring, 1, window, 1, &windowed, 1, vDSP_Length(n))
        var real = [Float](repeating: 0, count: n / 2)
        var imag = [Float](repeating: 0, count: n / 2)
        var mags = [Float](repeating: 0, count: n / 2)
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                windowed.withUnsafeBufferPointer { wp in
                    wp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(n / 2))
                    }
                }
                vDSP_fft_zrip(fft, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &mags, 1, vDSP_Length(n / 2))
            }
        }
        // 대역(Hz): 60–150, 150–500, 500–800, 800–2.5k, 2.5k–8k. 파형은 앞 둘을 낮은음(왼쪽), 가운데를 중간음, 뒤 둘을 높은음(오른쪽)으로 쓴다.
        // 높은 대역일수록 소리가 작아서 3dB씩 올려 준다.
        let edges: [Double] = [60, 150, 500, 800, 2500, 8000]
        let binHz = sampleRate / Double(n)
        var levels = [Float](repeating: 0, count: 5)
        var dbs = [Float](repeating: 0, count: 5)
        for b in 0..<5 {
            let lo = max(1, Int(edges[b] / binHz))
            let hi = min(n / 2, max(lo + 1, Int(edges[b + 1] / binHz)))
            var sum: Float = 0
            for k in lo..<hi { sum += mags[k] }
            let amp = sqrt(sum / Float(hi - lo)) / Float(n)
            dbs[b] = 20 * log10(max(amp, 1e-9)) + Float(b) * 3
        }
        // 볼륨에 따라 소리 크기가 크게 달라서(실측 -55~-100dB) 고정 기준 대신 자동 기준을 쓴다:
        // 최근 가장 큰 대역 값(초당 약 2dB씩 내려옴)을 1로, 그보다 28dB 아래를 0으로 편다.
        refDb = max(refDb - 0.05, dbs.max() ?? -90, -90)
        for b in 0..<5 {
            levels[b] = max(0, min(1, (dbs[b] - (refDb - 28)) / 28))
        }
        if traceWave, now - lastTrace > 2 {
            lastTrace = now
            let line = "파형 진단: 최대 진폭 \(String(format: "%.4f", peakAbs)) 대역 dB "
                + dbs.map { String(format: "%.0f", $0) }.joined(separator: " ")
            DispatchQueue.main.async { log(line) }
        }
        // 빠르게 오르고 천천히 내려오게
        for b in 0..<5 {
            let v = levels[b], s = smoothed[b]
            smoothed[b] = v > s ? s + (v - s) * 0.7 : s * 0.82 + v * 0.18
        }
        if now - lastEmit >= 1.0 / 15 {   // 파형이 초당 15번 그리므로 값도 그만큼만 보낸다
            lastEmit = now
            let out = smoothed
            DispatchQueue.main.async { [weak self] in self?.onLevels(out) }
        }
    }
}
