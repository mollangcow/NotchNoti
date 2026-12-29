// tools/compare-runs.swift: 자체 점검 결과 두 번(변경 전, 변경 후)을 견주어 동작이 그대로인지 본다(리팩토링 확인용).
//
// 사용: tools/compare-runs.sh <변경 전 결과> <변경 후 결과> [<변경 전 결과 2> …]
//   결과는 tools/selfcheck.sh가 남긴 build/selfcheck/<시각> 폴더다.
//   - 화면: 정지 장면을 가로세로 8픽셀 조각마다 견준다. 조각 하나라도 색 차이의 평균(0~255)이 25를 넘거나 그림이 빠지면 실패.
//     앱을 고치지 않고 다시 찍어도 반 픽셀 반올림과 카드 그라데이션 때문에 18까지 달라져(2026-12-29 측정), 픽셀까지 같기를 바랄 수 없다.
//     기준이 여럿이면 가장 가까운 것과 견준다.
//   - 움직이는 도중을 잇달아 찍은 장면(moving)은 찍는 순간이 매번 달라 그림으로 견주지 않는다. 검사 줄(check.txt) 수가 같은지만 본다.
//   - 검사: check.txt에 실패가 없고 줄 수가 같아야 한다.
//   - 논리: selftest.log의 통과 개수가 같고 실패가 없어야 한다.
import AppKit

let a = CommandLine.arguments
guard a.count >= 3 else { print("사용: compare-runs <변경 전> <변경 후> [<변경 전 2> …]"); exit(2) }
let before = a[1], after = a[2], bases = [a[1]] + Array(a.dropFirst(3))
let limit = 25.0, cell = 8
let fm = FileManager.default

struct Bitmap { let w: Int, h: Int, px: [UInt8] }
func load(_ path: String) -> Bitmap? {
    guard let d = try? Data(contentsOf: URL(fileURLWithPath: path)), let cg = NSBitmapImageRep(data: d)?.cgImage else { return nil }
    let w = cg.width, h = cg.height
    var px = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: cg.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    return Bitmap(w: w, h: h, px: px)
}
/// 가장 많이 다른 조각의 차이(0~255)와 자리. 크기가 다르거나 읽지 못하면 255.
func diff(_ x: Bitmap?, _ y: Bitmap?) -> (value: Double, x: Int, y: Int) {
    guard let x, let y, x.w == y.w, x.h == y.h else { return (255, 0, 0) }
    var best = (value: 0.0, x: 0, y: 0)
    x.px.withUnsafeBufferPointer { p in y.px.withUnsafeBufferPointer { q in
        for cy in stride(from: 0, to: x.h, by: cell) {
            for cx in stride(from: 0, to: x.w, by: cell) {
                var sum = 0
                for j in cy..<min(cy + cell, x.h) {
                    for i in (j * x.w + cx) * 4..<(j * x.w + min(cx + cell, x.w)) * 4 { sum += abs(Int(p[i]) - Int(q[i])) }
                }
                let v = Double(sum) / Double(cell * cell * 4)
                if v > best.value { best = (v, cx, cy) }
            }
        }
    } }
    return best
}
func files(_ root: String, _ suffix: String) -> [String] {
    guard let e = fm.enumerator(atPath: root + "/frames") else { return [] }
    return e.compactMap { $0 as? String }.filter { $0.hasSuffix(suffix) }.sorted()
}
/// 움직이는 도중을 찍은 그림인지(tools/selfcheck.sh의 연속 장면 이름)
func moving(_ f: String) -> Bool {
    f.range(of: #"/stress/s\d+|/stressdash/open|/track/(track|back)\d|/voice/mv\d"#, options: .regularExpression) != nil
}

var failures = 0
func fail(_ s: String) { failures += 1; print("[비교] 실패 \(s)") }

// 화면
let names = files(before, ".png"), afterNames = Set(files(after, ".png"))
if names.isEmpty { fail("변경 전 결과에 스냅숏이 없음: \(before)") }
for f in names where !afterNames.contains(f) { fail("\(f): 변경 후 스냅숏 없음") }
for f in afterNames.subtracting(names).sorted() { print("[비교] 참고 \(f): 변경 후에만 있는 스냅숏(새 장면)") }
let still = names.filter { afterNames.contains($0) && !moving($0) }
var found = [(value: Double, x: Int, y: Int)](repeating: (0, 0, 0), count: still.count)
let lock = NSLock()
DispatchQueue.concurrentPerform(iterations: still.count) { i in
    let now = load("\(after)/frames/\(still[i])")
    let d = bases.map { diff(load("\($0)/frames/\(still[i])"), now) }.min { $0.value < $1.value }!
    lock.lock(); found[i] = d; lock.unlock()
}
for (f, d) in zip(still, found) where d.value > limit {
    fail("\(f): 차이 \(String(format: "%.1f", d.value))(기준 \(Int(limit))), 자리 x\(d.x) y\(d.y)")
}
print("[비교] 화면: 정지 장면 \(still.count)장 가운데 가장 큰 차이 \(String(format: "%.1f", found.map(\.value).max() ?? 0))(기준 \(Int(limit))), 움직이는 장면 \(names.count - still.count)장은 검사 결과로 봄")

// 검사
var checked = 0
for f in files(before, "check.txt") {
    func rows(_ root: String) -> [String] { ((try? String(contentsOfFile: "\(root)/frames/\(f)", encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
    let p = rows(before), q = rows(after)
    checked += q.count
    if p.count != q.count { fail("\(f): 검사 수가 다름(변경 전 \(p.count), 변경 후 \(q.count))") }
    for l in q where l.contains("] 실패") { fail("\(f): \(l)") }
}
print("[비교] 검사: \(checked)개")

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
