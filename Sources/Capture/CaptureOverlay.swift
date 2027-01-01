// CaptureOverlay.swift: 스크롤 캡처의 창 두 개: 화면을 덮는 창(범위 고르기, 찍는 자리 표시, 다듬기)과 위쪽의 카드

import Cocoa
import SwiftUI

/// 화면을 덮는 창. 찍는 동안에는 마우스와 키보드를 모두 아래 앱에 넘긴다.
final class CapturePanel: NSPanel {
    let session: CaptureSession
    private var takesKeys = true

    init(session: CaptureSession, frame: CGRect) {
        self.session = session
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        setUp(CaptureOverlayView(session: session), frame, above: 4)
    }

    override var canBecomeKey: Bool { takesKeys }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }

    func passThrough(_ on: Bool) {
        ignoresMouseEvents = on
        takesKeys = !on
        orderOut(nil)   // 쓰던 앱이 키보드를 다시 받게
        if on { orderFrontRegardless() } else { makeKeyAndOrderFront(nil) }
    }

    override func keyDown(with e: NSEvent) {
        if !session.key(e.keyCode) { super.keyDown(with: e) }
    }
}

/// 위쪽 카드의 창. 찍는 동안에도 버튼을 누를 수 있게 따로 둔다.
final class CaptureCardPanel: NSPanel {
    init(session: CaptureSession, screen: CGRect) {
        let c = session.place.card.insetBy(dx: -24, dy: 0)   // 노치에서 바깥으로 휘는 모서리 자리
        let f = CGRect(x: screen.minX + c.minX, y: screen.maxY - c.maxY, width: c.width, height: c.height)
        super.init(contentRect: f, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        setUp(CaptureCard(session: session).frame(width: c.width, height: c.height), f, above: 5)
    }
    override var canBecomeKey: Bool { false }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

private extension NSPanel {
    func setUp<V: View>(_ view: V, _ frame: CGRect, above: Int) {
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        canHide = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        animationBehavior = .none
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + above)   // 노치 창(+3) 위
        collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        contentView = FirstMouseHostingView(rootView: view)
        setFrame(frame, display: true)
    }
}

enum CaptureLook {
    static let accent = Color(red: 10 / 255, green: 132 / 255, blue: 1)
}

struct CaptureOverlayView: View {
    @ObservedObject var session: CaptureSession
    /// 표시한 자리와 세기(0이면 안 보임). 창에서 창으로는 미끄러지고, 없다가 생기면 그 자리에서 나타난다.
    @State private var hole = CGRect.zero
    @State private var strength = 0.0

    var body: some View {
        let size = session.place.size
        ZStack(alignment: .topLeading) {
            switch session.phase {
            case .picking, .recording: marks.transition(.opacity)
            case .finishing, .saving, .saved: EmptyView()
            case .trimming: CaptureTrimView(session: session).transition(.opacity)
            }
        }
        .animation(easeOutAnim(0.2), value: session.phase)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .opacity(session.open ? 1 : 0)
        .animation(easeOutAnim(0.15), value: session.open)
    }

    /// 지금 표시할 자리
    private var spot: CGRect? {
        if session.phase != .picking { return session.target }
        switch session.mode {
        case .area: return session.drag
        case .window: return session.hover?.frame
        case .screen: return CGRect(origin: .zero, size: session.place.size)
        }
    }

    /// 찍을 자리만 남기고 어둡게
    private var marks: some View {
        let picking = session.phase == .picking
        return CaptureMarks(hole: hole, strength: strength, dim: picking ? 0.4 : 0.3, tint: picking && session.mode == .window ? 0.22 : 0, picking: picking,
                            line: session.mode == .screen ? 3 : 2)
            .animation(easeOutAnim(0.15), value: session.phase)
            .contentShape(Rectangle())
            .onChange(of: spot, initial: true) { _, new in
                guard let new else { withAnimation(easeOutAnim(0.12)) { strength = 0 }; return }
                // 영역을 끄는 동안에는 마우스를 바로 따라간다
                if strength == 0 || session.mode == .area { hole = new }
                withAnimation(easeOutAnim(0.12)) { hole = new; strength = 1 }
            }
            .onContinuousHover { phase in
                guard session.phase == .picking else { return }
                (session.mode == .area ? NSCursor.crosshair : .arrow).set()
                var over: CaptureSession.Window?
                if case .active(let p) = phase, session.mode == .window { over = session.window(at: p) }
                if session.hover != over { session.hover = over }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { session.dragged(from: $0.startLocation, to: $0.location) }
                .onEnded { session.released(at: $0.location) })
    }
}

/// 어두운 덮개와 찍을 자리의 테두리. 자리와 밝기가 움직이며 바뀐다.
private struct CaptureMarks: View, Animatable {
    var hole: CGRect
    var strength: Double
    var dim: Double
    var tint: Double
    let picking: Bool
    let line: CGFloat

    var animatableData: AnimatablePair<CGRect.AnimatableData, AnimatablePair<Double, AnimatablePair<Double, Double>>> {
        get { AnimatablePair(hole.animatableData, AnimatablePair(strength, AnimatablePair(dim, tint))) }
        set {
            hole.animatableData = newValue.first
            strength = newValue.second.first
            dim = newValue.second.second.first
            tint = newValue.second.second.second
        }
    }

    var body: some View {
        let hole = hole, strength = strength, dim = dim, tint = tint
        Canvas { g, size in
            let full = CGRect(origin: .zero, size: size)
            g.drawLayer { l in
                l.fill(Path(full), with: .color(.black.opacity(dim)))
                l.blendMode = .destinationOut
                l.fill(Path(hole), with: .color(.black.opacity(strength)))
            }
            // 완전히 투명한 자리는 클릭이 아래 앱으로 지나가므로 옅게 칠한다
            if picking { g.fill(Path(hole), with: .color(.black.opacity(0.02))) }
            g.fill(Path(hole), with: .color(CaptureLook.accent.opacity(tint * strength)))
            let edge = hole.insetBy(dx: -1, dy: -1).intersection(full.insetBy(dx: 1.5, dy: 1.5))
            if !edge.isNull { g.stroke(Path(edge), with: .color(CaptureLook.accent.opacity(strength)), lineWidth: line) }
        }
    }
}

/// 다듬기: 긴 그림을 스크롤해 보면서, 누르거나 끌어 아래쪽(과 위쪽) 끝을 정한다
struct CaptureTrimView: View {
    @ObservedObject var session: CaptureSession
    @State private var position = ScrollPosition()
    @State private var grabsTop: Bool?
    private static let tile = 2000

    var body: some View {
        if let image = session.image {
            let size = session.place.size, y0 = session.place.card.maxY + 16, room = size.height - y0 - 24
            let w = min(CGFloat(image.width) / session.scale, size.width * 0.7), k = w / CGFloat(image.width)   // 그림 점 하나의 pt
            let h = CGFloat(image.height) * k, shown = min(room, h)
            ZStack(alignment: .top) {
                Color.black.opacity(0.72)
                ScrollView(.vertical) { strip(image, w, h, k) }
                    .scrollPosition($position)
                    .frame(width: w, height: shown)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .padding(.top, y0)
            }
            .onAppear { position.scrollTo(y: max(0, session.upward ? CGFloat(session.cut.top) * k - 60 : CGFloat(session.cut.bottom) * k - shown + 60)) }
        }
    }

    private func strip(_ image: CGImage, _ w: CGFloat, _ h: CGFloat, _ k: CGFloat) -> some View {
        let top = CGFloat(session.cut.top) * k, bottom = CGFloat(session.cut.bottom) * k
        return VStack(spacing: 0) {
            // 아주 긴 그림은 한 번에 그릴 수 없어 나누어 그린다(LazyVStack은 높이를 어림잡아 맨 아래가 어긋난다)
            ForEach(Array(stride(from: 0, to: image.height, by: Self.tile)), id: \.self) { y in
                let n = min(Self.tile, image.height - y)
                if let part = image.cropping(to: CGRect(x: 0, y: y, width: image.width, height: n)) {
                    Image(decorative: part, scale: 1).resizable().frame(width: w, height: CGFloat(n) * k)
                }
            }
        }
        .frame(width: w, height: h, alignment: .top)
        .overlay(alignment: .top) { Color.black.opacity(0.68).frame(height: top) }
        .overlay(alignment: .bottom) { Color.black.opacity(0.68).frame(height: max(0, h - bottom)) }
        .overlay(alignment: .top) { line.offset(y: min(max(0, top - 9), h - 18)) }
        .overlay(alignment: .top) { line.offset(y: min(max(0, bottom - 9), h - 18)) }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                // 선을 잡으면 그 선, 그 밖을 누르면 마지막에 스크롤한 쪽의 선
                let nearTop = abs(v.startLocation.y - top) < 20, nearBottom = abs(v.startLocation.y - bottom) < 20
                let isTop = grabsTop ?? (nearTop != nearBottom ? nearTop : session.upward)
                grabsTop = isTop
                session.cut.move(top: isTop, to: Int((v.location.y / k).rounded()), height: image.height)
            }
            .onEnded { _ in grabsTop = nil })
    }

    private var line: some View {
        ZStack {
            Rectangle().fill(CaptureLook.accent).frame(height: 2)
            Capsule().fill(CaptureLook.accent).frame(width: 44, height: 12)
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.85)))
        }
        .frame(height: 18)
    }
}

/// 위쪽 카드: 범위 고르기 → 길이와 완료 → 삭제, 복사, 저장. 노치나 알약 크기에서 펼쳐지고, 닫으면 그 크기로 줄어든다(알림 센터와 같은 곡선).
struct CaptureCard: View {
    @ObservedObject var session: CaptureSession
    @Namespace private var modes

    var body: some View {
        let p = session.place, f = p.card, open = session.open
        let ear = p.hasNotch ? FormStyle.notch.inlineEar : 0
        let w = open ? f.width : p.notch.width, h = open ? f.height : p.notch.height
        ZStack { content }
            .foregroundStyle(Color.white)
            .font(.system(size: 13, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.leading, 18)
            .padding(.trailing, 10)
            .frame(width: f.width, height: p.hasNotch ? CalcPlace.rowHeight : f.height)
            .frame(height: f.height, alignment: .bottom)
            .animation(open ? dashContentIn : easeOutAnim(0.1)) { $0.opacity(open ? 1 : 0) }
            .mask(alignment: .top) { RoundedRectangle(cornerRadius: min(22, h / 2)).frame(width: w, height: h) }
            .background(alignment: .top) {
                NotchShape(top: ear, bottom: p.hasNotch ? (open ? 22 : 10) : h / 2, island: !p.hasNotch)
                    .fill(Color.black)
                    .frame(width: w + NotchShape.earWidth(ear) * 2, height: h)
                    // 줄어든 뒤 아래에 있는 실제 알약이 자연스럽게 드러나게
                    .animation(open ? easeOutAnim(0.08) : easeOutAnim(0.12).delay(0.3 * animScale)) { $0.opacity(open ? 1 : 0) }
            }
            .contentShape(Rectangle())
            .frame(maxHeight: .infinity, alignment: .top)
            .onAppear { withAnimation(dashAnim) { session.open = true } }
    }

    private static let swap = AnyTransition.asymmetric(insertion: .opacity.animation(easeOutAnim(0.2).delay(0.1 * animScale)), removal: .opacity.animation(easeOutAnim(0.12)))

    @ViewBuilder private var content: some View {
        switch session.phase {
        case .picking:
            HStack(spacing: 8) {
                Text("스크롤 캡처")
                Spacer(minLength: 4)
                HStack(spacing: 8) {
                    ForEach(CaptureMode.allCases, id: \.self) { m in
                        CapturePill(title: m.title, symbol: m.symbol, on: session.mode == m, filled: false) { withAnimation(quickAnim) { session.mode = m } }
                            .matchedGeometryEffect(id: m, in: modes)
                    }
                }
                .background { Capsule().fill(CaptureLook.accent.opacity(0.85)).matchedGeometryEffect(id: session.mode, in: modes, isSource: false) }
                CalcRoundButton(symbol: "xmark", size: 28) { session.onClose() }.accessibilityLabel(Text("닫기"))
            }
            .transition(Self.swap)
        case .recording, .finishing:
            HStack(spacing: 8) {
                if let t = session.thumb {
                    Image(decorative: t, scale: 1).resizable().aspectRatio(contentMode: .fit).frame(width: 32, height: 34).transition(.opacity)
                }
                ZStack(alignment: .leading) { status }.animation(easeOutAnim(0.2), value: notice)
                Spacer(minLength: 4)
                ZStack(alignment: .trailing) {
                    if session.phase == .finishing {
                        ProgressView().controlSize(.small).environment(\.colorScheme, .dark).transition(.opacity)
                    } else {
                        HStack(spacing: 8) {
                            CapturePill(title: "취소") { session.onClose() }
                            CapturePill(title: "완료", on: true) { session.finish() }
                        }
                        .transition(.opacity)
                    }
                }
                .animation(easeOutAnim(0.2), value: session.phase)
            }
            .animation(easeOutAnim(0.2), value: session.thumb == nil)
            .transition(Self.swap)
        case .trimming:
            HStack(spacing: 8) {
                if let i = session.image { Text(verbatim: "\(i.width) × \((session.cut.bottom - session.cut.top).formatted()) px").monospacedDigit() }
                Spacer(minLength: 4)
                CapturePill(title: "삭제", symbol: "trash") { session.onClose() }
                CapturePill(title: "복사", symbol: "doc.on.doc") { session.save(file: false) }
                CapturePill(title: "저장", symbol: "square.and.arrow.down", on: true) { session.save(file: true) }
            }
            .transition(Self.swap)
        case .saving:
            ProgressView().controlSize(.small).environment(\.colorScheme, .dark)
                .frame(maxWidth: .infinity)
                .transition(Self.swap)
        case .saved(let file):
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.green)
                if file { Text("파일과 클립보드에 저장됨") } else { Text("클립보드에 복사됨") }
            }
            .frame(maxWidth: .infinity)
            .transition(Self.swap)
        }
    }

    private enum Notice { case lost, full, length, waiting }
    private var notice: Notice {
        session.step == .lost ? .lost : session.step == .full ? .full : session.scrolled ? .length : .waiting
    }

    @ViewBuilder private var status: some View {
        switch notice {
        case .lost: Text("이어지지 않음, 조금 되돌리세요").foregroundStyle(Color.orange).transition(Self.swap)
        case .full: Text("더 길게 찍을 수 없음").foregroundStyle(Color.orange).transition(Self.swap)
        case .length: Text(verbatim: "\(session.length.formatted()) px").monospacedDigit().transition(Self.swap)
        case .waiting: Text("스크롤하세요").transition(Self.swap)
        }
    }
}

struct CapturePill: View {
    let title: LocalizedStringKey
    var symbol: String?
    var on = false
    /// 켜진 배경을 직접 칠하는지(범위 버튼은 파란 배경 하나가 버튼 사이를 미끄러진다)
    var filled = true
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)) }
                Text(title).font(.system(size: 12, weight: .semibold))
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Capsule().fill(on && filled ? CaptureLook.accent.opacity(hovering ? 1 : 0.85) : Color.white.opacity(on ? 0 : hovering ? 0.28 : 0.14)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}
