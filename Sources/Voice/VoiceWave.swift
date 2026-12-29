// VoiceWave.swift: 통화 파형의 값과 규칙. 내 목소리(마이크, 주황)와 상대 목소리(디스코드 소리, 초록)의 세기, 켜고 끄는 조건,
// 디스코드가 쓰는 입력 장치 찾기.
//
// 모양(2026-12-30 상우님과 시안으로 정함): 한 파형 안에서 왼쪽은 주황, 오른쪽은 초록이 중심이고 가운데에서 교차한다.
// 아이폰 다이내믹 아일랜드의 통화 파형(주황은 나, 초록은 상대)에서 온 것이다. 두 칸 폭에 막대 9개, 음악과 통화가 함께일 때는 넣지 않는다.
// 그리기는 Notch/NotchParts.swift의 VoiceWaveBars, 색과 치수는 Notch/DesignSystem.swift의 VoiceWaveLook.
//
// 소리는 세기만 계산하고 저장하지 않는다(AudioLevelTap). 상대 목소리는 시스템 오디오 녹음 권한, 내 목소리는 마이크 권한이 필요하다.

import Cocoa
import CoreAudio
import AVFoundation

/// 설정(통화 탭)에서 통화 파형을 켰는지. 끄면 예전처럼 디스코드 아이콘을 보인다.
var voiceWaveOn: Bool { AppSettings.isOn(.voiceWave) && !LaunchOptions.noWave }

/// 통화 파형의 소리 세기(대역 5개, 0~1). 화면을 다시 그리게 하지 않는 보통 클래스다(AudioLevels와 같은 까닭):
/// 파형이 자기 TimelineView로 그릴 때마다 읽는다.
final class VoiceLevels {
    /// 화면마다 노치가 있어도 소리 세기는 하나를 함께 쓴다
    static let shared = VoiceLevels()
    var mic: [Float] = []
    var speaker: [Float] = []
    var micUpdated = Date.distantPast
    var speakerUpdated = Date.distantPast

    /// 0.5초 넘게 값이 안 오면 소리가 없는 것으로 본다
    private func live(_ v: [Float], _ at: Date) -> [Float]? { v.count == 5 && Date().timeIntervalSince(at) < 0.5 ? v : nil }
    var liveMic: [Float]? { live(mic, micUpdated) }
    var liveSpeaker: [Float]? { live(speaker, speakerUpdated) }

    func clearMic() { mic = []; micUpdated = .distantPast }
    func clearSpeaker() { speaker = []; speakerUpdated = .distantPast }
}

/// 통화 파형의 계산: 막대 자리마다 주황과 초록의 몫, 대역 세기를 막대 높이로 옮기기. 화면 없이 논리 점검에서 확인한다.
enum VoiceWaveMath {
    /// 막대 자리 t(0 왼쪽 끝 ~ 1 오른쪽 끝)에서 주황(나)의 몫. 왼쪽 끝 1, 가운데 0.5, 오른쪽 끝 0. 초록(상대)은 1에서 뺀 값.
    static func micShare(_ t: Double) -> Double {
        let c = cos(max(0, min(1, t)) * .pi / 2)
        return c * c
    }

    /// 이 아래 세기는 소리가 없는 것으로 본다(방 소음이 작은 막대로 남지 않게)
    static let gate: Double = 0.08

    /// 막대마다 쓸 대역. 목소리는 가운데 대역(150Hz~2.5kHz)에 몰려 있어 그 셋을 번갈아 쓰고 양 끝 대역을 사이에 끼운다.
    /// 중심 쪽(주황은 왼쪽, 초록은 오른쪽)에서부터 센 차례다.
    private static let bandOrder = [1, 2, 3, 1, 0, 2, 4, 3, 1]

    /// 막대 n개의 높이(0~1). centerLeft면 왼쪽이 중심(주황), 아니면 오른쪽이 중심(초록).
    /// 전체 세기(가장 센 대역)와 막대마다의 대역 세기를 반씩 섞어, 말할 때 묶음 전체가 함께 움직이면서 막대마다 조금씩 다르게 한다.
    static func bars(_ bands: [Float]?, count n: Int, centerLeft: Bool) -> [Double] {
        guard let bands, bands.count == 5, n > 1 else { return Array(repeating: 0, count: max(n, 0)) }
        let all = Double(bands.max() ?? 0)
        guard all >= gate else { return Array(repeating: 0, count: n) }
        return (0..<n).map { i in
            let t = Double(i) / Double(n - 1)
            let share = centerLeft ? micShare(t) : 1 - micShare(t)
            let fromCenter = centerLeft ? i : n - 1 - i
            let band = Double(bands[bandOrder[fromCenter % bandOrder.count]])
            let v = (all * 0.5 + band * 0.5) * share
            return v < gate / 2 ? 0 : min(1, v)
        }
    }
}

/// 통화 파형용 소리 받기를 켤지 정하는 규칙(화면 없이 논리 점검에서 확인한다).
struct VoiceWaveRule: Equatable {
    /// 설정의 통화 파형과 통화 표시가 모두 켜져 있는지
    var enabled = false
    /// 통화 파형이 어느 화면에서든 보이는지(통화만 뜬 표시, 알림 센터 닫힘, 창이 보임)
    var visible = false
    var voice = VoiceState()
    /// 마이크 권한을 받았는지
    var micAllowed = false

    /// 소리를 받을 통화인지: 연결돼 있고 헤드셋 음소거가 아님(헤드셋 음소거면 듣지도 말하지도 않는다)
    var active: Bool { enabled && voice.connected && !voice.deafened }
    /// 디스코드 소리(상대 목소리)
    var speaker: Bool { active && visible }
    /// 마이크(내 목소리): 음소거 중이거나 권한이 없으면 열지 않는다
    var mic: Bool { speaker && !voice.muted && micAllowed }
}

/// 디스코드가 쓰는 오디오 프로세스와 입력 장치 찾기(읽기만 한다)
enum DiscordAudio {
    static let bundle = "com.hnc.Discord"   // 번역 안 함: 번들 ID
    /// 디스코드 본체와 도우미 프로세스(com.hnc.Discord.helper.Renderer 등). PTB, Canary(com.hnc.DiscordPTB…)는 통화 읽기와 맞춰 넣지 않는다.
    static func matches(_ id: String) -> Bool { id == bundle || id.hasPrefix(bundle + ".") }

    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static func objects(_ o: AudioObjectID, _ s: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var a = address(s, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(o, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var out = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(o, &a, 0, nil, &size, &out) == noErr else { return [] }
        return out
    }
    private static func number(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> UInt32? {
        var a = address(s)
        var v: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(o, &a, 0, nil, &size, &v) == noErr ? v : nil
    }
    private static func bundleID(_ o: AudioObjectID) -> String? {
        var a = address(kAudioProcessPropertyBundleID)
        var ref: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(o, &a, 0, nil, &size, &ref) == noErr, let ref else { return nil }
        return ref.takeRetainedValue() as String
    }

    /// 디스코드가 지금 입력(마이크)을 쓰는 중이면 그 입력 장치. 쓰지 않으면 nil(통화가 끝났거나 디스코드가 마이크를 놓음).
    /// 시스템 기본 입력이 아니라 디스코드가 고른 장치를 읽어야 실제로 말하는 마이크의 세기가 된다.
    /// 판단은 디스코드 프로세스의 속성으로만 한다(장치의 "어딘가에서 사용 중"은 NotchNoti가 열면 자기 때문에 켜진다).
    static func inputDevice() -> AudioObjectID? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        for p in objects(system, kAudioHardwarePropertyProcessObjectList) {
            guard let id = bundleID(p), matches(id), number(p, kAudioProcessPropertyIsRunningInput) == 1 else { continue }
            if let d = objects(p, kAudioProcessPropertyDevices, kAudioObjectPropertyScopeInput).first { return d }
        }
        return nil
    }
}

/// 마이크 권한(통화 파형의 주황). 상태는 macOS가 알려 준다.
enum MicPermission {
    /// 허용이면 true, 거부면 false, 아직 묻지 않았으면 nil
    static var granted: Bool? {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return nil
        default: return false
        }
    }
    /// 권한을 묻는다(이미 정해졌으면 창 없이 바로 답한다). 답은 메인 스레드로 온다.
    static func request(_ done: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { ok in
            DispatchQueue.main.async {
                log("권한: 마이크 \(ok ? "허용" : "거부")")
                AppSettings.shared.objectWillChange.send()   // 설정 창의 권한 표시를 바로 다시 그린다
                done(ok)
            }
        }
    }
}
