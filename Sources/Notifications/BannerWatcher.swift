// BannerWatcher.swift: 알림 배너 감시(기본 방식)

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

// MARK: - 배너 감시

/// 알림 센터에 묻는 접근성 작업(배너 감시, 숨기기, 사라짐 확인)을 도는 스레드.
/// 다른 프로세스에 묻는 작업이라 가끔 오래 걸리는데, 메인 스레드에서 돌면 그동안 노치 애니메이션 프레임이 빠져 끊겨 보인다.
let axQueue = DispatchQueue(label: "notchnoti.ax", qos: .userInitiated)

final class BannerWatcher {
    var onBanner: (NotiItem, AXUIElement) -> Void = { _, _ in }
    /// 알림 센터에 붙었는지(손쉬운 사용 권한이 있고 알림 센터 프로세스를 찾음)
    private(set) var attached = false
    private var pid: pid_t = 0
    private var app: AXUIElement?
    private var observer: AXObserver?
    private var timer: DispatchSourceTimer?
    private var seen = Set<String>()
    /// 사용자가 연 알림 센터 목록의 항목인지. 2026-12-06 macOS 27 확인:
    /// - 새로 온 배너: 스크롤 영역 바로 아래에 배너 하나만 있다.
    /// - 알림 센터 목록: 배너들이 id=AXNotificationListItems 묶음 안에 있고, 위젯 묶음(AXOpaqueProviderGrid)과
    ///   위젯 편집 버튼(id=widget-editor-button)이 함께 생긴다.
    /// (알림 기록 DB로 이미 받은 알림인지 보려 했지만, 읽기 전용으로 열면 최근 기록이 든 임시 파일을 못 읽어 쓸 수 없었다)
    private func isListItem(_ banner: AXUIElement, in win: AXUIElement) -> Bool {
        if let parent = attr(banner, kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID(),
           str(parent as! AXUIElement, kAXIdentifierAttribute) == "AXNotificationListItems" { return true }
        func panelParts(_ el: AXUIElement, _ d: Int) -> Bool {
            guard d < 6 else { return false }
            if str(el, kAXIdentifierAttribute) == "widget-editor-button" || str(el, kAXIdentifierAttribute) == "AXNotificationListItems"
                || str(el, kAXSubroleAttribute) == "AXOpaqueProviderGrid" { return true }
            return children(el).contains { panelParts($0, d + 1) }
        }
        return panelParts(win, 0)
    }

    /// 진단: 지금 보이는 배너마다 알림 센터 목록 항목으로 판별되는지 남긴다
    func debugListCheck() {
        guard let appEl = app else { return }
        for w in windows(appEl) {
            var bs: [AXUIElement] = []
            findBanners(w, 0, into: &bs)
            log("진단: 배너 \(bs.count)개, 목록 항목 판별 \(bs.map { isListItem($0, in: w) })")
        }
    }

    /// 진단(--trace-nc): 알림 센터 창의 구조를 역할, 하위 역할, 식별자, 크기, 자식 수로만 남긴다(글자 내용은 남기지 않는다).
    func dumpWindows(_ why: String) {
        guard let appEl = app else { return }
        var lines: [String] = []
        func walk(_ el: AXUIElement, _ depth: Int) {
            guard depth < 9, lines.count < 400 else { return }
            let kids = children(el)
            let role = str(el, kAXRoleAttribute) ?? "?"
            let sub = str(el, kAXSubroleAttribute).map { "/\($0)" } ?? ""
            let ident = str(el, kAXIdentifierAttribute).map { " id=\($0)" } ?? ""
            let f = frame(el).map { " \(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" } ?? ""
            lines.append(String(repeating: "  ", count: depth) + role + sub + ident + f + " 자식\(kids.count)")   // 번역 안 함: 진단 로그
            for k in kids { walk(k, depth + 1) }
        }
        for w in windows(appEl) { walk(w, 0) }
        log("알림 센터 구조(\(why)):\n" + lines.joined(separator: "\n"))
    }

    /// 배너 감시는 axQueue에서 돈다. onBanner도 axQueue에서 불리므로 화면 갱신은 받는 쪽에서 메인으로 넘긴다.
    func start() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if AXIsProcessTrustedWithOptions(opts) {
            log("손쉬운 사용 권한: 허용됨")
            axQueue.async { self.attach() }
            return
        }
        log("손쉬운 사용 권한: 없음. 시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 NotchNoti를 켜 주세요.")
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] t in
            guard AXIsProcessTrusted() else { return }
            t.invalidate()
            log("손쉬운 사용 권한: 허용됨")
            axQueue.async { self?.attach() }
        }
    }

    /// axQueue에서 부른다.
    private func attach() {
        guard let nc = NSRunningApplication.runningApplications(withBundleIdentifier: ncBundleID).first else {
            log("알림 센터 프로세스를 찾지 못했습니다. 3초 뒤 다시 시도합니다.")
            axQueue.asyncAfter(deadline: .now() + 3) { self.attach() }
            return
        }
        pid = nc.processIdentifier
        let appEl = AXUIElementCreateApplication(pid)
        app = appEl
        log("알림 센터 연결: pid \(pid)")
        attached = true

        var obs: AXObserver?
        let cb: AXObserverCallback = { _, _, _, refcon in
            let watcher = Unmanaged<BannerWatcher>.fromOpaque(refcon!).takeUnretainedValue()
            axQueue.async { watcher.scan() }
        }
        if AXObserverCreate(pid, cb, &obs) == .success, let obs {
            observer = obs
            let refcon = Unmanaged.passUnretained(self).toOpaque()
            for n in [kAXWindowCreatedNotification, kAXCreatedNotification, kAXLayoutChangedNotification] {
                AXObserverAddNotification(obs, appEl, n as CFString, refcon)
            }
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        }
        // AX 알림이 빠지는 경우에 대비해 0.3초마다도 확인한다.
        timer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: axQueue)
        t.schedule(deadline: .now() + 0.3, repeating: 0.3)
        t.setEventHandler { [weak self] in self?.scan() }
        t.resume()
        timer = t
        scan(initial: true)
    }

    private func windows(_ appEl: AXUIElement) -> [AXUIElement] {
        var out = (attr(appEl, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        for c in children(appEl) where str(c, kAXRoleAttribute) == kAXWindowRole as String
            && !out.contains(where: { CFEqual($0, c) }) {
            out.append(c)
        }
        return out
    }

    /// id가 widgets-overlay-view인 요소의 하위 요소 수. 알림 센터 패널이 열리면 위젯이 들어올 것으로 본다.
    private func widgetChildren(_ el: AXUIElement, _ depth: Int = 0) -> Int {
        guard depth < 8 else { return 0 }
        if str(el, kAXIdentifierAttribute) == "widgets-overlay-view" { return children(el).count }
        for c in children(el) {
            let n = widgetChildren(c, depth + 1)
            if n > 0 { return n }
        }
        return 0
    }

    private func findBanners(_ el: AXUIElement, _ depth: Int, into out: inout [AXUIElement]) {
        guard depth < 12 else { return }
        if str(el, kAXSubroleAttribute) == "AXNotificationCenterBanner" {
            out.append(el)
            return
        }
        for c in children(el) { findBanners(c, depth + 1, into: &out) }
    }

    /// initial이 true면 이미 떠 있는 배너는 처리하지 않고 기억만 한다.
    func scan(initial: Bool = false) {
        guard let appEl = app else { return }
        if NSRunningApplication(processIdentifier: pid) == nil {
            log("알림 센터 프로세스가 종료되었습니다. 다시 연결합니다.")
            app = nil; observer = nil; timer?.cancel(); timer = nil
            axQueue.asyncAfter(deadline: .now() + 1) { self.attach() }
            return
        }

        var current = Set<String>()
        for win in windows(appEl) {
            var banners: [AXUIElement] = []
            findBanners(win, 0, into: &banners)
            // 한 번에 처음 보는 배너가 둘 이상 생기면, 새 알림이 아니라 사용자가 알림 센터 목록을 연 것이다
            // (NotchNoti가 꺼져 있던 동안 쌓인 알림들). 이때 창을 옮기면 알림 센터가 바로 닫혀 버린다.
            let keys = banners.map { str($0, kAXIdentifierAttribute) ?? str($0, kAXDescriptionAttribute) ?? "" }
            let fresh = keys.filter { !seen.contains($0) }
            if !initial, fresh.count >= 2 {
                log("처음 보는 배너 \(fresh.count)개가 한꺼번에 생겨 알림 센터 목록으로 보고 건너뜁니다.")
                keys.forEach { current.insert($0); seen.insert($0) }
                continue
            }
            for b in banners {
                let key = str(b, kAXIdentifierAttribute) ?? str(b, kAXDescriptionAttribute) ?? ""
                current.insert(key)
                guard !seen.contains(key) else { continue }
                seen.insert(key)
                guard !initial else { continue }

                // 알림 센터 패널(지난 알림 목록)이 열린 경우는 건너뛴다.
                // macOS 27에서는 새 배너 창도 화면 전체 크기라서 창 크기로는 구별할 수 없다.
                // 그래서 위젯 영역에 내용이 있는가, 목록 묶음(AXNotificationListItems) 안의 항목인가로 판별한다
                // (처음 보는 배너가 한꺼번에 둘 이상이면 위에서 이미 건너뛴다).
                // 예전엔 배너 윗변이 화면 위쪽 300pt 안인지도 봤는데, PiP 영상이 오른쪽 위에 있으면 macOS가 배너를
                // PiP 아래로 내려 띄워 이 조건에 걸렸다. 그래서 배너를 숨기지도 아일랜드에 띄우지도 못했다
                // (2026-12-07 다른 Mac 제보). 위치는 진단 기록에만 남긴다.
                if LaunchOptions.traceNc { dumpWindows("새 배너") }   // 번역 안 함: 진단 로그
                let bFrame = frame(b)
                let widgetCount = widgetChildren(win)
                log("새 배너 진단: 배너 위치 \(bFrame.map { "\($0)" } ?? "-") 창 안 배너 \(banners.count)개 위젯 하위 요소 \(widgetCount)개")
                if let f = bFrame, let below = offsetBelowScreenTop(f), below > 300 {
                    log("새 배너 진단: 화면 위에서 \(Int(below))pt 아래에 뜸(PiP 등으로 내려온 배너)")
                }
                if widgetCount > 0 || isListItem(b, in: win) {
                    log("알림 센터 목록이 열린 상태의 항목이라 건너뜁니다(창을 옮기지 않음).")
                    continue
                }

                guard let item = parseBanner(b) else {
                    // 다른 앱 알림의 내용(설명 문자열에 앱 이름, 제목, 본문이 들어 있다)은 남기지 않는다
                    log("대상이 아닌 앱의 배너(\(bannerShape(str(b, kAXDescriptionAttribute))))")
                    if NotiSources.allAppsOn { logUnknownBanner(b) }
                    revealHiddenWindow(of: b)
                    continue
                }
                // 알아본 앱이라도 시스템 알림이거나 설정에서 끈 앱이면 원래 배너를 그대로 둔다
                guard NotiSources.accepts(item.bundleID) else {
                    log("받지 않는 앱의 배너(\(NotiSources.isSystem(item.bundleID) ? "시스템 알림" : "설정에서 끔")): \(item.bundleID)")
                    NotiSources.noteSeen(item.bundleID)
                    revealHiddenWindow(of: b)
                    continue
                }
                NotiSources.noteSeen(item.bundleID)
                log("대상 배너: 앱=\(item.appName) 제목 \(lenOnly(item.title)) 부제목 \(lenOnly(item.subtitle)) 본문 \(lenOnly(item.body))")
                onBanner(item, b)
            }
        }
        seen.formIntersection(current)
    }
}

/// 진단: 모든 앱 알림을 켰는데 알아보지 못한 배너의 모양. 알림 내용은 남기지 않고 아는 앱 이름의 위치,
/// 배너의 속성 이름, 하위 요소의 역할과 식별자, 글자 수만 남긴다(2026-12-21 메시지 배너를 못 알아봄).
func logUnknownBanner(_ banner: AXUIElement) {
    let desc = clean(str(banner, kAXDescriptionAttribute) ?? "")
    var names: CFArray?
    AXUIElementCopyAttributeNames(banner, &names)
    var parts: [String] = []
    func walk(_ el: AXUIElement, _ depth: Int) {
        guard depth < 8, parts.count < 40 else { return }
        let role = str(el, kAXRoleAttribute) ?? "?"
        let ident = str(el, kAXIdentifierAttribute).map { " id=\($0)" } ?? ""
        let value = str(el, kAXValueAttribute).map { " 값\(clean($0).count)자" } ?? ""   // 번역 안 함: 진단 로그
        let d = str(el, kAXDescriptionAttribute).map { " 설명\(clean($0).count)자" } ?? ""   // 번역 안 함: 진단 로그
        parts.append(String(repeating: " ", count: depth) + role + ident + value + d)
        for c in children(el) { walk(c, depth + 1) }
    }
    walk(banner, 0)
    log("알아보지 못한 배너: \(AppNameIndex.shared.locate(desc)) / 속성 \((names as? [String]) ?? []) / 구조\n" + parts.joined(separator: "\n"))
}
