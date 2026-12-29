// tools/check-frames.swift: 자체 점검의 "화면 점검" 단계. 데모가 찍은 스냅숏(노치 창 전체, 투명 바탕)에서
// 검은 모양이 정해진 범위 안에 있는지 픽셀로 확인한다. tools/selfcheck.sh가 부른다.
//
// 사용: swift tools/check-frames.swift <스냅숏 폴더> <로그 파일> inline=<그림,…> same=<그림,그림> dash=<그림,…>
//   inline: 인라인 장면. 노치는 모양이 노치 높이 안에, 아일랜드는 메뉴 막대 안(위아래 여백 사이)에 들어가야 한다.
//           (2026-12-07: 노치 커버가 10pt 내려가 노치 아래로 삐져나왔다)
//   same:   두 장면의 모양 폭이 같아야 한다(대시보드가 열린 채 알림이 와도 대시보드 폭 그대로).
//   room:   인라인 장면이 메뉴 막대에 남은 자리(가운데에서 왼쪽,오른쪽 pt) 안에 있고 오른쪽 끝에 붙어 있어야 한다(가운데 두고도 들어가면 가운데).
//   peek:   살짝 펼침 알림. 위치, 폭, 높이, 가장자리 여백이 디자인 값(PeekMetrics)과 맞아야 한다.
//   dash:   대시보드 장면. 모양 폭이 대시보드 폭(480pt, 노치는 위쪽 귀만큼 더)이어야 한다.
// 인라인 장면은 내용(아이콘, 글자)이 모양의 왼쪽·오른쪽 끝에서 2pt 넘게 떨어져 있는지도 본다(가장자리 여백, edges=off면 생략).
// 내용이 오른쪽으로 밀려 잘리면 끝에 닿는다(2026-12-08: 아일랜드 한/A, 마이크·헤드셋이 오른쪽으로 밀려 잘렸다).
// 모양 밖으로 넘친 내용은 스냅숏에서 잘려 보이지 않으므로, 그런 버그(노치 커버가 내려간 것 등)는 논리 점검이 맡는다.
// 노치 크기, 창 크기, 노치 여부는 데모 로그의 "노치 배치:" 줄에서 읽는다. 결과는 한 줄씩 "[화면] 통과|실패 …".

import AppKit

let a = CommandLine.arguments
guard a.count >= 3 else { print("사용: check-frames.swift <폴더> <로그> inline=… same=… dash=…"); exit(2) }
let dir = a[1], logPath = a[2]
var opts: [String: [String]] = [:]
// "s*"처럼 끝이 *인 이름은 폴더 안에서 그렇게 시작하는 그림 모두(겹친 동작 장면의 연속 스냅숏)
let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".png") }.sorted()
for o in a.dropFirst(3) {
    let kv = o.split(separator: "=", maxSplits: 1).map(String.init)
    guard kv.count == 2 else { continue }
    opts[kv[0]] = kv[1].split(separator: ",").map(String.init).flatMap { name -> [String] in
        guard name.hasSuffix("*") else { return [name] }
        let prefix = String(name.dropLast())
        return files.filter { $0.hasPrefix(prefix) }.map { String($0.dropLast(4)) }
    }
}

// "노치 배치: 화면 (2560.0, 1440.0) 노치 (83.0, 26.0) (실제 노치=false) 창 (519.0, 592.0)"
let logText = (try? String(contentsOfFile: logPath, encoding: .utf8)) ?? ""
guard let line = logText.split(separator: "\n").first(where: { $0.contains("노치 배치: 화면") }) else {
    print("[화면] 실패 로그에 노치 배치 줄이 없음: \(logPath)"); exit(1)
}
/// key(여는 괄호까지)에 바로 이어지는 "(a, b)"의 숫자들
func nums(after key: String) -> [Double] {
    guard let r = line.range(of: key) else { return [] }
    let rest = line[r.upperBound...]
    guard let c = rest.firstIndex(of: ")") else { return [] }
    return rest[..<c].split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
}
let notch = nums(after: ") 노치 ("), panel = nums(after: " 창 (")
let hasNotch = line.contains("실제 노치=true")
guard notch.count == 2, panel.count == 2 else { print("[화면] 실패 노치 배치 줄을 읽지 못함: \(line)"); exit(1) }
// 아일랜드 위 여백: 로그의 "위 여백 (3.0)"(없으면 예전 값 2)
let gap = hasNotch ? 0.0 : (nums(after: " 위 여백 (").first ?? 2.0)
let dashboardWidth = 480.0
let ear = hasNotch ? 10 * 1.264 : 0.0       // 대시보드 위쪽 귀(NotchShape.earWidth(10))

var failures = 0
func report(_ ok: Bool, _ name: String, _ detail: String) {
    if !ok { failures += 1 }
    print("[화면] \(ok ? "통과" : "실패") \(name): \(detail)")
}

/// 그림 한 장의 픽셀(RGBA 8비트, 알파를 곱하지 않은 값). 한 번에 메모리로 읽어 두고 여러 검사가 같이 쓴다.
/// (예전에는 픽셀마다 colorAt을 불러, 연속 스냅숏 한 폴더에 20초 넘게 걸렸다. 2026-12-29에 같은 그림으로 결과가 같은 것을 확인하고 바꿨다)
final class Frame {
    let w: Int, h: Int, scale: Double
    private let px: UnsafeMutablePointer<UInt8>, row: Int, samples: Int, premultiplied: Bool
    private let rep: NSBitmapImageRep
    init?(_ name: String) {
        let path = (dir as NSString).appendingPathComponent(name.hasSuffix(".png") ? name : name + ".png")
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)), let r = NSBitmapImageRep(data: data),
              r.bitsPerSample == 8, r.samplesPerPixel == 4, !r.isPlanar, !r.bitmapFormat.contains(.alphaFirst), let p = r.bitmapData else { return nil }
        rep = r; w = r.pixelsWide; h = r.pixelsHigh; px = p; row = r.bytesPerRow; samples = 4
        premultiplied = !r.bitmapFormat.contains(.alphaNonpremultiplied)
        scale = Double(r.pixelsWide) / panel[0]
    }
    @inline(__always) func opaque(_ x: Int, _ y: Int) -> Bool { px[y * row + x * samples + 3] > 127 }
    /// 내용(밝거나 색이 있는 픽셀)인지: 가장 밝은 색 성분이 0.35를 넘음. 기준 근처의 픽셀(음소거한 볼륨 막대 등)은 화면 색 공간으로
    /// 바꾸면 기준을 넘나들어, 그런 픽셀만 colorAt으로 정확히 읽는다.
    @inline(__always) func bright(_ x: Int, _ y: Int) -> Bool {
        let i = y * row + x * samples, m = Double(max(px[i], px[i + 1], px[i + 2]))
        let v = premultiplied ? m / Double(max(px[i + 3], 1)) : m / 255
        if v < 0.2 { return false }
        if v > 0.55 { return true }
        guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return false }
        return max(c.redComponent, c.greenComponent, c.blueComponent) > 0.35
    }
    /// 불투명 픽셀(알파 > 0.5)이 차지하는 영역(픽셀)
    lazy var box: (minX: Int, maxX: Int, minY: Int, maxY: Int, scale: Double)? = {
        var minX = Int.max, maxX = -1, minY = Int.max, maxY = -1
        for y in 0..<h {
            var l = 0
            while l < w, !opaque(l, y) { l += 1 }
            guard l < w else { continue }
            var r = w - 1
            while !opaque(r, y) { r -= 1 }
            minX = min(minX, l); maxX = max(maxX, r); minY = min(minY, y); maxY = y
        }
        return maxX >= 0 ? (minX, maxX, minY, maxY, scale) : nil
    }()
}
var frames: [String: Frame] = [:]
func frame(_ name: String) -> Frame? {
    if let f = frames[name] { return f }
    let f = Frame(name)
    frames[name] = f
    return f
}
func bbox(_ name: String) -> (minX: Int, maxX: Int, minY: Int, maxY: Int, scale: Double)? { frame(name)?.box }

/// 모양 가운데 높이 띠에서 밝거나 색이 있는 픽셀(내용)의 왼쪽·오른쪽 끝(픽셀). 검은 모양 바탕은 내용으로 치지 않는다.
func contentSpan(_ name: String, _ b: (minX: Int, maxX: Int, minY: Int, maxY: Int, scale: Double)) -> (minX: Int, maxX: Int)? {
    guard let f = frame(name) else { return nil }
    let mid = (b.minY + b.maxY) / 2, half = max(1, (b.maxY - b.minY) / 4)
    var lo = Int.max, hi = -1
    for y in max(0, mid - half)...min(f.h - 1, mid + half) {
        for x in b.minX...b.maxX where f.opaque(x, y) && f.bright(x, y) { lo = min(lo, x); hi = max(hi, x) }
    }
    return hi >= 0 ? (lo, hi) : nil
}

let form = hasNotch ? "노치" : "아일랜드(알약 \(Int(notch[1]))pt)"
for f in opts["inline"] ?? [] {
    guard let b = bbox(f) else { report(false, "\(form) \(f)", "그림이 없거나 비어 있음"); continue }
    let s = b.scale
    let top = Double(b.minY) / s, bottom = Double(b.maxY + 1) / s
    let allowedTop = gap - 0.5, allowedBottom = gap + notch[1] + 0.5
    let ok = top >= allowedTop && bottom <= allowedBottom
    report(ok, "\(form) \(f) 세로 범위", String(format: "%.1f~%.1fpt (허용 %.1f~%.1fpt)", top, bottom, max(0, allowedTop), allowedBottom))
    let width = Double(b.maxX - b.minX + 1) / s
    report(width <= panel[0] + 0.5, "\(form) \(f) 폭", String(format: "%.1fpt (창 %.0fpt 안)", width, panel[0]))
    // 겹친 동작 장면(edges=off)은 전환 중간 모습이라 새 내용이 늘어나는 모양보다 먼저 제자리에 와 잠깐 끝이 잘려 보인다. 멈춘 장면만 본다.
    if opts["edges"]?.first != "off", let c = contentSpan(f, b) {
        let left = Double(c.minX - b.minX) / s, right = Double(b.maxX - c.maxX) / s
        report(left >= 2 && right >= 2, "\(form) \(f) 가장자리 여백", String(format: "왼쪽 %.1fpt, 오른쪽 %.1fpt (2pt 이상)", left, right))
    }
}
// room=<왼쪽>,<오른쪽>: 화면 가운데에서 쓸 수 있는 자리(--fake-bar-room). 메뉴 막대 아이콘을 피해 그 안에 있어야 한다(2026-12-29).
if let r = opts["room"]?.compactMap(Double.init), r.count == 2 {
    for f in (opts["inline"] ?? []) + (opts["peek"] ?? []) {
        guard let b = bbox(f) else { report(false, "\(form) \(f)", "그림이 없거나 비어 있음"); continue }
        let left = panel[0] / 2 - Double(b.minX) / b.scale, right = Double(b.maxX + 1) / b.scale - panel[0] / 2
        report(left <= r[0] + 0.5 && right <= r[1] + 0.5 && (right >= r[1] - 2 || abs(left - right) <= 1), "\(form) \(f) 메뉴 막대 자리",
               String(format: "왼쪽 %.1fpt, 오른쪽 %.1fpt (자리 %.0f, %.0fpt, 오른쪽 끝은 자리 끝에)", left, right, r[0], r[1]))
    }
}
if let pair = opts["same"], pair.count == 2, let b1 = bbox(pair[0]), let b2 = bbox(pair[1]) {
    let w1 = Double(b1.maxX - b1.minX + 1) / b1.scale, w2 = Double(b2.maxX - b2.minX + 1) / b2.scale
    report(abs(w1 - w2) <= 1, "\(form) \(pair[0])와 \(pair[1]) 폭 같음", String(format: "%.1f / %.1fpt", w1, w2))
} else if opts["same"] != nil {
    report(false, "\(form) 폭 비교", "그림이 없음")
}
// 살짝 펼침 알림: 노치는 윗변에 붙어 노치보다 60pt 넓고, 아일랜드는 알약 자리에서 11pt 내려온 360pt 카드. 내용은 모서리에 걸리지 않게 띄운다.
for f in opts["peek"] ?? [] {
    guard let b = bbox(f) else { report(false, "\(form) \(f)", "그림이 없거나 비어 있음"); continue }
    let s = b.scale, top = Double(b.minY) / s, height = Double(b.maxY - b.minY + 1) / s, width = Double(b.maxX - b.minX + 1) / s
    let wantTop = hasNotch ? 0 : gap + 11, want = hasNotch ? notch[0] + 60 : 360, side = opts["room"] != nil
    report(abs(top - wantTop) <= 0.6, "\(form) \(f) 살짝 펼침 위치", String(format: "위에서 %.1fpt (%.1fpt)", top, wantTop))
    report(side ? width >= 259 && width <= want + 1 : width >= want - 1 && width <= want + ear * 2 + 1, "\(form) \(f) 살짝 펼침 폭", String(format: "%.1fpt (%.0fpt)", width, want))
    report(height >= 50 && height <= (hasNotch ? notch[1] : 0) + 84, "\(form) \(f) 살짝 펼침 높이", String(format: "%.1fpt", height))
    if let c = contentSpan(f, b) {
        let left = Double(c.minX - b.minX) / s, right = Double(b.maxX - c.maxX) / s
        report(left >= 10 && right >= 10, "\(form) \(f) 살짝 펼침 여백", String(format: "왼쪽 %.1fpt, 오른쪽 %.1fpt (10pt 이상)", left, right))
    }
}
for f in opts["dash"] ?? [] {
    guard let b = bbox(f) else { report(false, "\(form) \(f)", "그림이 없거나 비어 있음"); continue }
    let width = Double(b.maxX - b.minX + 1) / b.scale
    // 노치는 위쪽 귀가 양옆으로 튀어나오는데, 귀 끝은 가늘어 불투명 픽셀로 잡히지 않는 부분이 있어 범위로 본다
    let lo = dashboardWidth - 1, hi = dashboardWidth + ear * 2 + 1
    report(width >= lo && width <= hi, "\(form) \(f) 대시보드 폭", String(format: "%.1fpt (허용 %.0f~%.0fpt)", width, lo, hi))
}
exit(failures == 0 ? 0 : 1)
