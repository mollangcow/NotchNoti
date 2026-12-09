// BannerDismiss.swift: 원래 배너 숨기기와 닫기

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

/// 대상이 아닌 앱의 배너가 우리가 숨겨 둔 알림 센터 창에 들어오면, 그 배너가 보이도록 창을 원래 자리로 되돌린다
/// (2026-12-08: 카카오톡·디스코드 배너를 숨긴 뒤 약 5초 안에 다른 앱 알림이 같은 창에 오면 함께 가려져 아무 데도 안 보였다).
/// 그 창에 아직 남아 있는 대상 배너도 잠깐 함께 보이지만, 다른 앱 알림을 놓치는 것보다 낫다.
func revealHiddenWindow(of banner: AXUIElement) {
    guard let win = windowOf(banner), let f = frame(win), isOffscreen(f),
          let i = hiddenBannerWindows.firstIndex(where: { CFEqual($0.win, win) }) else { return }
    let home = hiddenBannerWindows.remove(at: i).home
    log("대상이 아닌 앱의 배너가 숨긴 알림 센터 창에 와서 창을 되돌림: \(result(setPosition(win, home)))")
}

func dismissBanner(_ banner: AXUIElement) {
    let win = windowOf(banner)
    var home: CGPoint?
    if let win, let f = frame(win) {
        if !isOffscreen(f) {
            home = f.origin
            hiddenBannerWindows.removeAll { CFEqual($0.win, win) }
            hiddenBannerWindows.append((win, f.origin))
            log("알림 센터 창 숨기기: \(result(setPosition(win, offscreenOrigin(f))))")
        } else {
            log("알림 센터 창은 이미 숨겨져 있음")
        }
    } else {
        log("배너가 든 창을 찾지 못해 숨기지 못했습니다")
    }
    if LaunchOptions.closeBanner {
        if let raw = actionNames(banner).first(where: { ["닫기", "Close"].contains(actionLabel($0)) }) {   // 번역 안 함: 알림 센터 버튼 이름 맞추기
            log("원래 배너 닫기: \(result(AXUIElementPerformAction(banner, raw as CFString)))")
        } else {
            log("원래 배너에서 '닫기' 동작을 찾지 못했습니다. 동작 목록: \(actionNames(banner).map(actionLabel))")
        }
    }
    watchUntilGone(banner, since: Date()) {
        // 창이 배너와 함께 없어졌으면 할 일이 없다(숨긴 창 목록에서만 뺀다).
        if let win, str(win, kAXRoleAttribute) == nil { hiddenBannerWindows.removeAll { CFEqual($0.win, win) } }
        guard let win, str(win, kAXRoleAttribute) != nil else { return }
        let remaining = bannerCount(win)
        if remaining > 0 {
            log("창에 배너 \(remaining)개가 남아 있어 아직 되돌리지 않음")
            return
        }
        let target = home ?? CGPoint(x: 0, y: 0)
        hiddenBannerWindows.removeAll { CFEqual($0.win, win) }
        log("알림 센터 창 되돌리기: \(result(setPosition(win, target)))")
    }
}

/// 진단용(--dismiss-method): 닫는 방법 하나만 써 보고, 배너가 사라지기까지 걸린 시간을 0.1초 단위로 잰다.
///   none: 아무것도 안 함(기준)  close: '닫기' 동작 즉시  close-late: 배너가 다 들어온 뒤(1.5초) '닫기' 동작
///   cancel: 취소 동작  move-window: 알림 센터 창을 화면 밖으로 옮겼다가 배너가 사라지면 되돌린다
func trialDismiss(_ banner: AXUIElement, _ method: String) {
    let start = Date()
    func closeAction() {
        guard let raw = actionNames(banner).first(where: { actionLabel($0) == "닫기" || actionLabel($0) == "Close" }) else {   // 번역 안 함: 알림 센터 버튼 이름 맞추기
            log("시험[\(method)]: '닫기' 동작 없음"); return
        }
        log("시험[\(method)]: '닫기' 동작 \(result(AXUIElementPerformAction(banner, raw as CFString)))")
    }
    var restore: (() -> Void)?
    switch method {
    case "none":
        log("시험[none]: 아무것도 하지 않음")
    case "close":
        closeAction()
    case "close-late":
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { closeAction() }
    case "cancel":
        log("시험[cancel]: 취소 동작 \(result(AXUIElementPerformAction(banner, kAXCancelAction as CFString)))")
    case "move-window":
        guard let win = windowOf(banner), let orig = frame(win) else { log("시험[move-window]: 창 없음"); return }
        func move(_ x: CGFloat, _ y: CGFloat) -> AXError {
            var p = CGPoint(x: x, y: y)
            return AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!)
        }
        let r = move(offscreenOrigin(orig).x, offscreenOrigin(orig).y)
        log("시험[move-window]: 창 옮기기 \(result(r)) 옮긴 뒤 창 위치 \(frame(win).map { "\($0)" } ?? "-")")
        restore = {
            let r2 = move(orig.minX, orig.minY)
            log("시험[move-window]: 창 되돌리기 \(result(r2)) 창 위치 \(frame(win).map { "\($0)" } ?? "-")")
        }
    default:
        log("시험: 모르는 방법 \(method)")
    }
    func poll() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            var v: AnyObject?
            let t = Date().timeIntervalSince(start)
            if AXUIElementCopyAttributeValue(banner, kAXRoleAttribute as CFString, &v) == .invalidUIElement {
                log(String(format: "시험[\(method)]: 배너가 감지 후 %.1f초 만에 사라짐", t))
                restore?()
            } else if t > 15 {
                log("시험[\(method)]: 15초 넘게 남아 있음: 위치 \(frame(banner).map { "\($0)" } ?? "-")")
                restore?()
            } else {
                poll()
            }
        }
    }
    poll()
}

/// 배너가 실제로 사라지는 데 얼마나 걸리는지 0.1초마다 확인해 로그에 남긴다(최대 15초).
/// 배너가 사라지거나 15초가 지나면 then을 부른다(axQueue에서 확인한다).
func watchUntilGone(_ banner: AXUIElement, since start: Date, then: (() -> Void)? = nil) {
    axQueue.asyncAfter(deadline: .now() + 0.1) {
        var v: AnyObject?
        let elapsed = String(format: "%.1f", Date().timeIntervalSince(start))
        if AXUIElementCopyAttributeValue(banner, kAXRoleAttribute as CFString, &v) == .invalidUIElement {
            log("원래 배너가 \(elapsed)초 만에 사라짐")
            then?()
        } else if Date().timeIntervalSince(start) > 15 {
            log("원래 배너가 15초 넘게 남아 있음: 위치 \(frame(banner).map { "\($0)" } ?? "-")")
            then?()
        } else {
            watchUntilGone(banner, since: start, then: then)
        }
    }
}
