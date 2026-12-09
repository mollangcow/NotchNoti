// AXWindows.swift: AX 요소의 창과 화면 위치 도우미

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

func settable(_ el: AXUIElement, _ name: String) -> Bool {
    var b: DarwinBoolean = false
    return AXUIElementIsAttributeSettable(el, name as CFString, &b) == .success && b.boolValue
}

/// 요소에서 위로 올라가며 AXWindow를 찾는다.
func windowOf(_ el: AXUIElement) -> AXUIElement? {
    var cur: AXUIElement? = el
    for _ in 0..<10 {
        guard let c = cur else { return nil }
        if str(c, kAXRoleAttribute) == kAXWindowRole as String { return c }
        cur = parent(c)
    }
    return nil
}

func result(_ r: AXError) -> String { r == .success ? "성공" : "실패(\(r.rawValue))" }   // 번역 안 함: 진단 로그

/// 요소 아래에 남아 있는 알림 배너 수
func bannerCount(_ el: AXUIElement, _ depth: Int = 0) -> Int {
    guard depth < 12 else { return 0 }
    if str(el, kAXSubroleAttribute) == "AXNotificationCenterBanner" { return 1 }
    return children(el).reduce(0) { $0 + bannerCount($1, depth + 1) }
}

/// 화면 밖으로 옮겨 숨기기: 고정된 y(예전 -1000)가 아니라 실제 화면 배치로 판단한다.
/// 2026-12-06 고침: 외장 모니터가 내장 화면 위에 있으면 그 화면이 통째로 y −1440~0이라, 외장 모니터에 뜬
/// 시스템 집중 모드 창(과 알림 센터 창)을 "이미 숨긴 창"으로 보고 건너뛰었다.

/// 연결된 모든 화면(손쉬운 사용·CG 창 좌표: 주 화면 왼쪽 위 기준, 아래로 +). 어느 스레드에서 불러도 된다.
func axScreenRects() -> [CGRect] {
    var n: UInt32 = 0
    guard CGGetActiveDisplayList(0, nil, &n) == .success, n > 0 else { return [] }
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(n))
    guard CGGetActiveDisplayList(n, &ids, &n) == .success else { return [] }
    return ids.prefix(Int(n)).map { CGDisplayBounds($0) }
}

/// 창이 어느 화면에도 걸리지 않으면 숨긴 것(화면 밖으로 옮긴 것)으로 본다
/// screens: 점검(--selftest)에서 화면 배치를 흉내 낼 때만 넘긴다
func isOffscreen(_ f: CGRect, screens: [CGRect] = axScreenRects()) -> Bool { !screens.contains { $0.intersects(f) } }

/// 숨길 자리: 모든 화면보다 3000pt 더 위. 화면을 어떻게 배치했든 어느 화면에도 걸리지 않는다.
func offscreenOrigin(_ f: CGRect, screens: [CGRect] = axScreenRects()) -> CGPoint {
    let top = screens.map(\.minY).min() ?? 0
    return CGPoint(x: f.minX, y: top - f.height - 3000)
}

/// 창 윗변이 그 창이 걸친 화면의 윗변에서 몇 pt 아래에 있는지(어느 화면에도 없으면 nil)
func offsetBelowScreenTop(_ f: CGRect, screens: [CGRect] = axScreenRects()) -> CGFloat? {
    guard let s = screens.first(where: { $0.contains(CGPoint(x: f.midX, y: f.minY + 1)) }) else { return nil }
    return f.minY - s.minY
}

func setPosition(_ el: AXUIElement, _ p: CGPoint) -> AXError {
    var p = p
    return AXUIElementSetAttributeValue(el, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!)
}
