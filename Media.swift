// Media.swift: 지금 재생 중인 음악 정보, 볼륨·밝기 조절과 HUD 표시용 키 가로채기.

import Cocoa
import CoreAudio
import AudioToolbox
import Accelerate
import Carbon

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
            s.elapsed = el
            s.timestamp = (o["timestamp"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) } ?? Date()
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

// MARK: - 볼륨·밝기

enum HUDKind: Equatable { case volume, brightness, input, focus }

struct HUDState: Equatable {
    var kind: HUDKind
    var level: Float
    var muted = false
    /// 입력 소스(input): 오른쪽에 보일 언어 글자("한", "A")
    var glyph = ""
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
final class InputSourceWatcher {
    var onChange: (HUDState) -> Void = { _ in }
    private var lastID = ""

    func start() {
        lastID = Self.current()?.id ?? ""
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, queue: .main) { [weak self] _ in self?.check() }
        log("입력 소스: 감시 시작 (\(lastID))")
    }

    private func check() {
        guard let cur = Self.current(), cur.id != lastID else { return }   // 같은 소스로 여러 번 오는 알림은 무시
        lastID = cur.id
        onChange(HUDState(kind: .input, level: 0, glyph: cur.glyph))
    }

    static func current() -> (id: String, glyph: String, name: String)? {
        guard let src = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return nil }
        func prop(_ key: CFString) -> AnyObject? {
            guard let p = TISGetInputSourceProperty(src, key) else { return nil }
            return Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue()
        }
        let id = prop(kTISPropertyInputSourceID) as? String ?? ""
        let name = prop(kTISPropertyLocalizedName) as? String ?? id
        let lang = (prop(kTISPropertyInputSourceLanguages) as? [String])?.first ?? ""
        let glyph: String
        switch lang {
        case "ko": glyph = "한"
        case "ja": glyph = "あ"
        case let l where l.hasPrefix("zh"): glyph = "中"
        case "en", "": glyph = "A"
        default: glyph = String(name.prefix(1)).uppercased()
        }
        return (id, glyph, name)
    }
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
            if key == 0, SystemAudio.isMuted() { SystemAudio.setMuted(false) }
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
        var dict: [String: Any] = [
            kAudioAggregateDeviceNameKey: "NotchNoti 파형",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                              kAudioSubTapUIDKey: desc.uuid.uuidString]],
        ]
        if let out = defaultOutputUID() {
            dict[kAudioAggregateDeviceMainSubDeviceKey] = out
            dict[kAudioAggregateDeviceSubDeviceListKey] = [[kAudioSubDeviceUIDKey: out]]
        }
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

    private func defaultOutputUID() -> String? {
        SystemAudio.device().flatMap { stringProperty($0, kAudioDevicePropertyDeviceUID) }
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
