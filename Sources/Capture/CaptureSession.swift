// CaptureSession.swift: 스크롤 캡처 한 번의 상태: 범위 고르기 → 스크롤하며 찍기 → 다듬기 → 삭제, 복사, 저장

import Cocoa
import SwiftUI

/// 찍을 범위를 고르는 방식
enum CaptureMode: String, CaseIterable {
    case area, window, screen
    var symbol: String {
        switch self {
        case .area: return "rectangle.dashed"
        case .window: return "macwindow"
        case .screen: return "display"
        }
    }
    var title: LocalizedStringKey {
        switch self {
        case .area: return "영역"
        case .window: return "창"
        case .screen: return "전체 화면"
        }
    }
}

/// 잘라낼 위아래 자리(그림의 줄 번호)
struct CaptureCut: Equatable {
    var top: Int, bottom: Int
    static let least = 20

    /// 누른 자리로 선을 옮긴다
    mutating func move(top isTop: Bool, to y: Int, height: Int) {
        if isTop { top = min(max(0, y), bottom - Self.least) } else { bottom = max(min(height, y), top + Self.least) }
    }
}

final class CaptureSession: ObservableObject {
    enum Phase: Equatable { case picking, recording, finishing, trimming, saving, saved(file: Bool) }
    struct Window: Equatable { let id: CGWindowID; let frame: CGRect }

    let place: CalcPlace
    /// 화면에 보이는 창(앞에 있는 것부터, 화면 왼쪽 위가 원점)
    let windows: [Window]
    /// 그림 점과 pt의 비율
    let scale: CGFloat

    @Published var phase = Phase.picking
    /// 카드가 펼쳐져 있는지(닫으면 노치나 알약 크기로 줄어들고 덮개는 밝아진다)
    @Published var open = false
    @Published var mode: CaptureMode { didSet { hover = nil; drag = nil; onMode(mode) } }
    @Published var hover: Window?
    @Published var drag: CGRect?
    /// 찍는 자리
    @Published private(set) var target = CGRect.zero
    @Published var length = 0
    @Published var step = ScrollStitcher.Step.still
    @Published var scrolled = false
    @Published var thumb: CGImage?
    @Published private(set) var image: CGImage?
    /// 위로 올리며 찍었는지(다듬기에서 위쪽 끝을 먼저 보이고, 누르면 위쪽 선이 움직인다)
    private(set) var upward = false
    @Published var cut = CaptureCut(top: 0, bottom: 0)

    var onMode: (CaptureMode) -> Void = { _ in }
    var onStart: (CaptureTarget) -> Void = { _ in }
    var onFinish: () -> Void = {}
    /// 남길 그림과, 파일로도 저장할지(아니면 클립보드에만)
    var onSave: (CGImage, Bool) -> Void = { _, _ in }
    var onClose: () -> Void = {}

    init(place: CalcPlace, windows: [Window], scale: CGFloat, mode: CaptureMode) {
        self.place = place
        self.windows = windows
        self.scale = scale
        self.mode = mode
    }

    private var bounds: CGRect { CGRect(origin: .zero, size: place.size) }

    // MARK: 범위 고르기

    func window(at p: CGPoint) -> Window? { windows.first { $0.frame.contains(p) } }

    func dragged(from a: CGPoint, to b: CGPoint) {
        guard phase == .picking, mode == .area else { return }
        drag = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)).intersection(bounds).integral
    }

    func released(at p: CGPoint) {
        guard phase == .picking else { return }
        switch mode {
        case .area:
            guard let r = drag, r.width >= 60, r.height >= 60 else { drag = nil; return }
            begin(.area(r), r)
        case .window:
            if let w = window(at: p) { begin(.window(w.id), w.frame) }
        case .screen:
            begin(.area(bounds), bounds)
        }
    }

    private func begin(_ t: CaptureTarget, _ r: CGRect) {
        target = r
        phase = .recording
        onStart(t)
    }

    // MARK: 찍기와 다듬기

    func progress(_ p: CaptureStream.Progress) {
        guard phase == .recording else { return }
        if length != p.length { length = p.length }
        if step != p.step { step = p.step }
        if scrolled != p.scrolled { scrolled = p.scrolled }
        if let t = p.thumb { thumb = t }
    }

    func finish() {
        guard phase == .recording else { return }
        phase = .finishing
        onFinish()
    }

    func finished(_ r: ScrollStitcher.Result) {
        cut = CaptureCut(top: r.keep.lowerBound, bottom: r.keep.upperBound)
        upward = r.upward
        image = r.image
        phase = .trimming
    }

    /// 다듬은 그림을 남긴다. file이면 파일과 클립보드에, 아니면 클립보드에만
    func save(file: Bool) {
        guard phase == .trimming, let image,
              let part = image.cropping(to: CGRect(x: 0, y: cut.top, width: image.width, height: cut.bottom - cut.top)) else { return }
        phase = .saving
        onSave(part, file)
    }

    /// 덮개 창이 받은 키. 처리했으면 true
    func key(_ code: UInt16) -> Bool {
        switch code {
        case 53: onClose(); return true   // Esc
        case 36, 76:   // Return
            guard phase == .trimming else { return false }
            save(file: true)
            return true
        default: return false
        }
    }
}
