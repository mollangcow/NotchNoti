// CalcOverlay.swift: 화면 계산기의 덮개 창: 어두워진 화면, 숫자 테두리, 숫자 곁의 수식 버튼, 위쪽의 계산식 카드(2026-12-30 상우님 시안 A)

import Cocoa
import SwiftUI

/// 화면 하나를 덮는 창. 다른 앱을 앞으로 가져오지 않으면서 키보드를 받는다.
final class CalcPanel: NSPanel {
    let session: CalcSession

    init(session: CalcSession, frame: CGRect) {
        self.session = session
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        canHide = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)   // 노치 창(+3) 바로 위
        collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        contentView = FirstMouseHostingView(rootView: CalcOverlayView(session: session))
        setFrame(frame, display: true)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }

    override func keyDown(with e: NSEvent) {
        if !session.key(e.keyCode, e.characters ?? "", command: false) { super.keyDown(with: e) }
    }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard e.modifierFlags.contains(.command) else { return super.performKeyEquivalent(with: e) }
        return session.key(e.keyCode, e.charactersIgnoringModifiers ?? "", command: true) || super.performKeyEquivalent(with: e)
    }
}

struct CalcOverlayView: View {
    @ObservedObject var session: CalcSession
    @State private var shown = false
    private let accent = Color.orange

    var body: some View {
        let size = session.place.size
        ZStack(alignment: .topLeading) {
            Image(decorative: session.image, scale: 1).resizable().frame(width: size.width, height: size.height)
            boxes
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active(let p) = phase { setHover(session.number(at: p)) } else { setHover(nil) }
                }
                .gesture(SpatialTapGesture().onEnded { v in
                    if let i = session.number(at: v.location) { withAnimation(.easeOut(duration: 0.12)) { session.pick(i) } }
                })
            if let f = session.opsFrame {
                CalcOpsBar { op in withAnimation(.easeOut(duration: 0.12)) { session.press(op) } }
                    .frame(width: f.width, height: f.height)
                    .offset(x: f.minX, y: f.minY)
                    .transition(.opacity)
            }
            CalcCard(session: session)
                .offset(x: session.place.card.minX, y: session.place.card.minY)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .opacity(shown ? 1 : 0)
        .onAppear { withAnimation(.easeOut(duration: 0.15)) { shown = true } }
    }

    private func setHover(_ i: Int?) { if session.hover != i { session.hover = i } }

    /// 숫자 자리만 남기고 어둡게, 숫자마다 테두리. 고른 숫자는 주황으로 채운다.
    private var boxes: some View {
        Canvas { g, size in
            var edges = Path()
            for i in session.numbers.indices {
                edges.addPath(Path(roundedRect: session.rect(i), cornerRadius: 4))
            }
            // 겹친 자리가 다시 어두워지지 않게, 덮은 뒤 숫자 자리를 지운다
            g.drawLayer { l in
                l.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black.opacity(0.42)))
                l.blendMode = .destinationOut
                l.fill(edges, with: .color(.black))
            }
            g.stroke(edges, with: .color(accent.opacity(0.75)), lineWidth: 1)
            for i in session.picked where session.numbers.indices.contains(i) {
                let p = Path(roundedRect: session.rect(i), cornerRadius: 4)
                g.fill(p, with: .color(accent.opacity(0.45)))
                g.stroke(p, with: .color(accent), lineWidth: 2)
            }
            if let h = session.hover, session.numbers.indices.contains(h) {
                g.stroke(Path(roundedRect: session.rect(h).insetBy(dx: -1.5, dy: -1.5), cornerRadius: 5.5), with: .color(accent), lineWidth: 3)
            }
        }
    }
}

/// 숫자 곁에 뜨는 + − × ÷
struct CalcOpsBar: View {
    let press: (CalcOp) -> Void
    var body: some View {
        HStack(spacing: 4) {
            ForEach(CalcOp.allCases, id: \.self) { op in CalcRoundButton(symbol: op.symbol, size: 32) { press(op) } }
        }
        .padding(5)
        .background(Capsule().fill(Color(white: 0.11)).shadow(color: .black.opacity(0.35), radius: 8, y: 3))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14)))
    }
}

/// 옅은 원 배경의 버튼. 마우스를 올리면 밝아진다.
struct CalcRoundButton: View {
    let symbol: String
    let size: CGFloat
    var enabled = true
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.white.opacity(hovering ? 0.3 : 0.14)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h && enabled } }
    }
}

/// 위쪽 계산식 카드: 식(작은 글씨)과 답(큰 글씨), 복사, 닫기
struct CalcCard: View {
    @ObservedObject var session: CalcSession

    var body: some View {
        let p = session.place, f = p.card, calc = session.calc
        let shape = NotchShape(top: p.hasNotch ? FormStyle.notch.inlineEar : 0, bottom: p.hasNotch ? 22 : f.height / 2, island: !p.hasNotch)
        HStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if session.reading, calc == ScreenCalc() {
                    ProgressView().controlSize(.small).environment(\.colorScheme, .dark)
                } else if !session.reading, session.numbers.isEmpty, calc == ScreenCalc() {
                    Text("숫자를 찾지 못함").font(.system(size: 13)).foregroundStyle(Color.white.opacity(0.65))
                } else {
                    if !calc.formula.isEmpty {
                        Text(verbatim: calc.formula).font(.system(size: 13)).foregroundStyle(Color.white.opacity(0.65))
                            .layoutPriority(0)
                    }
                    if calc.failed {
                        Text("0으로 나눌 수 없음").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.orange)
                    } else if !calc.main.isEmpty {
                        Text(verbatim: calc.main).font(.system(size: 22, weight: .semibold)).foregroundStyle(Color.orange)
                            .layoutPriority(1)
                    }
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            Spacer(minLength: 4)
            CalcRoundButton(symbol: session.copied ? "checkmark" : "doc.on.doc", size: 28, enabled: calc.result != nil) { session.copy() }
                .accessibilityLabel(Text("복사"))
            CalcRoundButton(symbol: "xmark", size: 28) { session.onClose() }
                .accessibilityLabel(Text("닫기"))
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .frame(width: f.width, height: p.hasNotch ? CalcPlace.rowHeight : f.height)
        .frame(height: f.height, alignment: .bottom)
        .background(shape.fill(Color.black).padding(.horizontal, -NotchShape.earWidth(p.hasNotch ? FormStyle.notch.inlineEar : 0)))
        .contentShape(Rectangle())
    }
}
