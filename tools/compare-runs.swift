// tools/compare-runs.swift: 자체 점검 결과 두 번(변경 전, 변경 후)을 견주어 동작이 그대로인지 본다(리팩토링 확인용).
//
// 사용: tools/compare-runs.sh <변경 전 결과> <변경 후 결과> [<변경 전 결과 2> …]
//   결과는 tools/selfcheck.sh가 남긴 build/selfcheck/<시각> 폴더다.
//   - 화면: frames/ 아래 모든 스냅숏을 픽셀로 견준다. 하나라도 다르거나 빠지면 실패.
//   - 논리: selftest.log의 통과 개수가 같고 실패가 없어야 한다.
//   같은 동작으로 한 번 더 찍은 결과(<변경 전 결과 2> …)를 주면, 찍을 때마다 조금씩 다른 장면(전환 도중을 0.04초마다 찍은 장면,
//   흐르는 재생 시간, 파형 등)을 알아낸다. 변경 후 스냅숏이 기준 하나와 같거나, 기준끼리 달랐던 범위(사방 8px 여유) 안에서만
//   다르면 통과로 본다. 기준이 많을수록 그 범위를 잘 안다(동작을 바꾸지 않은 앞 단계의 결과도 기준으로 쓸 수 있다).
import AppKit

let a = CommandLine.arguments
guard a.count >= 3 else { print("사용: compare-runs <변경 전> <변경 후> [<변경 전 2> …]"); exit(2) }
let before = a[1], after = a[2], extras = Array(a.dropFirst(3))
let fm = FileManager.default

struct Bitmap { let w: Int, h: Int, px: [UInt8] }
func load(_ path: String) -> Bitmap? {
    guard let img = NSImage(contentsOfFile: path),
          let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    let w = cg.width, h = cg.height
    var px = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    return Bitmap(w: w, h: h, px: px)
}
/// 다른 픽셀 수와 범위(없으면 nil). 크기가 다르면 전체를 다른 것으로 본다.
func diff(_ p: String, _ q: String) -> (count: Int, box: CGRect)? {
    guard let x = load(p), let y = load(q) else { return (1, .infinite) }
    guard x.w == y.w, x.h == y.h else { return (x.w * x.h, CGRect(x: 0, y: 0, width: max(x.w, y.w), height: max(x.h, y.h))) }
    var n = 0, x0 = Int.max, y0 = Int.max, x1 = -1, y1 = -1
    for j in 0..<x.h {
        for i in 0..<x.w {
            let k = (j * x.w + i) * 4
            if x.px[k] != y.px[k] || x.px[k + 1] != y.px[k + 1] || x.px[k + 2] != y.px[k + 2] || x.px[k + 3] != y.px[k + 3] {
                n += 1; x0 = min(x0, i); y0 = min(y0, j); x1 = max(x1, i); y1 = max(y1, j)
            }
        }
    }
    return n == 0 ? nil : (n, CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1))
}
func frames(_ root: String) -> [String] {
    guard let e = fm.enumerator(atPath: root + "/frames") else { return [] }
    return e.compactMap { $0 as? String }.filter { $0.hasSuffix(".png") }.sorted()
}

var failures = 0
func fail(_ s: String) { failures += 1; print("[비교] 실패 \(s)") }

// 화면
let names = frames(before)
if names.isEmpty { fail("변경 전 결과에 스냅숏이 없음: \(before)") }
let afterSet = Set(frames(after))
var same = 0, noisy = 0
for f in names {
    let p = "\(before)/frames/\(f)", q = "\(after)/frames/\(f)"
    guard afterSet.contains(f) else { fail("\(f): 변경 후 스냅숏 없음"); continue }
    guard let d = diff(p, q) else { same += 1; continue }
    if extras.contains(where: { diff("\($0)/frames/\(f)", q) == nil }) { same += 1; continue }
    // 기준끼리 달랐던 범위(합친 것)
    let noise = extras.compactMap { diff(p, "\($0)/frames/\(f)")?.box }.reduce(CGRect.null) { $0.union($1) }
    if !noise.isNull, noise.insetBy(dx: -8, dy: -8).contains(d.box) {
        noisy += 1; continue
    }
    fail("\(f): \(d.count)px 다름, 범위 x\(Int(d.box.minX))-\(Int(d.box.maxX)) y\(Int(d.box.minY))-\(Int(d.box.maxY))")
}
for f in afterSet.subtracting(names).sorted() { print("[비교] 참고 \(f): 변경 후에만 있는 스냅숏(새 장면)") }
print("[비교] 화면: 같음 \(same)장, 기준끼리도 달랐던 범위 안의 차이 \(noisy)장, 전체 \(names.count)장")

// 논리
func selftest(_ root: String) -> (pass: Int, fail: Int)? {
    guard let t = try? String(contentsOfFile: root + "/selftest.log", encoding: .utf8),
          let line = t.split(separator: "\n").last(where: { $0.contains("논리 점검 끝") }) else { return nil }
    let nums = line.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
    return nums.count >= 2 ? (nums[nums.count - 2], nums[nums.count - 1]) : nil
}
if let s0 = selftest(before), let s1 = selftest(after) {
    if s1.fail > 0 { fail("논리: 변경 후 실패 \(s1.fail)개") }
    if s1.pass != s0.pass { fail("논리: 통과 개수가 다름(변경 전 \(s0.pass), 변경 후 \(s1.pass))") }
    else { print("[비교] 논리: 통과 \(s1.pass)개로 같음") }
} else {
    fail("논리: selftest.log를 읽지 못함")
}

print(failures == 0 ? "[비교] 통과: 동작이 그대로" : "[비교] 실패 \(failures)건")
exit(failures == 0 ? 0 : 1)
