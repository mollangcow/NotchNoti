// tools/make-icon.swift: 앱 아이콘(1024×1024 PNG)을 그린다.
// 사용: swift tools/make-icon.swift <출력.png>  (그 뒤 크기별로 줄여 iconutil -c icns로 AppIcon.icns를 만든다)
// 모양(2026-12-06 사용자 결정): 플랫 스타일. 어두운 회색 둥근 사각형 위쪽 가운데에 검은 노치 하나.
// 그라데이션, 그림자, 광택 없이 단색 면만 쓴다.
import AppKit

let out = CommandLine.arguments.dropFirst().first ?? "AppIcon.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func rgb(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: 1)
}

// 몸통: macOS 아이콘 격자(1024 안에 824, 모서리 185)
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
rgb(0x3A3A3C).setFill()
bodyPath.fill()

// 노치: 윗변에 붙고 아래 두 모서리만 둥근 검은 면(위쪽은 몸통 밖으로 넘겨 몸통 모양으로 자른다)
let nw: CGFloat = 460, nh: CGFloat = 210, r: CGFloat = 96
bodyPath.addClip()
rgb(0x000000).setFill()
NSBezierPath(roundedRect: NSRect(x: 512 - nw / 2, y: body.maxY - nh, width: nw, height: nh + r), xRadius: r, yRadius: r).fill()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("아이콘: \(out)")
