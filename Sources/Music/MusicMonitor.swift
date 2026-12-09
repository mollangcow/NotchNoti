// MusicMonitor.swift: 지금 재생 정보(MediaRemote) 읽기와 음악 상태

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
    /// 웹 브라우저에서 재생 중인지(설정 → 지금 재생 중 → 웹)
    var isWeb: Bool { MusicSource.source(of: bundle) == .web }
    /// 커버를 뺀 사본(Artwork가 대신 재생 앱 아이콘을 그린다)
    var withoutArtwork: MusicState { var m = self; m.artwork = nil; return m }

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
