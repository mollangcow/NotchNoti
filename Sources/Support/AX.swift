// AX.swift: 손쉬운 사용(AX) API 도우미

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

// MARK: - AX 도우미

func attr(_ el: AXUIElement, _ name: String) -> AnyObject? {
    var v: AnyObject?
    guard AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success else { return nil }
    return v
}

func str(_ el: AXUIElement, _ name: String) -> String? {
    guard let v = attr(el, name) else { return nil }
    if let s = v as? String { return s.isEmpty ? nil : s }
    if let a = v as? NSAttributedString { return a.string.isEmpty ? nil : a.string }
    return nil
}

func children(_ el: AXUIElement) -> [AXUIElement] {
    (attr(el, kAXChildrenAttribute) as? [AXUIElement]) ?? []
}

func actionNames(_ el: AXUIElement) -> [String] {
    var names: CFArray?
    guard AXUIElementCopyActionNames(el, &names) == .success else { return [] }
    return (names as? [String]) ?? []
}

/// 사용자 지정 동작은 "Name:닫기\nTarget:..." 형태로 온다. 이름 부분만 꺼낸다.
func actionLabel(_ raw: String) -> String {
    guard raw.hasPrefix("Name:") else { return raw }
    return raw.split(separator: "\n").first.map { String($0.dropFirst(5)) } ?? raw
}

func parent(_ el: AXUIElement) -> AXUIElement? {
    guard let v = attr(el, kAXParentAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
}

/// 진단용: 요소 아래 트리의 역할, 식별자, 이름, 동작 목록을 로그에 적는다.
func dumpTree(_ el: AXUIElement, _ depth: Int = 0, maxDepth: Int = 7) {
    guard depth <= maxDepth else { return }
    let role = str(el, kAXRoleAttribute) ?? "-"
    let sub = str(el, kAXSubroleAttribute) ?? ""
    let id = str(el, kAXIdentifierAttribute) ?? ""
    let desc = clean(str(el, kAXDescriptionAttribute) ?? "").prefix(40)
    let title = clean(str(el, kAXTitleAttribute) ?? "").prefix(40)
    let acts = actionNames(el).map(actionLabel)
    log(String(repeating: "  ", count: depth)
        + "\(role) \(sub) id=\(id) desc=\(desc) title=\(title) 동작=\(acts)")
    for c in children(el) { dumpTree(c, depth + 1, maxDepth: maxDepth) }
}

/// 배너 주변(배너와 그 부모 아래)에서 '닫기' 버튼을 찾는다.
func findCloseButton(near banner: AXUIElement) -> AXUIElement? {
    let names = SystemLabels.close.union(SystemLabels.clear)   // macOS 언어마다 다른 이름(SystemLabels.swift)
    func search(_ el: AXUIElement, _ depth: Int) -> AXUIElement? {
        guard depth < 8 else { return nil }
        if str(el, kAXRoleAttribute) == kAXButtonRole as String {
            let label = clean(str(el, kAXDescriptionAttribute) ?? str(el, kAXTitleAttribute) ?? "")
            if names.contains(label) { return el }
        }
        for c in children(el) { if let b = search(c, depth + 1) { return b } }
        return nil
    }
    return search(banner, 0) ?? parent(banner).flatMap { search($0, 0) }
}

func frame(_ el: AXUIElement) -> CGRect? {
    guard let pv = attr(el, kAXPositionAttribute), let sv = attr(el, kAXSizeAttribute) else { return nil }
    var p = CGPoint.zero, s = CGSize.zero
    AXValueGetValue(pv as! AXValue, .cgPoint, &p)
    AXValueGetValue(sv as! AXValue, .cgSize, &s)
    return CGRect(origin: p, size: s)
}

/// 앱 이름과 사람 이름 앞뒤에 붙는 보이지 않는 방향 표시 문자(U+2068, U+2069 등)를 지운다.
func clean(_ s: String) -> String {
    let invisible: Set<Unicode.Scalar> = ["\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}",
                                          "\u{200E}", "\u{200F}", "\u{202A}", "\u{202B}",
                                          "\u{202C}", "\u{202D}", "\u{202E}"]
    let scalars = s.unicodeScalars.filter { !invisible.contains($0) }
    return String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
}
