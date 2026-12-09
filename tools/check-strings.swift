// tools/check-strings.swift: 화면 문구 번역 점검(자체 점검 2단계에서 돌린다)
//
// 사용: check-strings <뽑은 문구 폴더> <Sources 폴더> <Localization 폴더>
//   뽑은 문구 폴더: build.sh가 swiftc -emit-localized-strings로 남긴 *.stringsdata(코드에서 번역할 문구로 쓰인 자리)
//   Localization 폴더: Resources/Localization(언어별 <언어>.lproj/Localizable.strings)
//
// 번역 방식: 한국어 문구를 그대로 키로 쓴다. 한국어(ko.lproj)는 표가 비어 있어 키가 그대로 보이고,
// 다른 언어는 표에서 키를 찾아 바꾼다. 지원하지 않는 언어는 개발 언어(영어)로 보인다.
//
// 점검:
//   1. 한글이 든 문자열은 모두 번역할 문구여야 한다(Text("…"), Button("…"), String(localized: "…") 같은 자리).
//      빼는 자리: Sources/Dev/(점검, 데모, 진단), log(…) 안, 줄 끝이나 바로 윗줄에 "// 번역 안 함: <까닭>"을 단 줄
//      (다른 앱 화면의 버튼 이름 맞추기, 로그로만 쓰는 진단 글처럼 화면에 보이지 않는 글).
//   2. 한국어 표(ko)를 뺀 언어 표마다 한글 키가 모두 있어야 한다.
//   3. 표에 코드에서 쓰지 않는 키가 남아 있으면 안 된다.
//   4. 키와 번역의 서식 자리(%@, %lld 등)가 같아야 한다(다르면 앱이 죽거나 값이 빠진다).
// 문제가 있으면 1로 끝난다.

import Foundation

let argv = CommandLine.arguments
guard argv.count == 4 else {
    print("사용: check-strings <뽑은 문구 폴더> <Sources 폴더> <Localization 폴더>"); exit(2)
}
let dataDir = argv[1], srcDir = argv[2], locDir = argv[3]
let fm = FileManager.default
var problems: [String] = []

func hasHangul(_ s: String) -> Bool {
    s.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) || (0x3131...0x318E).contains($0.value) }
}

// ── 뽑은 문구(코드에서 번역할 문구로 쓰인 자리) ──
struct Spot: Hashable { let file: String; let line: Int; let col: Int }
var keys = Set<String>()
var spots = Set<Spot>()
for name in (try? fm.contentsOfDirectory(atPath: dataDir)) ?? [] where name.hasSuffix(".stringsdata") {
    guard let d = fm.contents(atPath: dataDir + "/" + name),
          let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
          let source = j["source"] as? String,
          let tables = j["tables"] as? [String: [[String: Any]]] else { continue }
    for (table, entries) in tables {
        for e in entries {
            guard let key = e["key"] as? String, let loc = e["location"] as? [String: Int] else { continue }
            if table != "Localizable" { problems.append("\(source): 표 이름 \(table)(Localizable만 씀)"); continue }
            keys.insert(key)
            spots.insert(Spot(file: source, line: loc["startingLine"] ?? 0, col: loc["startingColumn"] ?? 0))
        }
    }
}
if spots.isEmpty { print("  ✗ 뽑은 문구가 없음(\(dataDir)): build.sh를 먼저 돌리세요"); exit(1) }

// ── 소스의 문자열: 한글이 든 것마다 번역 자리인지 본다 ──
// 바이트 단위로 읽는다(stringsdata의 열 번호가 UTF-8 바이트 기준이다).
struct Literal { let line: Int; let col: Int; let text: String; let inLog: Bool }
func literals(in bytes: [UInt8]) -> [Literal] {
    var out: [Literal] = []
    var i = 0, line = 1, lineStart = 0
    // 여는 괄호마다 호출 이름(없으면 ""), 문자열 끼움 \( 은 "\\("
    var calls: [String] = []
    enum Mode { case code, string }
    var modes: [Mode] = [.code]
    // 문자열마다: 시작 위치, 여러 줄 여부, # 개수, 모은 글자
    struct Open { let line: Int; let col: Int; let multi: Bool; let hashes: Int; var text: [UInt8]; let inLog: Bool }
    var strings: [Open] = []
    let n = bytes.count
    func at(_ k: Int) -> UInt8 { k < n ? bytes[k] : 0 }
    func isIdent(_ b: UInt8) -> Bool { (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || b == 95 || b == 46 }
    while i < n {
        let b = bytes[i]
        if b == 10 { line += 1; lineStart = i + 1 }
        switch modes.last! {
        case .code:
            if b == 47 && at(i + 1) == 47 {   // // 주석: 줄 끝까지
                while i < n && bytes[i] != 10 { i += 1 }
                continue
            }
            if b == 47 && at(i + 1) == 42 {   // /* 주석 */ (겹칠 수 있음)
                var depth = 0
                repeat {
                    if bytes[i] == 10 { line += 1; lineStart = i + 1 }
                    if at(i) == 47 && at(i + 1) == 42 { depth += 1; i += 2; continue }
                    if at(i) == 42 && at(i + 1) == 47 { depth -= 1; i += 2; continue }
                    i += 1
                } while depth > 0 && i < n
                continue
            }
            if b == 40 {   // (
                var k = i - 1
                while k >= 0 && isIdent(bytes[k]) { k -= 1 }
                calls.append(String(decoding: bytes[(k + 1)..<i], as: UTF8.self))
                i += 1; continue
            }
            if b == 41 {   // )
                if calls.last == "\\(" { calls.removeLast(); modes.removeLast(); i += 1; continue }   // 끼움이 끝나 문자열로
                if !calls.isEmpty { calls.removeLast() }
                i += 1; continue
            }
            if b == 35 || b == 34 {   // #" 또는 "
                var hashes = 0, k = i
                while at(k) == 35 { hashes += 1; k += 1 }
                guard at(k) == 34 else { i += 1; continue }
                let multi = at(k + 1) == 34 && at(k + 2) == 34
                let inLog = calls.contains { $0 == "log" || $0.hasSuffix(".log") || $0.hasSuffix(".write") }
                strings.append(Open(line: line, col: i - lineStart + 1, multi: multi, hashes: hashes, text: [], inLog: inLog))
                modes.append(.string)
                i = k + (multi ? 3 : 1); continue
            }
            i += 1
        case .string:
            var s = strings.removeLast()
            // 끝 따옴표
            let closeLen = s.multi ? 3 : 1
            if b == 34 && (!s.multi || (at(i + 1) == 34 && at(i + 2) == 34)) {
                var k = i + closeLen, h = 0
                while h < s.hashes && at(k) == 35 { h += 1; k += 1 }
                if h == s.hashes {
                    modes.removeLast()
                    let text = String(decoding: s.text, as: UTF8.self)
                    out.append(Literal(line: s.line, col: s.col, text: text, inLog: s.inLog))
                    i = k; continue
                }
            }
            // 탈출 문자와 끼움 \( … )
            if b == 92 {
                var k = i + 1, h = 0
                while h < s.hashes && at(k) == 35 { h += 1; k += 1 }
                if h == s.hashes {
                    if at(k) == 40 {   // \( : 코드로 들어간다
                        s.text.append(contentsOf: Array("%@".utf8))
                        strings.append(s)
                        calls.append("\\(")
                        modes.append(.code)
                        i = k + 1; continue
                    }
                    s.text.append(b); s.text.append(at(k))
                    if at(k) == 10 { line += 1; lineStart = k + 1 }
                    strings.append(s)
                    i = k + 1; continue
                }
            }
            s.text.append(b)
            strings.append(s)
            i += 1
        }
    }
    return out
}

let srcFiles = (fm.enumerator(atPath: srcDir)?.allObjects as? [String] ?? []).filter { $0.hasSuffix(".swift") }.sorted()
var uncovered: [String] = []
var hangulCount = 0
for rel in srcFiles {
    let path = srcDir + "/" + rel
    let shown = "Sources/" + rel
    if rel.hasPrefix("Dev/") { continue }
    guard let data = fm.contents(atPath: path) else { continue }
    let lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
    for lit in literals(in: [UInt8](data)) where hasHangul(lit.text) {
        hangulCount += 1
        if lit.inLog { continue }
        let lineText = lit.line - 1 < lines.count ? lines[lit.line - 1] : ""
        let above = lit.line - 2 >= 0 && lit.line - 2 < lines.count ? lines[lit.line - 2].trimmingCharacters(in: .whitespaces) : ""
        if lineText.contains("// 번역 안 함") || (above.hasPrefix("//") && above.contains("번역 안 함")) { continue }
        let covered = spots.contains { ($0.file == shown || $0.file.hasSuffix("/" + rel) || $0.file == rel) && $0.line == lit.line && $0.col == lit.col }
        if !covered { uncovered.append("\(shown):\(lit.line): \(lineText.trimmingCharacters(in: .whitespaces).prefix(110))") }
    }
}
if uncovered.isEmpty {
    print("  ✓ 한글 문자열이 모두 번역 자리이거나 로그, 번역 안 함 표시(한글 문자열 \(hangulCount)개)")
} else {
    problems.append("번역 자리가 아닌 한글 문자열 \(uncovered.count)개(String(localized:)로 감싸거나, 화면에 안 보이면 // 번역 안 함: <까닭>)")
    uncovered.prefix(ProcessInfo.processInfo.environment["ALL"] == nil ? 40 : 10_000).forEach { problems.append("  " + $0) }
}

// ── 언어 표 ──
let needed = keys.filter(hasHangul)
func specs(_ s: String) -> [String] {
    let re = try! NSRegularExpression(pattern: "%(?:\\d+\\$)?[-+ #0]*\\d*(?:\\.\\d+)?(?:ll|l|h|hh|q|z|t|j)?[@dDuUxXoOfeEgGcCsSpaA]")
    return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).map {
        let t = String(s[Range($0.range, in: s)!])
        return t.replacingOccurrences(of: "\\d+\\$", with: "", options: .regularExpression)
    }.sorted()
}
let langs = ((try? fm.contentsOfDirectory(atPath: locDir)) ?? []).filter { $0.hasSuffix(".lproj") }.sorted()
if !langs.contains("ko.lproj") || !langs.contains("en.lproj") { problems.append("ko.lproj와 en.lproj가 있어야 함(지금: \(langs))") }
for lang in langs {
    let file = "\(locDir)/\(lang)/Localizable.strings"
    guard let d = fm.contents(atPath: file) else { problems.append("\(lang): Localizable.strings 없음"); continue }
    let table: [String: String]
    do {
        table = (try PropertyListSerialization.propertyList(from: d, format: nil) as? [String: String]) ?? [:]
    } catch {
        if d.isEmpty || String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("/*") && !String(decoding: d, as: UTF8.self).contains("=") {
            table = [:]
        } else { problems.append("\(lang): 표를 읽지 못함(\(error.localizedDescription))"); continue }
    }
    let name = lang.replacingOccurrences(of: ".lproj", with: "")
    if name == "ko" {
        if !table.isEmpty { problems.append("ko: 표가 비어 있어야 함(한국어는 키가 그대로 보인다), 지금 \(table.count)개") }
        continue
    }
    let missing = needed.subtracting(table.keys).sorted()
    let unused = Set(table.keys).subtracting(keys).sorted()
    let badSpec = table.filter { specs($0.key) != specs($0.value) }.keys.sorted()
    let leftover = table.filter { hasHangul($0.value) }.keys.sorted()
    if missing.isEmpty && unused.isEmpty && badSpec.isEmpty && leftover.isEmpty {
        print("  ✓ \(name): 번역 \(table.count)개, 빠진 키 없음, 서식 자리 같음")
    }
    if !missing.isEmpty { problems.append("\(name): 번역 없는 키 \(missing.count)개"); missing.prefix(30).forEach { problems.append("    \"\($0)\"") } }
    if !unused.isEmpty { problems.append("\(name): 코드에서 쓰지 않는 키 \(unused.count)개"); unused.prefix(30).forEach { problems.append("    \"\($0)\"") } }
    if !badSpec.isEmpty { problems.append("\(name): 서식 자리가 키와 다른 번역 \(badSpec.count)개"); badSpec.prefix(30).forEach { problems.append("    \"\($0)\"") } }
    if !leftover.isEmpty { problems.append("\(name): 번역에 한글이 남은 키 \(leftover.count)개"); leftover.prefix(30).forEach { problems.append("    \"\($0)\"") } }
}

if problems.isEmpty { exit(0) }
problems.forEach { print("  ✗ " + $0) }
exit(1)
