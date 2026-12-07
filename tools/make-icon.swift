// tools/make-icon.swift: 앱 아이콘(1024×1024 PNG)을 그린다.
// 사용: swift tools/make-icon.swift <출력.png>  (그 뒤 크기별로 줄여 iconutil -c icns로 AppIcon.icns를 만든다)
// 모양(2026-12-07 사용자 결정): macOS 26 아이콘 스타일. SplitBar 같은 다른 앱 아이콘과 같은 몸통(1024 안에 745, 둥근 모서리)에
// 하늘색에서 파랑으로 가는 옅은 그라데이션, 약한 반사광, 그늘, 테두리 빛. 위쪽 가운데에 검은 노치 하나(아래 모서리는 스쿼클).
// 그림자와 그라데이션은 약하게 둔다(진하면 보기 싫다고 함).
import AppKit
// 시안: macOS 26 아이콘 스타일(파란 그라데이션 몸통, 옅은 흰 테두리, 그림자) + 위쪽 가운데 노치
// 사용: swift make.swift <출력.png> <black|blue>
let a = CommandLine.arguments
let out = a.count > 1 ? a[1] : "AppIcon.png", variant = "black"
let S: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((h >> 16) & 0xff) / 255, green: CGFloat((h >> 8) & 0xff) / 255, blue: CGFloat(h & 0xff) / 255, alpha: a)
}
/// Apple식 부드러운 모서리 사각형
func squircle(_ r: CGRect, _ radius: CGFloat, smoothing: CGFloat = 1.528, pull: CGFloat = 0.822) -> CGPath {
    let d = min(radius * smoothing, r.width / 2, r.height / 2), k = pull
    let p = CGMutablePath()
    func corner(_ a: CGPoint, _ c: CGPoint, _ z: CGPoint) {
        p.addCurve(to: z, control1: CGPoint(x: a.x + (c.x - a.x) * k, y: a.y + (c.y - a.y) * k),
                   control2: CGPoint(x: z.x + (c.x - z.x) * k, y: z.y + (c.y - z.y) * k))
    }
    p.move(to: CGPoint(x: r.minX + d, y: r.minY))
    p.addLine(to: CGPoint(x: r.maxX - d, y: r.minY)); corner(CGPoint(x: r.maxX - d, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.minY + d))
    p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - d)); corner(CGPoint(x: r.maxX, y: r.maxY - d), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.maxX - d, y: r.maxY))
    p.addLine(to: CGPoint(x: r.minX + d, y: r.maxY)); corner(CGPoint(x: r.minX + d, y: r.maxY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY - d))
    p.addLine(to: CGPoint(x: r.minX, y: r.minY + d)); corner(CGPoint(x: r.minX, y: r.minY + d), CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.minX + d, y: r.minY))
    p.closeSubpath()
    return p
}
// SplitBar(macOS 26 아이콘)와 같은 몸통: 1024 안에 745, 모서리는 폭의 22.4%
let body = CGRect(x: 137, y: 147, width: 745, height: 745)
/// 초타원(|x|^n + |y|^n = 1) 몸통: macOS 아이콘 모양에 가깝다
func superellipse(_ r: CGRect, n: CGFloat) -> CGPath {
    let p = CGMutablePath(), cx = r.midX, cy = r.midY, a = r.width / 2, b = r.height / 2
    for i in 0...720 {
        let t = CGFloat(i) / 720 * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = cx + a * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n), y = cy + b * (s < 0 ? -1 : 1) * pow(abs(s), 2 / n)
        if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
    }
    p.closeSubpath()
    return p
}
// 모서리: 변은 곧고 모서리가 큰 둥근 사각형(SplitBar와 같은 인상). 반지름 = 몸통 폭의 24.5%, 부드럽게 1.1배
let bodyPath = squircle(body, 745 * 0.245, smoothing: 1.1, pull: 0.62)
// 그림자
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 24, color: rgb(0x0A2A66, 0.18))
ctx.addPath(bodyPath); ctx.setFillColor(rgb(0x5B95F0)); ctx.fillPath()
ctx.restoreGState()
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
func grad(_ cols: [CGColor], _ locs: [CGFloat]) -> CGGradient { CGGradient(colorsSpace: cs, colors: cols as CFArray, locations: locs)! }
// 1) 몸통 바탕: 위에서 아래로 밝은 하늘색 → 짙은 파랑(빛이 위에서 온다)
ctx.saveGState()
ctx.addPath(bodyPath); ctx.clip()
ctx.drawLinearGradient(grad([rgb(0x9CC4FB), rgb(0x6FA4F5), rgb(0x4A84EC)], [0, 0.55, 1]),
                       start: CGPoint(x: S / 2, y: body.maxY), end: CGPoint(x: S / 2, y: body.minY), options: [])
// 2) 볼록한 면: 가운데 위쪽이 가장 밝고 가장자리로 갈수록 어두워지는 둥근 빛
ctx.drawRadialGradient(grad([rgb(0xFFFFFF, 0.16), rgb(0xFFFFFF, 0.0)], [0, 1]),
                       startCenter: CGPoint(x: S / 2 - 60, y: body.maxY - 150), startRadius: 0,
                       endCenter: CGPoint(x: S / 2 - 60, y: body.maxY - 150), endRadius: 560, options: [])
// 3) 아래쪽 그늘(면이 둥글게 꺾여 내려가는 느낌)
ctx.drawLinearGradient(grad([rgb(0x0A2A70, 0.0), rgb(0x0A2A70, 0.10)], [0, 1]),
                       start: CGPoint(x: S / 2, y: body.midY), end: CGPoint(x: S / 2, y: body.minY), options: [])
// 4) 안쪽 그림자: 몸통 바깥을 그림자와 함께 채워 가장자리 안쪽에 옅은 어둠을 만든다(아래쪽이 더 짙게)
ctx.saveGState()
let outer = CGMutablePath(); outer.addRect(body.insetBy(dx: -200, dy: -200)); outer.addPath(bodyPath)
ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 22, color: rgb(0x08245E, 0.22))
ctx.addPath(outer); ctx.setFillColor(rgb(0x08245E)); ctx.fillPath(using: .evenOdd)
ctx.restoreGState()
// 5) 노치: 몸통 위에 드리운 그림자 + 유리 같은 면
let nw: CGFloat = 745 * 0.44, nh: CGFloat = 745 * 0.18, nr: CGFloat = 745 * 0.085
let notch = CGRect(x: S / 2 - nw / 2, y: body.maxY - nh, width: nw, height: nh + nr)
// 노치 아래 두 모서리는 Apple식 부드러운 모서리(스쿼클). 위쪽 모서리는 몸통 위로 넘어가 잘린다
let notchPath = squircle(notch, nr)
let blue = variant == "blue"
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 16, color: rgb(0x061C4F, 0.22))
ctx.addPath(notchPath); ctx.setFillColor(blue ? rgb(0x1A4FCF) : rgb(0x08090D)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(notchPath); ctx.clip()
// 노치 면: 위는 깊게, 아래로 갈수록 살짝 밝게(유리 두께)
ctx.drawLinearGradient(grad(blue ? [rgb(0x123DAE), rgb(0x2C66E6)] : [rgb(0x050507), rgb(0x14161C)], [0, 1]),
                       start: CGPoint(x: S / 2, y: body.maxY), end: CGPoint(x: S / 2, y: body.maxY - nh), options: [])
// 노치 아래 모서리를 따라 도는 가는 빛(유리 가장자리)
ctx.addPath(notchPath); ctx.setStrokeColor(rgb(0xFFFFFF, blue ? 0.3 : 0.16)); ctx.setLineWidth(4); ctx.strokePath()
// 노치 윗면 반사(가운데 위쪽이 옅게 빛난다)
ctx.drawRadialGradient(grad([rgb(0xFFFFFF, blue ? 0.18 : 0.08), rgb(0xFFFFFF, 0)], [0, 1]),
                       startCenter: CGPoint(x: S / 2, y: body.maxY - nh * 0.45), startRadius: 0,
                       endCenter: CGPoint(x: S / 2, y: body.maxY - nh * 0.45), endRadius: nw * 0.55, options: [])
ctx.restoreGState()
ctx.restoreGState()
// 6) 테두리 빛: 위쪽 가장자리는 밝게, 아래로 갈수록 옅게(빛이 위에서 비친다)
ctx.saveGState()
ctx.addPath(bodyPath); ctx.setLineWidth(6); ctx.replacePathWithStrokedPath(); ctx.clip()
ctx.drawLinearGradient(grad([rgb(0xFFFFFF, 0.6), rgb(0xFFFFFF, 0.22), rgb(0xFFFFFF, 0.08)], [0, 0.45, 1]),
                       start: CGPoint(x: S / 2, y: body.maxY), end: CGPoint(x: S / 2, y: body.minY), options: [])
ctx.restoreGState()
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
