// NumberText.swift: 인식한 글에서 계산할 숫자를 찾는다(인식기 없이 점검할 수 있게 글자만 다룬다).

import Foundation

enum NumberText {
    struct Found: Equatable {
        var number: CalcNumber
        var range: Range<String.Index>
        /// "850.397"처럼 쉼표를 점으로 읽었을 수 있는 숫자. 소수로 본 값을 number에 두고, 쉼표로 본 값을 여기에 둔다.
        var grouped: Decimal?
        /// 쉼표로 세 자리씩 끊은 숫자였는지(그런 화면이면 grouped 쪽을 믿는다)
        var hadComma = false
    }

    /// 날짜(2026-12-30), 전화번호(02-123-4567), 시각(14:33), 분수나 날짜(12/30)
    private static let joined = try! NSRegularExpression(pattern: #"\d+(?:[-–−:/]\d+)+"#)
    /// 부호, 숫자(쉼표와 점, "39, 800"처럼 벌어진 것 포함), 만, 억, 조, 퍼센트
    private static let number = try! NSRegularExpression(pattern: #"([-–−])?(\d(?:[\d,.]|(?<=[,.]) (?=\d{3}(?!\d)))*)(?:(만(?![족큼])|억|조(?![각건]))|\s?(%))?"#)   // 번역 안 함: 화면의 글자 맞추기

    static func find(in s: String) -> [Found] {
        let all = NSRange(s.startIndex..., in: s)
        // 쉼표가 든 범위("39,800-3,000")는 날짜가 아니므로 숫자로 본다(문장의 쉼표 "02-345-6789, "는 상관없다)
        let ns = s as NSString
        func has(_ p: String, _ at: Int) -> Bool { at >= 0 && at + 2 <= ns.length && ns.substring(with: NSRange(location: at, length: 2)).range(of: p, options: .regularExpression) != nil }
        let skip = joined.matches(in: s, range: all).map(\.range).filter { !has(#"\d,"#, $0.location - 2) && !has(#",\d"#, $0.location + $0.length) }
        var out: [Found] = []
        for m in number.matches(in: s, range: all) {
            guard !skip.contains(where: { NSIntersectionRange($0, m.range).length > 0 }), var r = Range(m.range, in: s),
                  let digits = Range(m.range(at: 2), in: s), var f = read(String(s[digits])) else { continue }
            // 앞에 글자나 숫자가 붙은 빼기표(A-1)는 부호가 아니다
            if m.range(at: 1).location != NSNotFound {
                let attached = r.lowerBound > s.startIndex && (s[s.index(before: r.lowerBound)].isLetter || s[s.index(before: r.lowerBound)].isNumber)
                if attached { r = digits.lowerBound..<r.upperBound } else { f.value.negate(); f.grouped?.negate() }
            }
            var found = Found(number: CalcNumber(value: f.value), range: r, grouped: f.grouped, hadComma: f.comma)
            if let u = Range(m.range(at: 3), in: s) {
                let k: Decimal = s[u] == "만" ? 10_000 : s[u] == "억" ? 100_000_000 : 1_000_000_000_000   // 번역 안 함: 화면의 글자 맞추기
                found.number.value *= k
                found.grouped = found.grouped.map { $0 * k }
                // "1억 2,000만"은 숫자 하나다
                if let last = out.last, last.number.value.magnitude >= k * 10_000, unitEnd(s, last.range),
                   s[last.range.upperBound..<r.lowerBound].allSatisfy(\.isWhitespace) {
                    found.number.value = last.number.value + found.number.value
                    found.range = last.range.lowerBound..<r.upperBound
                    out.removeLast()
                }
            }
            found.number.percent = m.range(at: 4).location != NSNotFound
            out.append(found)
        }
        return out
    }

    private static func unitEnd(_ s: String, _ r: Range<String.Index>) -> Bool {
        "만억조".contains(s[s.index(before: r.upperBound)])   // 번역 안 함: 화면의 글자 맞추기
    }

    /// 숫자 글자를 값으로. 버전이나 날짜(2026.12.30)처럼 숫자 하나로 볼 수 없으면 nil
    static func read(_ raw: String) -> (value: Decimal, grouped: Decimal?, comma: Bool)? {
        var t = raw.filter { $0 != " " }
        while let l = t.last, l == "." || l == "," { t.removeLast() }
        // "211,.752"처럼 구분자를 겹쳐 읽은 것
        for p in [",.", ".,", ",,", ".."] { t = t.replacingOccurrences(of: p, with: ",") }
        func dec(_ s: String) -> Decimal? { Decimal(string: s, locale: ScreenCalc.posix) }
        func matches(_ p: String) -> Bool { t.range(of: "^(?:\(p))$", options: .regularExpression) != nil }
        let plain = t.filter(\.isNumber)
        guard plain.count <= 20 else { return nil }
        if matches(#"\d+"#) { return dec(t).map { ($0, nil, false) } }
        if matches(#"\d{1,3}(,\d{3})+(\.\d{1,2}|\.\d{4,})?"#) { return dec(t.replacingOccurrences(of: ",", with: "")).map { ($0, nil, true) } }
        // 1,234.567은 소수일 수 있지만, 점과 쉼표가 섞이고 모두 세 자리면 쉼표를 잘못 읽은 쪽이 훨씬 많았다(2026-12-30 인식 시험)
        if matches(#"\d{1,3}([.,]\d{3}){2,}"#) { return dec(plain).map { ($0, nil, true) } }
        if matches(#"[1-9]\d{0,2}\.\d{3}"#) { return dec(t).map { ($0, dec(plain), false) } }
        if matches(#"\d+\.\d+"#) { return dec(t).map { ($0, nil, false) } }
        // "579,46": 점을 쉼표로 읽은 소수
        if matches(#"\d+,\d{1,2}"#) { return dec(t.replacingOccurrences(of: ",", with: ".")).map { ($0, nil, false) } }
        return nil
    }

    /// "850.397"이 소수인지 쉼표를 잘못 읽은 것인지는 그 화면의 다른 숫자로 정한다: 쉼표로 끊은 숫자가 있으면 쉼표로 본다.
    static func settle(_ list: [Found]) -> [CalcNumber] {
        let comma = list.contains(where: \.hadComma)
        return list.map { f in
            guard comma, let g = f.grouped else { return f.number }
            var n = f.number
            n.value = g
            return n
        }
    }
}
