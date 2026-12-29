// NotchController+Dev.swift: 노치 제어 중 데모와 점검용 동작

import Cocoa
import SwiftUI
import Combine
import CoreAudio

extension NotchController {
    // MARK: 데모·진단

    /// 데모 확인용: 마우스를 올리고 내린 것처럼 동작시킨다.
    func simulateHover(_ inside: Bool) { hovered(inside, immediate: true) }

    /// 점검용: 떠 있는 볼륨, 입력 소스 표시를 바로 끝낸다(1.5초를 기다리지 않게)
    func endHUD() {
        hudUntil = .distantPast
        refresh()
    }

    /// 점검용: 지금 화면에 보이는 모양(불투명한 영역)의 범위. 창 위쪽 80pt를 1배로 그려 잰다. 모양이 멈췄는지 볼 때 쓴다.
    func shownBox() -> CGRect {
        guard let v = panel.contentView, let layer = v.layer else { return .zero }
        let size = v.bounds.size, top = min(size.height, 80), w = Int(size.width), h = Int(top)
        var px = [UInt8](repeating: 0, count: w * h)
        return px.withUnsafeMutableBytes { buf -> CGRect in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return .zero }
            if !layer.isGeometryFlipped && !v.isFlipped { ctx.translateBy(x: 0, y: -(size.height - top)) }
            else { ctx.translateBy(x: 0, y: top); ctx.scaleBy(x: 1, y: -1) }
            (layer.presentation() ?? layer).render(in: ctx)
            var box = CGRect.null
            for y in 0..<h {
                guard let l = (0..<w).first(where: { buf[y * w + $0] > 127 }), let r = (0..<w).last(where: { buf[y * w + $0] > 127 }) else { continue }
                box = box.union(CGRect(x: l, y: y, width: r - l + 1, height: 1))
            }
            return box
        }
    }

    /// 데모 확인용: 노치 창의 현재 모습을 PNG로 저장한다(화면 녹화 권한 없이 동작).
    /// 전환 중에도 실제로 화면에 보이는 값(애니메이션 중간값)으로 찍으려고, 레이어의 표시용 사본(presentation)을 그린다.
    /// cacheDisplay는 애니메이션 중간값을 반영하지 않아, 겹친 동작 점검에서 전환 중 모습이 멈춰 있거나 비어 보였다(2026-12-07).
    func snapshot(to path: String) {
        guard let v = panel.contentView else { return }
        let scale = panel.backingScaleFactor
        let size = v.bounds.size
        // --snap-top <pt>: 창 위쪽 그만큼만 그린다(인라인 점검용). 창 전체를 0.04초마다 그리면 메인 스레드가 밀려
        // 애니메이션이 제때 진행되지 못하고 그림이 실제 상태보다 늦게 따라갔다.
        let top = min(size.height, LaunchOptions.snapTop.first.flatMap(Double.init).map { CGFloat($0) } ?? size.height)
        if let layer = v.layer {
            let w = Int(size.width * scale), h = Int(top * scale)
            if let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.scaleBy(x: scale, y: scale)
                if !layer.isGeometryFlipped && !v.isFlipped { ctx.translateBy(x: 0, y: -(size.height - top)) }
                else { ctx.translateBy(x: 0, y: top); ctx.scaleBy(x: 1, y: -1) }
                (layer.presentation() ?? layer).render(in: ctx)
                if let img = ctx.makeImage() {
                    try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                    log("스냅샷 저장: \(path) (표시 \(model.inline), HUD \(model.hud.kind), 대시보드 \(model.dashboard))")
                    return
                }
            }
        }
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        log("스냅샷 저장: \(path)")
    }
}
