// ScreenCalc.swift: 화면 계산기의 계산 규칙. 화면이나 글자 인식은 모르고, 고른 숫자와 수식만 다룬다.

import Foundation

enum CalcOp: String, CaseIterable {
    case add = "+", subtract = "−", multiply = "×", divide = "÷"
    var symbol: String {
        switch self {
        case .add: return "plus"
        case .subtract: return "minus"
        case .multiply: return "multiply"
        case .divide: return "divide"
        }
    }
    /// 키보드에서 친 글자
    init?(key: Character) {
        switch key {
        case "+": self = .add
        case "-", "−": self = .subtract
        case "*", "×": self = .multiply
        case "/", "÷": self = .divide
        default: return nil
        }
    }
}

/// 고르거나 친 숫자 하나. 퍼센트는 값에 그대로 두고(14% → 14) 계산할 때 푼다.
struct CalcNumber: Equatable {
    var value: Decimal
    var percent = false
    var text: String { ScreenCalc.format(value) + (percent ? "%" : "") }
    var plain: Decimal { percent ? value / 100 : value }
}

/// 숫자 → 수식 → 숫자로 바로 계산한다. 이어서 수식을 누르면 앞의 답에서 계속한다(일반 계산기와 같음).
struct ScreenCalc: Equatable {
    private struct Step: Equatable {
        var left: CalcNumber?
        var op: CalcOp?
        /// 막 끝난 계산("39,800 + 3,000")과 그 답. 답이 없으면(0으로 나눔) nil
        var formula = ""
        var failed = false
    }
    private var now = Step()
    /// 키보드로 치는 중인 숫자
    private(set) var typed = ""

    /// 앞 숫자와 수식이 있어, 다음 숫자를 고르면 답이 나오는지
    var wantsNumber: Bool { now.left != nil && now.op != nil }
    /// 수식을 고를 차례인지(고른 숫자나 답이 있고, 아직 수식이 없다)
    var wantsOp: Bool { now.left != nil && now.op == nil && typed.isEmpty }
    var failed: Bool { now.failed }
    /// 답이나 고른 숫자(복사할 값)
    var result: String? { now.op == nil && typed.isEmpty ? now.left?.text : nil }
    /// 작은 글씨: 계산식("39,800 + 3,000 =")이나 기다리는 식("39,800 +")
    var formula: String {
        if let op = now.op, let l = now.left { return "\(l.text) \(op.rawValue)" }
        return now.formula.isEmpty || !typed.isEmpty ? "" : now.formula + " ="
    }
    /// 큰 글씨: 치는 중인 숫자, 답, 고른 숫자. 다음 숫자를 기다리면 빈다.
    var main: String {
        if !typed.isEmpty { return typed }
        if now.op != nil || now.failed { return "" }
        return now.left?.text ?? "0"
    }

    mutating func pick(_ n: CalcNumber) {
        typed = ""
        guard let l = now.left, let op = now.op else { now = Step(left: n); return }
        let formula = "\(l.text) \(op.rawValue) \(n.text)"
        if let v = Self.apply(l, op, n) { now = Step(left: CalcNumber(value: v), formula: formula) }
        else { now = Step(formula: formula, failed: true) }
    }

    mutating func press(_ op: CalcOp) {
        commitTyped()
        guard now.left != nil else { return }
        now.op = op
        now.formula = ""
    }

    /// 숫자, 소수점, 퍼센트를 친다. 맡았으면 true
    mutating func typeKey(_ c: Character) -> Bool {
        if c.isASCII, c.isNumber { guard typed.count < 15, !typed.hasSuffix("%") else { return true }; typed = typed == "0" ? String(c) : typed + String(c); return true }
        if c == "." { if !typed.contains("."), !typed.hasSuffix("%") { typed = (typed.isEmpty ? "0" : typed) + "." }; return true }
        if c == "%" { if !typed.isEmpty, !typed.hasSuffix("%") { typed += "%" }; return true }
        return false
    }

    /// 친 숫자를 고른 것으로 넣는다(= 이나 Return, 또는 수식을 누를 때)
    mutating func commitTyped() {
        guard !typed.isEmpty else { return }
        let percent = typed.hasSuffix("%")
        if let v = Decimal(string: percent ? String(typed.dropLast()) : typed, locale: Self.posix) { pick(CalcNumber(value: v, percent: percent)) }
        typed = ""
    }

    /// 치던 글자를 하나 지운다. 지울 것이 없으면 false
    mutating func eraseTyped() -> Bool {
        guard !typed.isEmpty else { return false }
        typed.removeLast()
        return true
    }

    /// 더하기, 빼기의 퍼센트는 앞 숫자의 비율이다(39,800 − 14% = 34,228)
    static func apply(_ a: CalcNumber, _ op: CalcOp, _ b: CalcNumber) -> Decimal? {
        let l = a.plain
        switch op {
        case .add: return l + (b.percent ? l * b.plain : b.value)
        case .subtract: return l - (b.percent ? l * b.plain : b.value)
        case .multiply: return l * b.plain
        case .divide: return b.value == 0 ? nil : l / b.plain
        }
    }

    static let posix = Locale(identifier: "en_US_POSIX")
    private static let formatter: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = posix
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.groupingSeparator = ","
        f.groupingSize = 3
        f.maximumFractionDigits = 6
        return f
    }()
    /// 세 자리마다 쉼표, 소수는 여섯 자리까지
    static func format(_ v: Decimal) -> String { formatter.string(from: v as NSDecimalNumber) ?? "\(v)" }
}
