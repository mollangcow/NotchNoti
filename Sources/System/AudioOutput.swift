// AudioOutput.swift: Mac 소리 출력 기기(macOS 기본 출력) 목록을 읽고 바꾼다. 대시보드 날짜 줄 오른쪽 버튼이 쓴다.
//
// 2026-12-07 사용자와 정한 구성:
//   - NotchNoti는 Mac 전체 출력(macOS 기본 출력 기기) 하나만 바꾼다. 스포티파이, 브라우저, 시스템 소리가 따라간다.
//   - 디스코드 스피커와 마이크는 디스코드 설정에서 기기를 직접 골라 두면 Mac 출력과 따로 움직인다(NotchNoti는 건드리지 않음).
//   - CoreAudio 목록에는 지금 쓰고 있는 AirPlay 기기만 나온다. 아직 연결하지 않은 홈팟 등은 공개된 방법으로 고를 수 없다
//     (2026-12-07 확인: AVRoutePickerView는 앱 안 재생기 소리만 옮겨 Mac 출력이 넘어가지 않았고, AirPlay 기기의 데이터 소스는
//     macOS 27에서 읽히지 않는다). 메뉴의 "사운드 설정 열기…"로 시스템 설정에서 고르게 한다.
// 기기 이름은 사람 이름이 들어갈 수 있어("○○의 AirPods") 로그에 남기지 않는다.

import CoreAudio
import Foundation

struct AudioOutputDevice: Identifiable, Equatable {
    let id: AudioObjectID
    let name: String
    let transport: UInt32

    /// 기기 종류에 맞는 SF Symbol
    var symbol: String {
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return "laptopcomputer"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return name.localizedCaseInsensitiveContains("airpods") ? "airpods" : "headphones"
        case kAudioDeviceTransportTypeAirPlay:
            return name.localizedCaseInsensitiveContains("homepod") ? "homepod" : "airplayaudio"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        default: return "hifispeaker"
        }
    }

    /// 로그에 남길 종류(이름 대신)
    var kind: String {
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return "내장"   // 번역 안 함: 로그용 기기 종류
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "블루투스"   // 번역 안 함: 로그용 기기 종류
        case kAudioDeviceTransportTypeAirPlay: return "AirPlay"
        case kAudioDeviceTransportTypeUSB: return "USB"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "디스플레이"   // 번역 안 함: 로그용 기기 종류
        case kAudioDeviceTransportTypeVirtual: return "가상"   // 번역 안 함: 로그용 기기 종류
        case kAudioDeviceTransportTypeAggregate: return "묶음"   // 번역 안 함: 로그용 기기 종류
        default: return "기타"   // 번역 안 함: 로그용 기기 종류
        }
    }
}

enum AudioOutput {
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(_ sel: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    /// 소리를 낼 수 있는(출력 스트림이 있고 숨겨지지 않은) 기기 목록
    static func devices() -> [AudioOutputDevice] {
        var a = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var s = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)
            var ssize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &s, 0, nil, &ssize) == noErr, ssize > 0 else { return nil }
            var hidden: UInt32 = 0
            var hsize = UInt32(MemoryLayout<UInt32>.size)
            var h = address(kAudioDevicePropertyIsHidden)
            if AudioObjectGetPropertyData(id, &h, 0, nil, &hsize, &hidden) == noErr, hidden != 0 { return nil }
            // 비공개 묶음 장치는 뺀다. 파형용 소리 탭 장치("NotchNoti 파형", Music/AudioLevelTap.swift)는 비공개라 다른 앱과 시스템 설정에는
            // 안 보이지만 만든 이 앱에는 보여, 출력 목록에 섞였다(2026-12-07 사용자 지적).
            if isPrivateAggregate(id) { return nil }
            var name: Unmanaged<CFString>?
            var nsize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var n = address(kAudioObjectPropertyName)
            _ = AudioObjectGetPropertyData(id, &n, 0, nil, &nsize, &name)
            var transport: UInt32 = 0
            var tsize = UInt32(MemoryLayout<UInt32>.size)
            var t = address(kAudioDevicePropertyTransportType)
            _ = AudioObjectGetPropertyData(id, &t, 0, nil, &tsize, &transport)
            return AudioOutputDevice(id: id, name: (name?.takeRetainedValue() as String?) ?? String(localized: "알 수 없는 기기"), transport: transport)
        }
    }

    /// 비공개(만든 앱만 보는) 묶음 장치인지
    static func isPrivateAggregate(_ id: AudioObjectID) -> Bool {
        var a = address(kAudioAggregateDevicePropertyComposition)
        var dict: Unmanaged<CFDictionary>?
        var size = UInt32(MemoryLayout<Unmanaged<CFDictionary>?>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &dict) == noErr,
              let d = dict?.takeRetainedValue() as? [String: Any] else { return false }
        return (d[kAudioAggregateDeviceIsPrivateKey] as? NSNumber)?.boolValue ?? false
    }

    /// 지금 macOS 기본 출력 기기
    static func current() -> AudioObjectID {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice)
        var id: AudioObjectID = 0
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        _ = AudioObjectGetPropertyData(system, &a, 0, nil, &size, &id)
        return id
    }

    /// macOS 기본 출력 기기를 바꾼다(Mac 전체 소리가 그 기기로 간다)
    @discardableResult
    static func select(_ device: AudioOutputDevice) -> Bool {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice)
        var id = device.id
        let r = AudioObjectSetPropertyData(system, &a, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &id)
        log("소리 출력: \(device.kind) 기기로 바꾸기 \(r == noErr ? "성공" : "실패(\(r))")")
        return r == noErr
    }

    /// 기기가 연결·해제되거나 기본 출력이 바뀌면 알린다(메인 스레드)
    static func observe(_ changed: @escaping () -> Void) {
        for sel in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var a = address(sel)
            AudioObjectAddPropertyListenerBlock(system, &a, DispatchQueue.main) { _, _ in changed() }
        }
    }
}
