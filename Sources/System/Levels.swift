// Levels.swift: 시스템 볼륨과 밝기 읽기, 막대 움직임

import Cocoa
import CoreAudio
import AudioToolbox
import Accelerate
import Carbon
import ScriptingBridge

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
