// AudioLevelTap.swift: 파형(소리의 대역별 세기). 음악은 스포티파이 소리, 통화는 디스코드 소리와 마이크 입력(Voice/VoiceWave.swift).

import Cocoa
import CoreAudio
import AudioToolbox
import Accelerate
import Carbon
import ScriptingBridge

// MARK: - 파형(스포티파이 소리의 대역별 세기)


/// 스포티파이 프로세스의 소리를 Core Audio 프로세스 탭(macOS 14.2+)으로 받아 5개 대역의 세기를 계산한다.
/// 소리는 스피커로 그대로 나가고(음소거하지 않음), NotchNoti는 세기만 계산할 뿐 저장하지 않는다.
/// "시스템 오디오 녹음" 권한이 필요하다(처음 시작할 때 macOS가 묻는다). 권한이 없으면 소리가 0으로 들어온다.
///
/// 통화 파형은 같은 분석을 두 벌 더 쓴다(2026-12-30): 디스코드 프로세스의 소리(start(matching:))와 마이크 입력(start(inputDevice:)).
/// 목소리는 무음이 정상이라 쓰임새마다 다른 점을 Options로 받는다. 기본값은 음악일 때의 동작 그대로다.
final class AudioLevelTap {
    struct Options {
        /// 로그 머리말
        var label = "파형"   // 번역 안 함: 로그 머리말
        /// 무음이면 값을 끊지 않고 0으로 가라앉는 값을 보낸다(음악은 끊어서 화면이 임의 막대로 돌아가게 한다)
        var emitsSilence = false
        /// 자동 기준(refDb)이 이 아래로는 내려가지 않는다. 음악은 볼륨에 따라 크게 달라 바닥이 없고(-90),
        /// 목소리는 조용한 방 소음이 가득 찬 파형으로 펴지지 않게 바닥을 둔다.
        var refFloor: Float = -90
    }
    var onLevels: ([Float]) -> Void = { _ in }
    private(set) var running = false
    private let options: Options
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggID = AudioObjectID(kAudioObjectUnknown)
    /// 입력 처리기를 건 장치: 프로세스 탭이면 비공개 묶음 장치(aggID), 마이크면 그 입력 장치
    private var ioDevice = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    /// 탭에 넣은 프로세스와 그것을 고른 조건(프로세스가 다시 뜨면 탭을 다시 걸어야 한다: targetChanged)
    private var tapped: [AudioObjectID] = []
    private var matcher: ((String) -> Bool)?
    /// 마이크로 시작했으면 그 입력 장치
    private(set) var inputDevice: AudioObjectID?
    private let queue = DispatchQueue(label: "notchnoti.audiotap", qos: .userInteractive)

    // 분석(아래 값들은 queue에서만 다룬다)
    private let n = 1024
    private let log2n: vDSP_Length = 10
    private var ring = [Float](repeating: 0, count: 1024)
    private var fill = 0
    private var sampleRate: Double = 48000
    /// 분석 사이에 새로 받는 표본 수. 통화처럼 표본화율이 낮으면(24kHz 이하) 절반씩 겹쳐 분석해 초당 분석 횟수를 지킨다.
    private var hop = 1024
    private let fft: FFTSetup?
    private var window = [Float](repeating: 0, count: 1024)
    private var smoothed = [Float](repeating: 0, count: 5)
    private var lastEmit: CFAbsoluteTime = 0
    private var silentSince: CFAbsoluteTime?
    private var silentLogged = false
    private let traceWave = LaunchOptions.traceWave
    /// 자동 기준 dB(최근 가장 큰 대역 값)
    private var refDb: Float = -90
    private var lastTrace: CFAbsoluteTime = 0

    init(options: Options = Options()) {
        self.options = options
        vDSP_hann_window(&window, vDSP_Length(n), Int32(vDSP_HANN_NORM))
        fft = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
    }

    /// bundlePrefix로 시작하는 번들 ID의 오디오 프로세스(스포티파이 본체와 도우미)를 탭한다.
    @discardableResult
    func start(bundlePrefix: String) -> Bool {
        start(name: bundlePrefix) { $0.hasPrefix(bundlePrefix) }
    }

    /// 번들 ID가 조건에 맞는 오디오 프로세스를 탭한다. name은 로그에 쓸 이름.
    @discardableResult
    func start(name: String, matching match: @escaping (String) -> Bool) -> Bool {
        guard !running else { return true }
        let label = options.label
        guard #available(macOS 14.2, *) else {
            log("\(label): macOS 14.2 이상이 필요합니다")
            return false
        }
        let procs = audioProcesses(matching: match)
        guard !procs.isEmpty else {
            log("\(label): \(name)의 오디오 프로세스를 아직 찾지 못했습니다")
            return false
        }
        let desc = CATapDescription(stereoMixdownOfProcesses: procs)
        desc.uuid = UUID()
        desc.name = "NotchNoti 파형"   // 번역 안 함: 비공개 탭 이름(화면에 안 보임)
        desc.isPrivate = true
        desc.muteBehavior = .unmuted
        var tap = AudioObjectID(kAudioObjectUnknown)
        var err = AudioHardwareCreateProcessTap(desc, &tap)
        guard err == noErr else {
            log("\(label): 프로세스 탭을 만들지 못했습니다(\(err))")
            return false
        }
        tapID = tap
        tapped = procs
        matcher = match

        var fmt = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        if AudioObjectGetPropertyData(tap, &addr, 0, nil, &size, &fmt) == noErr, fmt.mSampleRate > 0 {
            sampleRate = fmt.mSampleRate
        }
        hop = sampleRate < 30000 ? n / 2 : n

        // 탭을 입력으로 가진 비공개 묶음 장치를 만들어 그 입력을 읽는다.
        let dict: [String: Any] = [
            kAudioAggregateDeviceNameKey: "NotchNoti 파형",   // 번역 안 함: 비공개 장치 이름(화면에 안 보임)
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
            log("\(label): 묶음 장치를 만들지 못했습니다(\(err))")
            stop()
            return false
        }
        aggID = agg
        guard listen(on: agg) else { return false }
        log("\(label): \(name) 소리 받기 시작(프로세스 \(procs.count)개, \(Int(sampleRate))Hz)")
        return true
    }

    /// 입력 장치(마이크)의 소리를 직접 읽는다. 마이크 권한이 있어야 값이 들어온다(없으면 0). 권한은 부르는 쪽이 먼저 확인한다.
    @discardableResult
    func start(inputDevice dev: AudioObjectID) -> Bool {
        guard !running else { return true }
        var rate: Double = 0
        var size = UInt32(MemoryLayout<Double>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        if AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &rate) == noErr, rate > 0 { sampleRate = rate }
        hop = sampleRate < 30000 ? n / 2 : n
        guard listen(on: dev) else { return false }
        inputDevice = dev
        log("\(options.label): 입력 장치 \(dev) 받기 시작(\(Int(sampleRate))Hz)")
        return true
    }

    /// 장치에 입력 처리기를 걸고 받기 시작한다. 실패하면 모두 되돌린다.
    private func listen(on dev: AudioObjectID) -> Bool {
        let label = options.label
        var pid: AudioDeviceIOProcID?
        var err = AudioDeviceCreateIOProcIDWithBlock(&pid, dev, queue) { [weak self] _, input, _, output, _ in
            // 출력도 함께 가진 기기(헤드셋 등)에 걸었을 때 우리 몫의 출력은 무음으로 채운다
            for b in UnsafeMutableAudioBufferListPointer(output) {
                if let d = b.mData { memset(d, 0, Int(b.mDataByteSize)) }
            }
            self?.process(input)
        }
        guard err == noErr, let pid else {
            log("\(label): 입력 처리기를 만들지 못했습니다(\(err))")
            stop()
            return false
        }
        ioDevice = dev
        procID = pid
        // 분석 값은 받기 시작하기 전에 비운다(시작한 뒤에는 queue에서만 다룬다)
        fill = 0
        refDb = options.refFloor
        smoothed = [Float](repeating: 0, count: 5)
        silentSince = nil
        silentLogged = false
        err = AudioDeviceStart(dev, pid)
        guard err == noErr else {
            log("\(label): 소리 받기를 시작하지 못했습니다(\(err))")
            stop()
            return false
        }
        running = true
        return true
    }

    /// 탭에 넣은 프로세스가 지금 조건에 맞는 프로세스와 달라졌는지(디스코드 도우미가 다시 뜨면 예전 탭에는 소리가 오지 않는다)
    func targetChanged() -> Bool {
        guard running, let matcher else { return false }
        return Set(audioProcesses(matching: matcher)) != Set(tapped)
    }

    func stop() {
        let wasRunning = running
        if let procID, ioDevice != kAudioObjectUnknown {
            AudioDeviceStop(ioDevice, procID)
            AudioDeviceDestroyIOProcID(ioDevice, procID)
        }
        procID = nil
        ioDevice = AudioObjectID(kAudioObjectUnknown)
        inputDevice = nil
        tapped = []
        matcher = nil
        if aggID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggID)
            aggID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown {
            if #available(macOS 14.2, *) { AudioHardwareDestroyProcessTap(tapID) }
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
        running = false
        if wasRunning { log("\(options.label): 소리 받기 멈춤") }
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

    private func audioProcesses(matching match: (String) -> Bool) -> [AudioObjectID] {
        let sys = AudioObjectID(kAudioObjectSystemObject)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(sys, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(sys, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.filter { stringProperty($0, kAudioProcessPropertyBundleID).map(match) == true }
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
                // 겹쳐 분석할 때는 뒤쪽 절반을 앞으로 옮겨 이어 받는다
                if hop < n { ring.withUnsafeMutableBufferPointer { b in _ = memmove(b.baseAddress!, b.baseAddress! + hop, (n - hop) * MemoryLayout<Float>.size) } }
                fill = n - hop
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
            if options.emitsSilence {
                // 통화: 무음이 정상이다. 막대가 뚝 끊기지 않게 가라앉는 값을 보낸다.
                for b in 0..<5 { smoothed[b] *= 0.7 }
                emit(now)
                return
            }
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
        refDb = max(refDb - 0.05, dbs.max() ?? -90, options.refFloor)
        for b in 0..<5 {
            levels[b] = max(0, min(1, (dbs[b] - (refDb - 28)) / 28))
        }
        if traceWave, now - lastTrace > 2 {
            lastTrace = now
            let line = "\(options.label) 진단: 최대 진폭 \(String(format: "%.4f", peakAbs)) 대역 dB "   // 번역 안 함: 진단 로그
                + dbs.map { String(format: "%.0f", $0) }.joined(separator: " ")
            DispatchQueue.main.async { log(line) }
        }
        // 빠르게 오르고 천천히 내려오게
        for b in 0..<5 {
            let v = levels[b], s = smoothed[b]
            smoothed[b] = v > s ? s + (v - s) * 0.7 : s * 0.82 + v * 0.18
        }
        emit(now)
    }

    private func emit(_ now: CFAbsoluteTime) {
        guard now - lastEmit >= 1.0 / 15 else { return }   // 파형이 초당 15번 그리므로 값도 그만큼만 보낸다
        lastEmit = now
        let out = smoothed
        DispatchQueue.main.async { [weak self] in self?.onLevels(out) }
    }
}
