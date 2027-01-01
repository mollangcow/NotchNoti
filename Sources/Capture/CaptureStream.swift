// CaptureStream.swift: 고른 범위를 1초에 60번까지 찍어 ScrollStitcher에 넘긴다(ScreenCaptureKit). 찍은 그림은 메모리에만 둔다.

import Cocoa
import ScreenCaptureKit

/// 찍을 범위
enum CaptureTarget: Equatable {
    /// 화면 안의 영역(왼쪽 위가 원점인 pt). 전체 화면이면 화면 전체
    case area(CGRect)
    case window(CGWindowID)
}

final class CaptureStream: NSObject, SCStreamOutput, SCStreamDelegate {
    struct Progress { var length: Int; var step: ScrollStitcher.Step; var scrolled: Bool; var thumb: CGImage? }

    private let queue = DispatchQueue(label: "notchnoti.capture", qos: .userInitiated)
    private var stream: SCStream?
    private var stitcher: ScrollStitcher?
    private var stopped = false
    private var lastThumb = Date.distantPast
    private let onProgress: (Progress) -> Void
    private let onFail: () -> Void

    /// 둘 다 메인 스레드에서 부른다
    init(onProgress: @escaping (Progress) -> Void, onFail: @escaping () -> Void) {
        self.onProgress = onProgress
        self.onFail = onFail
    }

    @MainActor
    func start(_ target: CaptureTarget, on screen: NSScreen) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let config = SCStreamConfiguration()
        let filter: SCContentFilter
        let size: CGSize
        switch target {
        case .window(let id):
            guard let win = content.windows.first(where: { $0.windowID == id }) else { throw CocoaError(.featureUnsupported) }
            filter = SCContentFilter(desktopIndependentWindow: win)
            config.ignoreShadowsSingleWindow = true
            size = filter.contentRect.size
        case .area(let r):
            let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
            guard let display = content.displays.first(where: { $0.displayID == id }) else { throw CocoaError(.featureUnsupported) }
            let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
            filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
            config.sourceRect = r
            size = r.size
        }
        let scale = CGFloat(filter.pointPixelScale)
        config.width = max(2, Int((size.width * scale).rounded()))
        config.height = max(2, Int((size.height * scale).rounded()))
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.queueDepth = 5
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        config.showsCursor = false
        let s = SCStream(filter: filter, configuration: config, delegate: self)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await s.startCapture()
        if stopped { try? await s.stopCapture() } else { stream = s }
    }

    /// 찍기를 멈추고 이어 붙인 그림을 돌려준다(nil이면 찍은 것이 없음)
    func finish(_ done: @escaping (ScrollStitcher.Result?) -> Void) {
        stop()
        queue.async { [weak self] in
            let r = self?.stitcher?.result()
            self?.stitcher = nil
            DispatchQueue.main.async { done(r) }
        }
    }

    func stop() {
        stopped = true
        stream?.stopCapture { _ in }
        stream = nil
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sb.isValid, let px = sb.imageBuffer,
              let info = (CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              (info[.status] as? Int).flatMap(SCFrameStatus.init(rawValue:)) == .complete else { return }
        let w = CVPixelBufferGetWidth(px), h = CVPixelBufferGetHeight(px)
        guard let frame = Self.pixels(px, w, h) else { return }
        let step: ScrollStitcher.Step
        if let s = stitcher {
            guard s.w == w, s.h == h else { return }
            step = s.add(frame)
        } else {
            stitcher = ScrollStitcher(frame: frame, width: w, height: h)
            step = .still
        }
        guard let s = stitcher else { return }
        var thumb: CGImage?
        if Date().timeIntervalSince(lastThumb) > 0.2 { lastThumb = Date(); thumb = s.thumbnail(width: 64, height: 68) }
        let p = Progress(length: s.length, step: step, scrolled: s.scrolled, thumb: thumb)
        DispatchQueue.main.async { [weak self] in if self?.stopped == false { self?.onProgress(p) } }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        log("스크롤 캡처: 찍기가 멈춤(\((error as NSError).domain) \((error as NSError).code))")
        DispatchQueue.main.async { [weak self] in if self?.stopped == false { self?.onFail() } }
    }

    private static func pixels(_ b: CVPixelBuffer, _ w: Int, _ h: Int) -> [UInt32]? {
        CVPixelBufferLockBaseAddress(b, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(b) else { return nil }
        let row = CVPixelBufferGetBytesPerRow(b)
        return [UInt32](unsafeUninitializedCapacity: w * h) { out, n in
            for r in 0..<h { memcpy(out.baseAddress! + r * w, base + r * row, w * 4) }
            n = w * h
        }
    }
}
