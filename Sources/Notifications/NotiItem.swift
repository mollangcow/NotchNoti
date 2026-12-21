// NotiItem.swift: 알림 한 건과 배너 내용 읽기

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

// MARK: - 알림 내용

struct NotiItem: Identifiable {
    /// 목록에서 같은 알림을 같은 줄로 알아보기 위한 식별자. 알림 기록에서 읽은 알림은 "rec-기록번호"로 고정되고,
    /// 방금 받은(아직 기록에 없는) 알림은 임의 값이다. 매번 새 값을 붙이면 다시 읽을 때마다 모든 줄이 새로 생긴 줄로
    /// 처리되어 깜빡이고 호버 상태가 풀린다.
    var id = UUID().uuidString
    let appName: String
    let bundleID: String
    let title: String
    let subtitle: String?
    let body: String
    let icon: NSImage
    /// 보낸 사람 프로필 사진(있으면 앱 아이콘 대신 원형으로 보이고, 앱 아이콘은 작은 배지가 된다)
    var avatar: NSImage? = nil
    /// 알림이 온 시각
    var date = Date()
}

/// 앱 아이콘. 디스크에서 불러오는 데 시간이 걸려서(화면을 그릴 때마다 부르면 애니메이션이 끊긴다) 한 번 불러오면 기억해 둔다.
private let appIconCache = NSCache<NSString, NSImage>()
func appIcon(_ bundleID: String) -> NSImage {
    if let cached = appIconCache.object(forKey: bundleID as NSString) { return cached }
    let icon: NSImage
    if !bundleID.isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
        icon = NSWorkspace.shared.icon(forFile: url.path)
    } else {
        icon = NSImage(systemSymbolName: "bell.fill", accessibilityDescription: nil) ?? NSImage()
    }
    appIconCache.setObject(icon, forKey: bundleID as NSString)
    return icon
}

/// 배너 설명의 맨 앞이 고정 대상(카카오톡, 디스코드) 앱 이름인지(그 밖의 앱은 NotiSources.resolve가 앱 이름 목록에서 찾는다). 이름 뒤에는 띄어쓰기가 오는 게 보통이지만(2026-12-06 이 Mac),
/// macOS 버전이나 언어에 따라 쉼표, 쌍점, 줄바꿈이 올 수 있어 글자가 아닌 문자면 모두 받는다.
func matchTarget(_ desc: String) -> (TargetApp, String)? {
    for t in targets {
        for name in t.names where desc.hasPrefix(name) {
            let rest = desc.dropFirst(name.count)
            guard let c = rest.first else { return (t, name) }
            if !(c.isLetter || c.isNumber) { return (t, name) }
        }
    }
    return nil
}

/// 대상이 아닌 배너의 모양(내용은 빼고 길이와 구분 문자 종류만). 다른 Mac에서 카카오톡 배너를 못 알아볼 때 원인을 찾는 데 쓴다.
func bannerShape(_ raw: String?) -> String {
    let desc = clean(raw ?? "")
    guard !desc.isEmpty else { return "설명 없음" }   // 번역 안 함: 진단 로그(배너 모양)
    let seps: [(Character, String)] = [(" ", "띄어쓰기"), (",", "쉼표"), (":", "쌍점"), ("\n", "줄바꿈"), ("·", "가운뎃점")]   // 번역 안 함: 진단 로그(배너 모양)
    let first = desc.firstIndex { c in seps.contains { $0.0 == c } }
    let head = first.map { desc.distance(from: desc.startIndex, to: $0) } ?? desc.count
    let kind = first.flatMap { i in seps.first { $0.0 == desc[i] }?.1 } ?? "없음"   // 번역 안 함: 진단 로그(배너 모양)
    let lower = desc.lowercased()
    let kakao = lower.contains("카카오") || lower.contains("kakao")   // 번역 안 함: 진단 로그(배너 모양)
    return "설명 \(desc.count)자, 앞 낱말 \(head)자, 첫 구분 문자 \(kind), 카카오 낱말 \(kakao ? "있음" : "없음")"   // 번역 안 함: 진단 로그(배너 모양)
}

/// 배너 요소에서 앱 이름, 제목, 부제목, 본문을 읽는다. 알아보지 못한 앱이면 nil.
func parseBanner(_ banner: AXUIElement) -> NotiItem? {
    let desc = clean(str(banner, kAXDescriptionAttribute) ?? "")
    guard let (name, bundleID) = NotiSources.resolve(desc) else { return nil }

    var byID: [String: String] = [:]
    var ordered: [String] = []
    func walk(_ el: AXUIElement, _ depth: Int) {
        guard depth < 10 else { return }
        if str(el, kAXRoleAttribute) == kAXStaticTextRole as String, let v = str(el, kAXValueAttribute) {
            let text = clean(v)
            ordered.append(text)
            if let id = str(el, kAXIdentifierAttribute) { byID[id] = text }
        }
        for c in children(el) { walk(c, depth + 1) }
    }
    walk(banner, 0)

    let title = byID["title"] ?? ordered.first ?? name
    let subtitle = byID["subtitle"]
    let body = byID["body"] ?? (ordered.count > 1 ? ordered.last! : "")
    return NotiItem(appName: name, bundleID: bundleID, title: title,
                    subtitle: subtitle, body: body, icon: appIcon(bundleID))
}
