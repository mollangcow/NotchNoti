// SettingsWindow.swift: 메뉴 막대 아이콘과 설정 창

import Cocoa
import SwiftUI
import Combine
import ServiceManagement

// MARK: - 메뉴 막대 아이콘과 설정 창

final class SettingsController: NSObject {
    private var statusItem: NSStatusItem?
    private var visibleWatch: NSKeyValueObservation?
    private var window: NSWindow?

    func start() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.notchIcon()
        let menu = NSMenu()
        // 메뉴 항목 앞에 기호를 붙인다(macOS 26부터의 메뉴 모양)
        func menuItem(_ title: String, _ symbol: String, _ action: Selector, _ key: String) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.target = self
            i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            return i
        }
        menu.addItem(menuItem(String(localized: "설정…"), "gearshape", #selector(openSettings), ","))
        menu.addItem(menuItem(String(localized: "업데이트 확인…"), "arrow.down.circle", #selector(checkUpdates), ""))
        menu.addItem(menuItem(String(localized: "피드백 보내기…"), "bubble.left.and.text.bubble.right", #selector(sendFeedback), ""))
        menu.addItem(.separator())
        menu.addItem(menuItem(String(localized: "NotchNoti 종료"), "power", #selector(quit), "q"))
        item.menu = menu
        statusItem = item
        // 시스템 설정(메뉴 막대 → 메뉴 막대에서 허용)에서 아이콘을 끄고 켜는 것을 기록한다(아일랜드 위치 문제 점검용)
        visibleWatch = item.observe(\.isVisible, options: [.initial, .new]) { _, change in
            log("메뉴 막대 아이콘: \(change.newValue == true ? "보임" : "숨김")")
            NotificationCenter.default.post(name: AppSettings.changed, object: nil)   // 노치 배치를 다시 계산
        }
    }

    @objc func sendFeedback() { Feedback.open() }

    /// 설정 창 크기(고정)
    /// 창 크기(고정). --settings-height <pt>: 확인용 스냅숏에서 아래쪽 항목까지 보이게 창을 높인다
    static let size = NSSize(width: 556 + SettingsPage.listWidth, height: LaunchOptions.settingsHeight.first.flatMap(Double.init).map { CGFloat($0) } ?? 520)

    /// 설정 창: 왼쪽 사이드바와 오른쪽 내용(스크롤). 창 크기는 바뀌지 않는다.
    @objc func openSettings() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsRootView())
            host.sizingOptions = []
            let w = SettingsWindow(contentRect: NSRect(origin: .zero, size: Self.size),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.contentViewController = host
            w.setContentSize(Self.size)
            w.toolbarStyle = .unified   // 창 제목은 고른 항목 이름(일반, 알림 …)을 따른다
            // (제목 막대 아래까지 내용을 펼치면(fullSizeContentView) 창 제목이 첫 머리글과 겹쳐 쓰지 않는다.
            //  사이드바 글래스는 NavigationSplitView가 macOS 27에서 알아서 그린다.)
            w.isReleasedWhenClosed = false
            w.center()
            w.delegate = self
            window = w
        }
        // 설정 창이 열려 있는 동안만 Dock에 아이콘을 보인다(2026-12-22 상우님 요청). 닫으면 windowWillClose에서 되돌린다.
        if NSApp.mainMenu == nil { NSApp.mainMenu = appMenu() }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Dock에 보이는 동안 화면 위 메뉴 막대에 나오는 앱 메뉴(메뉴 막대 아이콘의 메뉴와 같은 항목)
    private func appMenu() -> NSMenu {
        let sub = NSMenu()
        func add(_ title: String, _ action: Selector, _ key: String) {
            sub.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
        }
        add(String(localized: "설정…"), #selector(openSettings), ",")
        add(String(localized: "업데이트 확인…"), #selector(checkUpdates), "")
        sub.addItem(.separator())
        add(String(localized: "NotchNoti 종료"), #selector(quit), "q")
        let top = NSMenuItem()
        top.submenu = sub
        let main = NSMenu()
        main.addItem(top)
        return main
    }

    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func checkUpdates() { UpdateChecker.shared.check(userInitiated: true) }

    /// 메뉴 막대 아이콘: 둥근 사각형(화면) 테두리 안쪽 위 가운데에 노치가 붙어 있는 모양.
    /// 템플릿 이미지라 메뉴 막대가 밝은지 어두운지에 맞춰 색이 바뀐다.
    static func notchIcon() -> NSImage {
        // 화면 테두리: 옆 메뉴 막대 앱(SplitBar)과 같은 박스 19×15.5pt, 모서리 반지름 4pt, 선 1.25pt
        // (2026-12-07 사용자 스크린숏에서, 크기를 아는 예전 NotchNoti 아이콘(16pt rectangle 기호, 18.5×14.5pt)과 견줘 잼.
        //  SF Symbol 크기로는 같은 박스와 모서리가 나오지 않아 직접 그린다)
        let size = NSSize(width: 23, height: 18)
        let box = CGRect(x: 2, y: 1.25, width: 19, height: 15.5)
        // 반지름은 상우님 요청으로 4.5 → 4 → 3.5(2026-12-07) → 4(2026-12-08)
        let line: CGFloat = 1.25, radius: CGFloat = 4
        let img = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.setLineWidth(line)
            let frame = box.insetBy(dx: line / 2, dy: line / 2)
            ctx.addPath(CGPath(roundedRect: frame, cornerWidth: radius - line / 2, cornerHeight: radius - line / 2, transform: nil))
            ctx.strokePath()
            // 노치: 박스 폭의 60%, 높이 3.5pt(2026-12-07: 더 낮고 넓게). 테두리 안쪽 윗변에 붙어 아래로 내려오고,
            // 양 끝은 테두리와 오목하게 이어진다
            let w = (box.width * 0.6).rounded(), h: CGFloat = 3.5
            let notch = CGRect(x: box.midX - w / 2, y: box.minY + line - 0.3, width: w, height: h)
            ctx.addPath(NotchShape(top: 1.1, bottom: 1.6).path(in: notch).cgPath)
            ctx.fillPath()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "NotchNoti"
        return img
    }

    /// 확인용: 설정 창의 몇 번째 탭을 보인다
    func selectTab(_ i: Int) { SettingsNav.shared.page = SettingsPage.allCases[min(max(i, 0), SettingsPage.allCases.count - 1)] }

    /// 확인용: 설정 창 모습을 PNG로 저장한다
    func snapshot(to path: String) {
        // 제목 막대와 도구 막대 탭까지 찍으려고 창 테두리 뷰(contentView의 부모)를 찍는다
        let window = window?.attachedSheet ?? window   // 열려 있는 시트(업데이트 내역)가 있으면 그것을 찍는다
        guard let v = window?.contentView?.superview ?? window?.contentView,
              let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

extension SettingsController: NSWindowDelegate {
    /// 업데이트 내역 시트가 열려 있어도 종료(⌘Q, 업데이트 설치 뒤 다시 켜기)가 막히지 않게 한다
    func window(_ window: NSWindow, willPositionSheet sheet: NSWindow, using rect: NSRect) -> NSRect {
        sheet.preventsApplicationTerminationWhenModal = false
        return rect
    }

    /// 설정 창을 닫으면 Dock 아이콘을 다시 없앤다
    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

/// 설정 창: ⌘W, ⌘C로 닫는다(2026-12-09 상우님 요청). 앱 메뉴에 닫기 항목이 없어 ⌘W도 기본으로는
/// 동작하지 않아 직접 받는다. 설정 창에는 글을 고르거나 입력하는 곳이 없어 ⌘C(복사)를 닫기에 써도 잃는 것이 없다.
/// 키는 자판 위치(keyCode)로 보고, 다른 자판 배열이면 글자로도 본다(한글 입력 중에도 같은 키로 닫히게).
final class SettingsWindow: NSWindow {
    static let closeKeys: [(code: UInt16, char: String)] = [(13, "w"), (8, "c")]   // kVK_ANSI_W, kVK_ANSI_C

    static func isCloseKey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown,
              event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command else { return false }
        let ch = event.charactersIgnoringModifiers?.lowercased() ?? ""
        return closeKeys.contains { $0.code == event.keyCode || $0.char == ch }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if Self.isCloseKey(event) {
            log("설정 창: 단축키로 닫음")
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
