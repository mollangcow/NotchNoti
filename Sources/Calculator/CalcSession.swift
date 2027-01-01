// CalcSession.swift: 화면 계산기를 한 번 여는 동안의 상태(멈춘 화면, 찾은 숫자, 고른 숫자, 계산)와 키보드 처리

import Cocoa

final class CalcSession: ObservableObject {
    /// 여는 순간의 화면. 계산하는 동안 이 그림을 보인다(화면이 움직여도 숫자 자리가 어긋나지 않게).
    let image: CGImage
    let place: CalcPlace
    @Published private(set) var numbers: [ScreenNumber] = []
    @Published private(set) var reading = true
    @Published private(set) var calc = ScreenCalc()
    /// 지금 계산에 넣은 숫자들(numbers의 차례)
    @Published private(set) var picked: [Int] = []
    /// 수식 버튼을 붙일 숫자
    @Published private(set) var anchor: Int?
    @Published var hover: Int?
    @Published private(set) var copied = false
    private var past: [(calc: ScreenCalc, picked: [Int], anchor: Int?)] = []
    var onClose: () -> Void = {}

    init(image: CGImage, place: CalcPlace) {
        self.image = image
        self.place = place
    }

    func found(_ list: [ScreenNumber]) {
        numbers = list
        reading = false
    }

    func pick(_ i: Int) {
        guard numbers.indices.contains(i) else { return }
        remember()
        picked = calc.wantsNumber ? picked + [i] : [i]
        anchor = i
        calc.pick(numbers[i].number)
        copied = false
    }

    func press(_ op: CalcOp) {
        remember()
        if !calc.typed.isEmpty, !calc.wantsNumber { picked = [] }   // 친 숫자로 새로 시작
        calc.press(op)
        copied = false
    }

    /// 친 숫자를 넣는다(=, Return)
    private func commit() {
        guard !calc.typed.isEmpty else { return }
        remember()
        if !calc.wantsNumber { picked = []; anchor = nil }
        calc.commitTyped()
    }

    func undo() {
        copied = false
        if calc.eraseTyped() { return }
        guard let p = past.popLast() else { return }
        (calc, picked, anchor) = p
    }

    private func remember() {
        // 치던 숫자는 되돌릴 때 다시 나오지 않게 비운 채로 기억한다
        var c = calc
        while c.eraseTyped() {}
        past.append((c, picked, anchor))
    }

    func copy() {
        guard let r = calc.result else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(r, forType: .string)
        copied = true
    }

    /// 키보드: 숫자, 수식, Return과 =(넣기), ⌫(되돌리기), Esc와 ⌘W(닫기), ⌘C(복사). 맡았으면 true
    func key(_ code: UInt16, _ text: String, command: Bool) -> Bool {
        if command {
            switch text.lowercased() {
            case "c": copy(); return true
            case "w": onClose(); return true
            default: return false
            }
        }
        switch code {
        case 53: onClose(); return true
        case 36, 76: commit(); return true
        case 51: undo(); return true
        default: break
        }
        guard let c = text.first else { return false }
        if c == "=" { commit(); return true }
        if let op = CalcOp(key: c) { press(op); return true }
        copied = false
        return calc.typeKey(c)
    }

    /// 누른 자리의 숫자. 작은 글자도 누르기 쉽게 조금 넓게 보고, 겹치면 가운데가 가까운 쪽
    func number(at p: CGPoint) -> Int? {
        numbers.indices.filter { rect($0).insetBy(dx: -4, dy: -4).contains(p) }
            .min { distance(rect($0), p) < distance(rect($1), p) }
    }
    private func distance(_ r: CGRect, _ p: CGPoint) -> CGFloat { hypot(r.midX - p.x, r.midY - p.y) }

    /// 숫자의 자리(화면 왼쪽 위가 원점인 pt). 글자에 테두리가 붙지 않게 조금 넓힌다.
    func rect(_ i: Int) -> CGRect {
        let b = numbers[i].box, s = place.size
        return CGRect(x: b.minX * s.width, y: b.minY * s.height, width: b.width * s.width, height: b.height * s.height).insetBy(dx: -2, dy: -1)
    }

    /// 수식 버튼의 자리. 보일 때가 아니면 nil
    var opsFrame: CGRect? {
        guard calc.wantsOp, let a = anchor, numbers.indices.contains(a) else { return nil }
        return Self.opsFrame(near: rect(a), others: numbers.indices.filter { $0 != a }.map(rect), card: place.card, in: place.size)
    }

    static let opsSize = CGSize(width: 150, height: 42)
    /// 숫자 바로 위나 아래. 다른 숫자를 덜 가리는 쪽에 두고, 같으면 위. 화면과 계산식 카드 밖으로 밀지 않는다.
    static func opsFrame(near n: CGRect, others: [CGRect], card: CGRect, in screen: CGSize) -> CGRect {
        let gap: CGFloat = 8, edge: CGFloat = 8, s = opsSize
        let x = min(max(n.midX - s.width / 2, edge), screen.width - s.width - edge)
        let spots = [n.minY - gap - s.height, n.maxY + gap].map { CGRect(x: x, y: $0, width: s.width, height: s.height) }
        func cost(_ r: CGRect) -> Int {
            if r.minY < edge || r.maxY > screen.height - edge || r.intersects(card) { return .max }
            return others.filter { $0.intersects(r) }.count
        }
        return cost(spots[1]) < cost(spots[0]) ? spots[1] : spots[0]
    }
}

/// 계산기를 띄울 화면과 계산식 카드의 자리(노치 화면은 노치에서 내려오고, 아일랜드는 메뉴 막대 안에 뜬다)
struct CalcPlace: Equatable {
    var screenID: String
    var size: CGSize
    var notch: CGSize
    var hasNotch: Bool
    var topGap: CGFloat

    /// 카드 폭(스크롤 캡처는 버튼이 많아 더 넓다)
    var width: CGFloat = 360
    /// 카드에서 글자가 놓이는 줄의 높이
    static let rowHeight: CGFloat = 46
    /// 카드 자리(왼쪽 위가 원점). 노치에 가리는 위쪽은 비워 둔다.
    var card: CGRect {
        let w = max(width, hasNotch ? notch.width + 40 : 0)
        return CGRect(x: (size.width - w) / 2, y: topGap, width: w, height: (hasNotch ? notch.height : 6) + Self.rowHeight)
    }
}
