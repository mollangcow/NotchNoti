// ScrollStitcher.swift: 스크롤하는 동안 찍은 장면들을 견주어 스크롤된 부분만 찾고, 긴 그림 한 장으로 이어 붙인다.
//
// 장면마다 줄의 밝기를 가로 64칸으로 줄여(sig) 앞 장면과 몇 줄 어긋났는지 찾는다. 어긋난 만큼 함께 움직인 칸만 본문으로 보고,
// 제자리에 있는 사이드바, 도구 막대, 아래 입력창은 뺀다. 글자만 겹치면 되므로 빈 곳끼리 겹친 자리는 근거로 쓰지 않는다.

import CoreGraphics
import Foundation

final class ScrollStitcher {
    enum Step: Equatable {
        case still, moved
        /// 앞 장면과 이어지는 곳을 찾지 못함(너무 빨리 내림). 이어지는 곳까지 되돌아오면 다시 이어진다.
        case lost
        /// 더 담을 수 없을 만큼 길어짐
        case full
    }

    let w: Int, h: Int
    private static let bins = 64
    private let binW: Int
    private let maxRows: Int

    /// 이어 붙인 그림(BGRA). 줄 번호는 첫 장면의 맨 윗줄이 0이다.
    private var canvas: [UInt32]
    /// 첫 장면보다 위의 줄들(-1번 줄부터 위로 차례로)
    private var above: [UInt32] = []
    /// 가장 위로 올라간 자리
    private var highest = 0
    /// 스크롤이 시작되기 직전의 장면
    private var first: [UInt32]
    /// 첫 장면부터 한 번도 바뀌지 않은 점(1). 사이드바나 창 테두리처럼 제자리에 있는 것을 가려낸다
    private var steady: [UInt8]
    private var latest: [UInt32]
    /// 마지막으로 이어진 장면의 밝기와 자리
    private var ref: [Float]
    private var firstSig: [Float]
    /// 바로 앞 장면
    private var before: (frame: [UInt32], sig: [Float])
    private(set) var pos = 0
    private var lastDy = 0
    /// 여기까지 담았다(줄 번호)
    private var bottom = 0
    /// 함께 움직인 칸
    private var scrolling = Set<Int>()
    /// 스크롤하며 바뀐 줄의 범위(화면 일부인 창에서 스크롤하면 그 창의 본문 자리)
    private var active = 0..<0
    private var moves = 0
    /// 줄마다 제자리에 있던 횟수와 견준 횟수(위쪽 머리글, 아래쪽 입력창)
    private var fixed: [Int], seen: [Int]
    private var top = 0, foot = 0

    init(frame: [UInt32], width: Int, height: Int, maxBytes: Int = 400 << 20) {
        w = width; h = height
        binW = max(1, width / Self.bins)
        maxRows = max(height, maxBytes / 4 / max(1, width))
        canvas = frame; first = frame; latest = frame
        steady = Array(repeating: 1, count: frame.count)
        fixed = Array(repeating: 0, count: height); seen = fixed
        let n = Self.bins
        ref = Self.signature(frame, w, h, max(1, width / n))
        firstSig = ref
        before = (frame, ref)
    }

    var scrolled: Bool { moves > 0 }
    /// 지금 보이는 곳까지의 길이(px)
    var length: Int { scrolled ? span.count : h }
    /// 남길 줄: 처음 보이던 곳부터 지금 보이는 곳까지(위로든 아래로든). 되돌아오면 그만큼 줄어든다.
    private var span: Range<Int> {
        let lo = max(upper, min(top, pos + top))
        return lo..<max(lo + 1, min(bottom, max(h - foot, pos + h - foot)))
    }
    /// 담은 맨 윗줄
    private var upper: Int { max(-above.count / w, min(0, highest) + top) }

    // MARK: 장면 하나 더하기

    func add(_ frame: [UInt32]) -> Step {
        let cur = signature(frame)
        defer { before = (frame, cur) }
        let changed = changedBins(ref, cur)
        guard !changed.isEmpty else { return .still }
        guard !scrolling.isEmpty else { return lock(frame, cur) }
        // 다른 곳의 움직임을 본문으로 잘못 잡았을 수 있다: 더 넓게 스크롤되는 곳이 나타나면 그쪽으로 바꾼다
        let other = changed.filter { !scrolling.contains($0) }
        if other.count > scrolling.count, lock(frame, cur) == .moved { return .moved }
        guard other.count < changed.count else { return .still }
        guard let m = match(ref, cur, scrolling.sorted(), active) else { return .lost }
        return advance(frame, cur, m, changed)
    }

    /// 본문을 찾는다: 이어진 칸끼리 나누어 넓은 것부터, 함께 스크롤된 것이 있는지 본다.
    /// 첫 장면과 먼저 견주고(천천히 시작해도 처음을 놓치지 않게), 그사이 화면이 달라졌을 수 있으니 바로 앞 장면과도 견준다.
    private func lock(_ frame: [UInt32], _ cur: [Float]) -> Step {
        var found: [(group: [Int], start: (frame: [UInt32], sig: [Float]))] = []
        for start in [(frame: first, sig: firstSig), before] {
            var groups: [[Int]] = []
            for k in changedBins(start.sig, cur) where !scrolling.contains(k) {
                if let l = groups.last?.last, k - l <= 2 { groups[groups.count - 1].append(k) } else { groups.append([k]) }
            }
            found += groups.sorted { $0.count > $1.count }.prefix(3).map { ($0, start) }
        }
        for (g, start) in found.sorted(by: { $0.group.count > $1.group.count }) where g.count > scrolling.count {
            guard let m = match(start.sig, cur, g, 0..<0), m.dy != 0 else { continue }
            let together = g.filter { movedTogether(start.sig, cur, $0, m.dy, m.rows) }
            guard together.count * 2 >= g.count else { continue }
            first = start.frame; firstSig = start.sig
            scrolling = []; active = 0..<0; moves = 0; pos = 0; lastDy = 0; bottom = 0
            canvas = first; above = []; highest = 0; ref = firstSig
            steady = Array(repeating: 1, count: first.count)
            fixed = Array(repeating: 0, count: h); seen = fixed
            return advance(frame, cur, m, g)
        }
        // 영상이나 깜빡임처럼 스크롤이 아닌 움직임
        latest = frame
        return .still
    }

    private typealias Match = (dy: Int, rows: Range<Int>)

    private func match(_ a: [Float], _ b: [Float], _ use: [Int], _ known: Range<Int>) -> Match? {
        guard let rows = changedRows(a, b, use, known) else { return (0, known) }
        guard let (dy, cost) = shift(a, b, use, rows), cost < 0.25 else { return nil }
        return (dy, rows)
    }

    private func advance(_ frame: [UInt32], _ cur: [Float], _ m: Match, _ changed: [Int]) -> Step {
        latest = frame
        if m.dy == 0 { ref = cur; return .still }
        let together = changed.filter { movedTogether(ref, cur, $0, m.dy, m.rows) }
        guard !together.isEmpty else { return .still }
        scrolling.formUnion(together)
        steady.withUnsafeMutableBufferPointer { s in first.withUnsafeBufferPointer { a in frame.withUnsafeBufferPointer { b in
            for i in 0..<s.count { s[i] &= a[i] == b[i] ? 1 : 0 }
        } } }
        active = m.rows
        moves += 1
        noteFixedRows(ref, cur, m.dy, scrolling.sorted())
        if moves == 1 { bottom = h - foot }
        pos += m.dy; lastDy = m.dy; ref = cur
        if m.dy > 0 { return write(frame) ? .moved : .full }
        guard pos < highest else { return .moved }
        highest = pos
        return writeAbove(frame) ? .moved : .full
    }

    /// 아래쪽 2/3를 덮어쓴다. 줄마다 화면 가장자리에서 충분히 떨어졌을 때의 모습이 마지막에 남아서,
    /// 가장자리에 떠 있는 버튼이나 아직 찾지 못한 고정 막대가 그림 중간에 끼지 않는다.
    private func write(_ frame: [UInt32]) -> Bool {
        let limit = maxRows - above.count / w, to = min(h - foot, limit - pos)
        let from = max(0, -pos, min(active.lowerBound + active.count * 35 / 100, bottom - pos))
        guard from < to else { return pos + h - foot <= limit }
        let need = (pos + to) * w
        if canvas.count < need { canvas.append(contentsOf: repeatElement(0, count: need - canvas.count)) }
        canvas.withUnsafeMutableBufferPointer { c in
            frame.withUnsafeBufferPointer { f in
                (c.baseAddress! + (pos + from) * w).update(from: f.baseAddress! + from * w, count: (to - from) * w)
            }
        }
        bottom = max(bottom, pos + to)
        return pos + h - foot <= limit
    }

    /// 첫 장면보다 위로 올렸을 때: write와 위아래를 바꾸어 위쪽 2/3를 덮어쓴다
    private func writeAbove(_ frame: [UInt32]) -> Bool {
        let most = max(0, maxRows - canvas.count / w)
        let to = min(h - foot, active.upperBound - active.count * 35 / 100)
        for r in top..<max(top, to) {
            let y = pos + r
            if y >= 0 {
                canvas.replaceSubrange(y * w..<(y + 1) * w, with: frame[r * w..<(r + 1) * w])
            } else if -y <= most {
                if above.count < -y * w { above.append(contentsOf: repeatElement(0, count: -y * w - above.count)) }
                above.replaceSubrange((-y - 1) * w..<(-y) * w, with: frame[r * w..<(r + 1) * w])
            }
        }
        return -(pos + top) <= most
    }

    // MARK: 견주기

    /// 줄마다 64칸의 평균 밝기
    private func signature(_ f: [UInt32]) -> [Float] { Self.signature(f, w, h, binW) }
    private static func signature(_ f: [UInt32], _ w: Int, _ h: Int, _ binW: Int) -> [Float] {
        let n = bins, step = w >= 1200 ? 2 : 1
        var s = [Float](repeating: 0, count: h * n)
        f.withUnsafeBufferPointer { p in
            s.withUnsafeMutableBufferPointer { s in
                for r in 0..<h {
                    for b in 0..<n where (b + 1) * binW <= w {
                        var t: UInt32 = 0, c: UInt32 = 0, x = r * w + b * binW
                        let stop = x + binW
                        while x < stop {
                            let v = p[x]
                            t &+= (v & 0xFF) &+ ((v >> 8) & 0xFF) &* 2 &+ ((v >> 16) & 0xFF)
                            c &+= 4; x += step
                        }
                        s[r * n + b] = Float(t) / Float(c)
                    }
                }
            }
        }
        return s
    }

    private func changedBins(_ a: [Float], _ b: [Float]) -> [Int] {
        let n = Self.bins
        var d = [Float](repeating: 0, count: n)
        a.withUnsafeBufferPointer { a in b.withUnsafeBufferPointer { b in
            for r in 0..<h { for k in 0..<n { let v = abs(a[r * n + k] - b[r * n + k]); if v > 1.5 { d[k] += v } } }
        } }
        return (0..<n).filter { d[$0] > 12 }
    }

    /// 고른 칸에서 바뀐 줄의 범위. 같은 세로줄에서 멀리 떨어져 따로 바뀐 것(메뉴 막대, 다른 창)은 뺀다:
    /// 본문을 아직 모르면 가장 긴 덩어리, 알면 본문에 이어진 덩어리까지. 본문이 바뀌지 않았으면 nil
    private func changedRows(_ a: [Float], _ b: [Float], _ use: [Int], _ known: Range<Int>) -> Range<Int>? {
        let n = Self.bins, gap = max(60, h / 20)
        var runs: [Range<Int>] = []
        for r in 0..<h where use.contains(where: { abs(a[r * n + $0] - b[r * n + $0]) > 1.5 }) {
            if let l = runs.last, r - l.upperBound <= gap { runs[runs.count - 1] = l.lowerBound..<(r + 1) } else { runs.append(r..<(r + 1)) }
        }
        guard !known.isEmpty else { return runs.max { $0.count < $1.count } }
        let near = runs.filter { $0.lowerBound <= known.upperBound + gap && $0.upperBound >= known.lowerBound - gap }
        guard let lo = near.first, let hi = near.last, near.contains(where: { $0.overlaps(known) }) else { return nil }
        return min(known.lowerBound, lo.lowerBound)..<max(known.upperBound, hi.upperBound)
    }

    /// 고른 칸만 모아 줄마다 붙여 둔다(견주는 속도를 위해)
    private func compact(_ a: [Float], _ use: [Int]) -> [Float] {
        let n = Self.bins
        var o = [Float](); o.reserveCapacity(h * use.count)
        for r in 0..<h { for k in use { o.append(a[r * n + k]) } }
        return o
    }

    /// b가 a보다 몇 줄 내려갔는지(위로 가면 음수)와 다른 정도(0이면 똑같음, 1이면 전혀 다름)
    private func shift(_ fa: [Float], _ fb: [Float], _ use: [Int], _ rows: Range<Int>) -> (Int, Float)? {
        let a = compact(fa, use), b = compact(fb, use), n = use.count
        // 위아래 1/6은 고정 막대일 수 있어 뺀다
        let m = rows.count / 6, y0 = rows.lowerBound + m, y1 = rows.upperBound - m
        let maxD = y1 - y0 - max(40, rows.count / 12)
        guard maxD > 0 else { return nil }
        // 줄의 무늬(바로 윗줄과 다른 정도)를 위에서부터 더한 값
        func texture(_ s: [Float]) -> [Float] {
            var t = [Float](repeating: 0, count: h + 1)
            for r in 1..<h { var v: Float = 0; for k in 0..<n { v += abs(s[r * n + k] - s[(r - 1) * n + k]) }; t[r + 1] = t[r] + v }
            return t
        }
        let ta = texture(a), tb = texture(b)
        let least = max(Float(n) * 2, max(ta[y1] - ta[y0], tb[y1] - tb[y0]) * 0.03)
        return a.withUnsafeBufferPointer { a in b.withUnsafeBufferPointer { b in
            func cost(_ d: Int, _ step: Int) -> Float {
                let lo = max(y0, y0 - d), hi = min(y1, y1 - d)
                let tex = min(ta[hi + d] - ta[lo + d], tb[hi] - tb[lo])
                guard tex >= least else { return .infinity }
                var t: Float = 0, r = lo
                while r < hi {
                    let x = (r + d) * n, y = r * n
                    var s: Float = 0
                    for k in 0..<n { s += abs(a[x + k] - b[y + k]) }
                    t += s; r += step
                }
                return t * Float(step) / tex
            }
            var list: [(d: Int, c: Float)] = []
            for d in -maxD...maxD { let c = cost(d, 8); if c.isFinite { list.append((d, c)) } }
            list.sort { $0.c < $1.c }
            var fine = list.prefix(80).map { (d: $0.d, c: cost($0.d, 1)) }
            fine.append((0, cost(0, 1)))
            guard let best = fine.map(\.c).min(), best.isFinite else { return nil }
            // 비슷하게 맞는 자리가 여럿이면(똑같은 줄의 반복) 앞에서 움직인 만큼과 가까운 쪽
            let pick = fine.filter { $0.c <= best + 0.01 }.min { abs($0.d - lastDy) < abs($1.d - lastDy) }!
            return (pick.d, pick.c)
        } }
    }

    /// 칸 하나가 dy만큼 함께 움직였는지(제자리에서 견준 것보다 훨씬 잘 맞는지)
    private func movedTogether(_ a: [Float], _ b: [Float], _ k: Int, _ dy: Int, _ rows: Range<Int>) -> Bool {
        let n = Self.bins, y0 = rows.lowerBound + rows.count / 6, y1 = rows.upperBound - rows.count / 6
        var stay: Float = 0, go: Float = 0
        for r in max(y0, y0 - dy)..<min(y1, y1 - dy) {
            stay += abs(b[r * n + k] - a[r * n + k])
            go += abs(b[r * n + k] - a[(r + dy) * n + k])
        }
        return stay > 6 && go < stay * 0.3
    }

    /// 움직임을 따르지 않은 줄을 세어 위아래 고정 막대의 높이를 정한다
    private func noteFixedRows(_ a: [Float], _ b: [Float], _ dy: Int, _ use: [Int]) {
        let n = Self.bins, c = Float(use.count), wide = max(2, use.count / 5)
        func diff(_ x: [Float], _ r: Int, _ y: [Float], _ s: Int) -> Float {
            var t: Float = 0
            for k in use { t += abs(x[r * n + k] - y[s * n + k]) }
            return t / c
        }
        let mid = (active.lowerBound + active.upperBound) / 2
        let stay = (0..<h).map { diff(a, $0, b, $0) }
        for r in max(0, -dy)..<min(h, h - dy) {
            let s = r + dy, up = min(r, s), low = max(r, s)
            // 폭의 1/5 넘게 어긋나야 고정 막대로 본다(구석에 떠 있는 작은 버튼은 아니다)
            let off = use.reduce(0) { $0 + (abs(b[r * n + $1] - a[s * n + $1]) > 6 ? 1 : 0) } >= wide
            guard off || stay[up] > 2 || stay[low] > 2 else { continue }   // 빈 줄끼리는 근거가 없다
            let upStays = stay[up] < 2, lowStays = stay[low] < 2
            if up < mid { seen[up] += 1; if off, upStays || !lowStays { fixed[up] += 1 } }
            if low >= mid { seen[low] += 1; if off, lowStays || !upStays { fixed[low] += 1 } }
        }
        let enough = min(3, moves)
        func stuck(_ r: Int) -> Bool { fixed[r] >= enough && fixed[r] * 2 > seen[r] }
        top = max(active.lowerBound, ((0..<mid).last(where: stuck) ?? -1) + 1)
        foot = h - min(active.upperBound, (mid..<h).first(where: stuck) ?? h)
    }

    // MARK: 결과

    struct Result {
        /// 담은 전체(잘라내기 화면에서 지금 보이는 곳보다 더 넓게 다시 넣을 수 있게)
        let image: CGImage
        /// 남길 줄: 처음 보이던 곳부터 완료를 누를 때 보이던 곳까지
        let keep: Range<Int>
        /// 시작한 곳보다 위로 올리며 찍었는지
        let upward: Bool
    }

    func result() -> Result? {
        guard scrolled else { return Self.image(latest, w, h, alpha: true).map { Result(image: $0, keep: 0..<h, upward: false) } }
        let lo = upper, n = bottom - lo
        guard n > 0 else { return nil }
        // 위로 찍은 줄과 아래로 찍은 줄을 한 그림으로
        var all: [UInt32] = []
        all.reserveCapacity(n * w)
        for y in lo..<bottom {
            if y < 0 { all.append(contentsOf: above[(-y - 1) * w..<(-y) * w]) } else { all.append(contentsOf: canvas[y * w..<(y + 1) * w]) }
        }
        let (x, bar, color) = columns(all, n)
        if let bar { for r in 0..<n { for c in bar { all[r * w + c] = color } } }
        guard let cut = Self.image(all, w, n)?.cropping(to: CGRect(x: x.lowerBound, y: 0, width: x.count, height: n)) else { return nil }
        let k = span
        return Result(image: cut, keep: k.lowerBound - lo..<min(n, k.upperBound - lo), upward: pos < 0)
    }

    /// 본문의 좌우 끝: 함께 움직인 칸에서 바깥으로, 여백이나 움직인 것이 이어지는 동안 넓힌다.
    /// 제자리에 그대로인 것(사이드바, 구분선, 창 테두리)을 만나면 멈춘다. 오른쪽 끝의 스크롤 막대는 지울 자리로 따로 돌려준다.
    private func columns(_ all: [UInt32], _ n: Int) -> (Range<Int>, bar: Range<Int>?, color: UInt32) {
        guard let lo = scrolling.min(), let hi = scrolling.max() else { return (0..<w, nil, 0) }
        func same(_ a: UInt32, _ b: UInt32, _ d: Int = 3) -> Bool { [0, 8, 16].allSatisfy { abs(Int((a >> $0) & 0xFF) - Int((b >> $0) & 0xFF)) <= d } }
        // 바탕색: 본문에서 가장 많은 색
        var count: [UInt32: Int] = [:]
        for r in stride(from: 0, to: n, by: 7) { for x in stride(from: lo * binW, to: min(w, (hi + 1) * binW), by: 5) { count[all[r * w + x] & 0xFFFFFF, default: 0] += 1 } }
        let bg = (count.max { $0.value < $1.value }?.key ?? 0xFFFFFF) | 0xFF000000
        /// 제자리에 있는 칸: 절반 넘게 멈춰 있거나, 움직인 것 없이 무언가 그려져 있다(본문 위에 떠 있는 작은 버튼은 아니다)
        func still(_ x: Int) -> Bool {
            var stays = 0, moves = 0
            for r in top..<h - foot {
                if steady[r * w + x] == 0 { moves += 1 } else if !same(first[r * w + x], bg) { stays += 1 }
            }
            return stays * 2 > h - foot - top || (moves == 0 && stays > 0)
        }
        var left = lo * binW, right = min(w, (hi + 1) * binW)
        while left > 0, !still(left - 1) { left -= 1 }
        // 마지막 칸에 구분선이 걸쳐 있을 수 있어 그 칸의 처음부터 본다
        let core = hi * binW
        right = (core..<w).first(where: still) ?? w
        if let l = (left..<min(right, (lo + 1) * binW)).last(where: still) { left = l + 1 }
        return (left..<right, bar(all, n, in: max(left, right - 80)..<right, bg, same), bg)
    }

    /// 스크롤 막대: 오른쪽 끝 가까이에, 바탕과 떨어져 세로로 좁고 줄마다 한 색으로 칠해진 자리. 찍는 동안 보였다 사라졌다 하므로 이어 붙인 그림에서 찾는다.
    private func bar(_ all: [UInt32], _ n: Int, in x: Range<Int>, _ bg: UInt32, _ same: (UInt32, UInt32, Int) -> Bool) -> Range<Int>? {
        func marked(_ c: Int) -> Bool { (0..<n).contains { !same(all[$0 * w + c], bg, 3) } }
        guard let last = x.last(where: marked) else { return nil }
        let start = (x.first { c in (c...last).allSatisfy(marked) }) ?? last
        guard (4...32).contains(last - start + 1), start > x.lowerBound else { return nil }
        let mid = (start + last) / 2
        var marks = 0, solid = 0
        for r in 0..<n {
            let v = all[r * w + mid]
            guard !same(v, bg, 3) else { continue }
            marks += 1
            if same(v, all[r * w + mid - 1], 3), same(v, all[r * w + mid + 1], 3) { solid += 1 }
        }
        return solid * 10 >= marks * 9 ? max(x.lowerBound, start - 2)..<min(x.upperBound, last + 3) : nil
    }

    /// 작은 미리보기(찍는 동안 카드에 보인다)
    func thumbnail(width tw: Int, height th: Int) -> CGImage? {
        let rows = length, y0 = scrolled ? span.lowerBound : 0
        let x = scrolling.isEmpty ? 0..<w : (scrolling.min()! * binW)..<min(w, (scrolling.max()! + 1) * binW)
        let scale = max(Double(x.count) / Double(tw), Double(rows) / Double(th))
        let ow = max(1, min(tw, Int(Double(x.count) / scale))), oh = max(1, min(th, Int(Double(rows) / scale)))
        var o = [UInt32](repeating: 0, count: ow * oh)
        for j in 0..<oh { for i in 0..<ow {
            let y = min(canvas.count / w - 1, y0 + Int(Double(j) * scale)), c = min(w - 1, x.lowerBound + Int(Double(i) * scale))
            o[j * ow + i] = y < 0 ? above[(-y - 1) * w + c] : canvas[y * w + c]
        } }
        return Self.image(o, ow, oh)
    }

    /// alpha: 창을 그대로 찍은 그림의 둥근 모서리를 투명하게 남긴다
    static func image(_ px: [UInt32], _ w: Int, _ h: Int, alpha: Bool = false) -> CGImage? {
        let data = px.withUnsafeBytes { Data($0) }
        guard let p = CGDataProvider(data: data as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: (alpha ? CGImageAlphaInfo.premultipliedFirst : .noneSkipFirst).rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
