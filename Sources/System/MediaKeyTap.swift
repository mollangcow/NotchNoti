// MediaKeyTap.swift: 볼륨, 밝기 키 가로채기

import Cocoa
import CoreAudio
import AudioToolbox
import Accelerate
import Carbon
import ScriptingBridge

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
    /// 설정에서 끄면 해당 키를 가로채지 않고 시스템에 넘긴다
    var volumeEnabled: () -> Bool = { true }
    var brightnessEnabled: () -> Bool = { true }
    private var tap: CFMachPort?
    private let volumeRamp = LevelRamp(read: { SystemAudio.volume() }, write: { SystemAudio.setVolume($0) })
    private let brightnessRamp = LevelRamp(read: { SystemBrightness.get() }, write: { SystemBrightness.set($0) })

    func start() {
        // NX_SYSDEFINED(볼륨·밝기 같은 특수 키)만 받는다. 이 콜백은 메인 스레드에서 돌아, 글자 키를 여기서 받으면 화면을 그리는 동안
        // 모든 앱의 입력이 늦어진다(fn, Esc 감시는 전용 스레드에서 하는 FnKeyTap).
        let mask = CGEventMask(1 << 14)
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

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            log("HUD: 키 가로채기가 꺼져 다시 켰습니다")
            return Unmanaged.passUnretained(event)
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
