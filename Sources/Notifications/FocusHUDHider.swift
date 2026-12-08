// FocusHUDHider.swift: 집중 모드 HUD 창 숨기기

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

/// 집중 모드를 켜고 끌 때 macOS가 메뉴 막대 아래(오른쪽 위)에 띄우는 HUD(MenuBarAgent 프로세스의 창)를 숨긴다.
/// 노치에 같은 내용을 띄우므로 중복을 없애려는 것이다.
///
/// 2026-12-06 확인: 층 101, 352×158(그림자 포함). 상태 파일이 바뀌고 0.1~0.5초 뒤 새 창으로 뜨고, 4~5초 뒤 사라지면서
/// 창도 없어진다(다시 쓰지 않음). 그래서 창을 화면 밖(위쪽 3000pt)으로 옮기기만 하고 되돌리지 않는다.
/// (예전엔 몇 초 뒤 되돌려서 아직 떠 있던 HUD가 다시 보였다.)
/// 가장 빨리 숨기려고 MenuBarAgent의 창 생성 알림(AXObserver)을 받아 그 자리에서 옮긴다. 놓칠 때를 위해
/// 집중 모드가 바뀐 뒤 1.5초 동안 0.025초마다 화면 창 목록도 확인한다.
/// 집중 모드가 바뀐 지 2초 안에 생긴 HUD 크기 창만 숨긴다(MenuBarAgent의 다른 창은 건드리지 않는다).
final class FocusHUDHider {
    private let lock = NSLock()
    private var _lastToggle = Date.distantPast
    private var lastToggle: Date {
        get { lock.lock(); defer { lock.unlock() }; return _lastToggle }
        set { lock.lock(); _lastToggle = newValue; lock.unlock() }
    }
    private var observer: AXObserver?
    private var observedPid: pid_t = 0
    private var searchUntil = Date.distantPast
    /// 창 생성 알림을 받는 전용 스레드의 런루프. 메인 스레드가 노치 애니메이션으로 바쁠 때 알림 처리가 밀려
    /// 시스템 HUD가 잠깐 보이는 일이 있어, UI와 상관없는 스레드에서 받는다.
    private var axRunLoop: CFRunLoop?

    init() {
        let ready = DispatchSemaphore(value: 0)
        let t = Thread { [weak self] in
            self?.axRunLoop = CFRunLoopGetCurrent()
            ready.signal()
            // 런루프가 바로 끝나지 않게 빈 포트를 하나 붙여 둔다
            RunLoop.current.add(NSMachPort(), forMode: .default)
            RunLoop.current.run()
        }
        t.name = "notchnoti.focushud"
        t.qualityOfService = .userInteractive
        t.start()
        ready.wait()
        observeMenuBarAgent()
    }

    /// 집중 모드가 바뀐 순간 부른다(메인 스레드)
    func toggled() {
        lastToggle = Date()
        observeMenuBarAgent()     // MenuBarAgent가 다시 시작됐으면 새로 감시한다
        searchUntil = Date().addingTimeInterval(1.5)
        axQueue.async { [weak self] in self?.search() }
    }

    func restore() {}   // 되돌리지 않는다(창은 저절로 없어진다)

    // MARK: 창 생성 알림

    private func observeMenuBarAgent() {
        guard let pid = Self.menuBarAgentPid() else {
            if observedPid == 0 { log("집중 모드 HUD: MenuBarAgent 프로세스를 찾지 못했습니다") }
            return
        }
        guard pid != observedPid else { return }
        var obs: AXObserver?
        let cb: AXObserverCallback = { _, element, _, refcon in
            guard let refcon else { return }
            Unmanaged<FocusHUDHider>.fromOpaque(refcon).takeUnretainedValue().created(element)
        }
        guard AXObserverCreate(pid, cb, &obs) == .success, let obs else {
            log("집중 모드 HUD: MenuBarAgent 창 생성 감시를 만들지 못했습니다")
            return
        }
        let app = AXUIElementCreateApplication(pid)
        let r = AXObserverAddNotification(obs, app, kAXWindowCreatedNotification as CFString,
                                          Unmanaged.passUnretained(self).toOpaque())
        CFRunLoopAddSource(axRunLoop ?? CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        if let rl = axRunLoop { CFRunLoopWakeUp(rl) }
        observer = obs
        observedPid = pid
        log("집중 모드 HUD: MenuBarAgent(pid \(pid)) 창 생성 감시 \(result(r))")
    }

    /// 새 창이 생기면(전용 스레드) HUD 크기면 바로 옮긴다. 시스템 HUD가 상태 파일보다 먼저 생길 수도 있어서
    /// 집중 모드 변화를 기다리지 않고 일단 숨기고, 1.5초 안에 집중 모드가 바뀌지 않았으면(다른 HUD) 원래 자리로 돌려놓는다.
    private func created(_ w: AXUIElement) {
        guard let f = frame(w), Self.looksLikeHUD(f) else { return }
        let at = Date()
        let r = setPosition(w, offscreenOrigin(f))
        log("집중 모드 HUD 숨기기(창 생성 즉시, 집중 모드 변화 \(String(format: "%.2f", at.timeIntervalSince(lastToggle)))초 뒤): \(result(r))")
        guard r == .success else { return }
        axQueue.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            let t = self.lastToggle
            let related = t > at.addingTimeInterval(-2) && t < at.addingTimeInterval(1.5)
            if !related, let now = frame(w), isOffscreen(now) {
                log("MenuBarAgent 창이 집중 모드와 상관없어 원래 자리로 돌려놓음: \(result(setPosition(w, f.origin)))")
            }
        }
    }

    // MARK: 예비: 화면 창 목록 확인

    private func search() {
        if let (pid, rect) = visibleHUD(), let w = axWindow(pid, rect), let f = frame(w) {
            log("집중 모드 HUD 숨기기(목록에서 찾음): \(result(setPosition(w, offscreenOrigin(f))))")
            return
        }
        guard Date() < searchUntil else { return }
        axQueue.asyncAfter(deadline: .now() + 0.025) { [weak self] in self?.search() }
    }

    private static func looksLikeHUD(_ f: CGRect) -> Bool {
        // HUD 크기이고, 어느 화면이든 그 화면 위쪽 300pt 안에 떠 있는 창(외장 모니터에 뜬 것도)
        guard (150...500).contains(f.width), (40...240).contains(f.height), let below = offsetBelowScreenTop(f) else { return false }
        return below < 300
    }

    /// MenuBarAgent 프로세스 번호(실행 파일 경로로 찾는다. 실행 중인 앱 목록에는 나오지 않았다)
    private static func menuBarAgentPid() -> pid_t? {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return nil }
        var pids = [pid_t](repeating: 0, count: Int(n) + 32)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var buf = [CChar](repeating: 0, count: 4096)
        for pid in pids.prefix(Int(max(count, 0))) where pid > 0 {
            if proc_pidpath(pid, &buf, UInt32(buf.count)) > 0, String(cString: buf).hasSuffix("/MenuBarAgent") { return pid }
        }
        return nil
    }

    /// 화면에 떠 있는 MenuBarAgent의 HUD 크기 창(CG 창 목록, 숨긴 것 제외)
    private func visibleHUD() -> (pid_t, CGRect)? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return nil }
        for w in list {
            guard (w[kCGWindowOwnerName as String] as? String) == "MenuBarAgent",
                  (w[kCGWindowLayer as String] as? Int ?? 0) >= 100,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
            if (200...500).contains(r.width), (60...240).contains(r.height), !isOffscreen(r) { return (pid, r) }
        }
        return nil
    }

    /// CG 창과 같은 손쉬운 사용 창(CG 크기에는 그림자가 들어 있어 AX 창이 그 안에 들어가면 같은 창으로 본다)
    private func axWindow(_ pid: pid_t, _ rect: CGRect) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        let wins = (attr(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        return wins.first { w in
            guard let f = frame(w) else { return false }
            return rect.insetBy(dx: -4, dy: -4).contains(f) && f.width > 100
        }
    }
}

/// 원래 배너를 화면에서 치운다.
/// 배너가 들어 있는 알림 센터 창을 화면 밖(위쪽 3000pt)으로 옮겨 바로 안 보이게 하고, 배너는 저절로
/// 사라지게(약 5.6초) 둔다. 그래야 알림이 알림 센터 목록과 기록(첨부된 프로필 사진 포함)에 남는다.
/// 배너가 사라진 뒤 창이 남아 있고 그 안에 다른 배너가 없으면 창을 원래 자리로 되돌린다.
/// --close-banner를 주면 예전처럼 '닫기' 동작도 보낸다(약 1.6초 만에 사라지지만 알림 센터에서도 지워진다).
/// 2026-12-05 실험: 창을 옮기면 배너가 화면에 보이지 않았다(사용자 확인). 취소 동작, 배너 자체 옮기기는 효과 없음.
/// 대상 배너 때문에 화면 밖으로 옮긴 알림 센터 창과 원래 자리(axQueue에서만 다룬다)
var hiddenBannerWindows: [(win: AXUIElement, home: CGPoint)] = []
