// ScreenInfo.swift: 연결된 화면의 정보(ID, 이름, 메뉴 막대 높이, 전체 화면인지)

import Cocoa

enum ScreenInfo {
    /// 화면을 오래 알아볼 ID(디스플레이 UUID). 연결을 끊었다 다시 꽂아도 같다.
    static func id(_ s: NSScreen) -> String {
        guard let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(CGDirectDisplayID(n.uint32Value))?.takeRetainedValue(),
              let str = CFUUIDCreateString(nil, uuid) as String? else { return s.localizedName }
        return str
    }

    static func isBuiltin(_ s: NSScreen) -> Bool {
        guard let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
        return CGDisplayIsBuiltin(CGDirectDisplayID(n.uint32Value)) != 0
    }

    static func screen(withID id: String) -> NSScreen? { NSScreen.screens.first { Self.id($0) == id } }

    static func name(_ id: String) -> String {
        guard let s = screen(withID: id) else { return String(localized: "연결 안 됨") }
        return s.localizedName + (isBuiltin(s) ? String(localized: " (내장)") : "")
    }

    /// 노치가 있는 화면 → 내장 화면 → 주 화면 순서
    static func builtinOrMain() -> NSScreen {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
            ?? NSScreen.screens.first { isBuiltin($0) }
            ?? NSScreen.main ?? NSScreen.screens[0]
    }

    /// 마우스가 있는 화면
    static func underMouse() -> NSScreen? {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) }
    }

    /// 그 화면에 실제로 그려진 메뉴 막대의 높이. "디스플레이마다 별도의 스페이스"를 끄면 보조 화면의 visibleFrame에
    /// 메뉴 막대가 빠지지 않아(높이 0으로 읽힘) 실제 메뉴 막대 창(Window Server의 "Menubar", 층 24)의 크기를 본다.
    /// 2026-12-06 확인: 내장 화면 39pt, DELL 외장 모니터 30pt(visibleFrame으로는 0).
    /// 메뉴 막대가 가려져 있으면(전체 화면, 메뉴 막대 자동 가리기) 메뉴 막대 창이 화면 위에 없어 잴 수 없다. 그때는 이 화면에서
    /// 마지막으로 잰 높이를 쓴다(2026-12-07: 다른 Mac에서 아일랜드가 밀려 뜨는 문제 점검 중, 잴 수 없을 때 24pt로 그려
    /// 실제 메뉴 막대 높이와 어긋날 수 있었다). 잰 높이는 화면별로 저장해 앱을 다시 켜도 쓴다.
    static func menuBarHeight(_ s: NSScreen) -> CGFloat? {
        let key = id(s)
        var known = UserDefaults.standard.dictionary(forKey: SettingKey.menuBarHeights.rawValue) as? [String: Double] ?? [:]
        func remember(_ h: CGFloat) -> CGFloat {
            if known[key] != Double(h) { known[key] = Double(h); UserDefaults.standard.set(known, forKey: SettingKey.menuBarHeights.rawValue) }
            return h
        }
        if let h = menuBarWindowHeight(s) { return remember(h) }
        let visible = s.frame.maxY - s.visibleFrame.maxY
        if visible >= 16 { return remember(visible) }
        if let h = known[key] {
            log("메뉴 막대 높이: 지금은 잴 수 없어(가려짐) 지난번 값 \(Int(h))pt를 씀")
            return CGFloat(h)
        }
        return nil
    }

    /// 화면 위에 실제로 떠 있는 메뉴 막대 창(Window Server의 "Menubar", 층 24)의 높이. 가려져 있으면(전체 화면 등) nil.
    static func menuBarWindowHeight(_ s: NSScreen) -> CGFloat? {
        let primaryH = NSScreen.screens.first?.frame.height ?? s.frame.height
        let top = primaryH - s.frame.maxY                     // 그 화면 위쪽(CG 좌표: 주 화면 왼쪽 위 기준, 아래로 +)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in list {
            guard (w[kCGWindowOwnerName as String] as? String) == "Window Server",
                  (w[kCGWindowLayer as String] as? Int) == Int(CGWindowLevelForKey(.mainMenuWindow)),
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  abs((b["X"] ?? 0) - s.frame.minX) < 2, abs((b["Y"] ?? 0) - top) < 2,
                  abs((b["Width"] ?? 0) - s.frame.width) < 2,
                  let h = b["Height"], (16...60).contains(h) else { continue }
            return h
        }
        return nil
    }

    /// 그 화면이 전체 화면 앱(초록 버튼으로 들어간 전체 화면 등)으로 덮여 있는지(2026-12-07 상우님 요청).
    /// 두 가지가 함께일 때 전체 화면으로 본다:
    /// 1) 화면 위에 메뉴 막대 창이 떠 있지 않다(전체 화면에서는 메뉴 막대가 숨는다).
    /// 2) 다른 앱의 일반 층 창이 화면 폭 전체를 바닥까지 덮고, 위쪽이 화면 맨 위(노치 화면은 노치 바로 아래)에서 시작한다.
    /// 최대화한 창은 메뉴 막대가 보이므로 1)에서 빠진다.
    /// 메뉴 막대가 활성인 화면: 맨 앞 앱의 포커스된 창이 있는 화면(손쉬운 사용으로 읽음). 창이 없으면(빈 데스크톱을 누른
    /// Finder 등) 마우스가 있는 화면. 화면이 하나면 nil(늘 활성).
    static func activeScreenID() -> String? {
        let screens = NSScreen.screens
        guard screens.count > 1 else { return nil }
        let primaryHeight = screens.first?.frame.height ?? 0
        if let app = NSWorkspace.shared.frontmostApplication {
            let el = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(el, 0.2)
            if let w = attr(el, kAXFocusedWindowAttribute), CFGetTypeID(w) == AXUIElementGetTypeID(),
               let f = frame(w as! AXUIElement), f.width > 0 {
                let center = CGPoint(x: f.midX, y: primaryHeight - f.midY)   // 손쉬운 사용 좌표(위가 0) → 화면 좌표
                if let s = screens.first(where: { $0.frame.contains(center) }) { return id(s) }
            }
        }
        let m = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(m, $0.frame, false) }.map(id)
    }

    static func isFullScreen(_ s: NSScreen) -> Bool {
        guard menuBarWindowHeight(s) == nil else { return false }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return coversScreen(list, frame: s.frame, primaryHeight: NSScreen.screens.first?.frame.height ?? s.frame.height,
                            notchTop: s.safeAreaInsets.top, me: ProcessInfo.processInfo.processIdentifier)
    }

    /// 2)의 판정만(자체 점검용으로 창 목록을 받아 계산한다)
    static func coversScreen(_ list: [[String: Any]], frame: CGRect, primaryHeight: CGFloat, notchTop: CGFloat, me: Int32) -> Bool {
        let top = primaryHeight - frame.maxY
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  (w[kCGWindowOwnerPID as String] as? Int32) != me,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let x = b["X"] ?? 0, y = b["Y"] ?? 0, wd = b["Width"] ?? 0, ht = b["Height"] ?? 0
            if abs(x - frame.minX) < 1, abs(wd - frame.width) < 1,
               abs((y + ht) - (top + frame.height)) < 1, y - top < notchTop + 1 {
                return true
            }
        }
        return false
    }

    /// 연결된 화면 하나(설정의 목록과 미리보기)
    struct Connected: Identifiable, Equatable {
        let id: String, name: String, builtin: Bool, hasNotch: Bool
    }
    /// 연결된 화면 목록(내장 화면 먼저)
    static var connected: [Connected] {
        let all = NSScreen.screens.map {
            Connected(id: id($0), name: $0.localizedName, builtin: isBuiltin($0), hasNotch: $0.safeAreaInsets.top > 0)
        }
        return all.filter(\.builtin) + all.filter { !$0.builtin }
    }
    /// 지금 노치를 띄울 화면 ID
    static func targets(_ choice: DisplayChoice, _ screens: [Connected] = connected) -> [String] {
        guard !screens.isEmpty else { return [] }
        return choice.targets(screens.map { ($0.id, $0.builtin) }, fallback: id(builtinOrMain()))
    }
}
