// NotchController+Dashboard.swift: 노치 제어 중 대시보드 열고 닫기

import Cocoa
import SwiftUI
import Combine
import CoreAudio

extension NotchController {
    // MARK: 대시보드


    /// 전체 화면 여부가 바뀌면 모양을 숨기거나 되살리고, 보일 내용을 다시 정한다. 전체 화면에서 나오면 메뉴 막대 높이를 다시 잰다.
    func setFullscreen(_ on: Bool) {
        guard on != model.fullscreen else { return }
        log("전체 화면 \(on ? "들어감" : "나옴")(\(ScreenInfo.name(screenID))): 기본 표시 \(on ? "숨김" : "다시 보임")")
        withAnimation(model.style.inlineAnim) { model.fullscreen = on }
        if !on { relayout() }
        refresh()
        if !demoMode { checkMouse() }
    }

    /// 이 화면의 메뉴 막대가 활성인지(NotchHub.checkActiveMenuBar). 비활성이면 아일랜드 알약을 흐리게 한다.
    func setMenuBarActive(_ on: Bool) {
        guard on != model.menuBarActive else { return }
        if model.form == .island { log("메뉴 막대 \(on ? "활성" : "비활성")(\(ScreenInfo.name(screenID))): 아일랜드 \(on ? "그대로" : "흐리게")") }
        withAnimation(.easeOut(duration: 0.2 * animScale)) { model.menuBarActive = on }
    }

    /// 마우스를 올렸을 때의 반응: 모양이 빠르게(0.09초) 6% 커졌다가 3%로 돌아와 머물고, 벗어나면 원래 크기로 돌아온다.
    /// 스프링 없이 ease-out만 쓴다(노치·아일랜드 움직임과 같은 규칙). 이모지 패널이 열려 있으면 반응하지 않는다.
    /// 아일랜드 숨김(대기 표시 "숨김")이어도 올리면 다른 옵션처럼 알약이 뜬다(shapeVisible).
    func hoverFeedback(_ inside: Bool) {
        bumpWork?.cancel()
        guard inside, !model.emojiMode, !model.clipboardMode else {
            if model.hovering || model.hoverScale != 1 {
                withAnimation(.easeOut(duration: 0.2 * animScale)) { model.hovering = false; model.hoverScale = 1 }
            }
            return
        }
        guard !model.hovering else { return }
        withAnimation(.easeOut(duration: 0.09 * animScale)) { model.hovering = true; model.hoverScale = 1.06 }
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.easeOut(duration: 0.18 * animScale)) { self?.model.hoverScale = 1.03 }
        }
        bumpWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09 * animScale, execute: work)
    }

    /// immediate: 데모처럼 지연 없이 바로 펼칠 때
    func hovered(_ inside: Bool, immediate: Bool = false) {
        hovering = inside
        hoverFeedback(inside)
        if !inside { releasePreview() }
        closeWork?.cancel()
        openWork?.cancel()
        // 이모지·클립보드 패널은 마우스가 아니라 키·버튼·바깥 누르기로만 닫는다
        if model.emojiMode || model.clipboardMode { return }
        // 알림 미리보기 위에서는 알림 센터를 열지 않고 ×를 보인다(previewCloseShown). 열려면 미리보기가 닫힌 뒤 다시 올린다.
        if inside, model.inline.hasButtons, !immediate { return }
        // 클릭으로 여는 설정이면 마우스를 올려도 열지 않는다(닫기는 마우스가 벗어날 때 그대로)
        if inside, AppSettings.string(.dashboardOpen, "hover") == "click", !immediate { return }
        if inside {
            guard !model.dashboard else { return }
            if immediate {
                openDashboard()
            } else {
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.hovering, !self.model.inline.hasButtons else { return }
                    self.openDashboard()
                }
                openWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + openDelay, execute: work)
            }
        } else {
            // 마우스가 벗어나도 바로 닫지 않고 0.3초 기다린다(그사이 돌아오면 그대로 둔다).
            let work = DispatchWorkItem { [weak self] in self?.closeDashboard() }
            closeWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
        }
    }

    func openDashboard() {
        guard !model.dashboard, !model.emojiMode, !model.clipboardMode else { return }
        updateList(animated: false)
        // 펼칠 때와 닫을 때 모두 ease-out(처음에 빠르게 움직이고 끝에서 천천히 멈춘다)
        model.dashFromIdle = model.inline == .none
        if model.inline == .notification, let at = notiShownAt {
            log("알림 인라인 가림: 대시보드가 열림(뜬 지 \(String(format: "%.1f", Date().timeIntervalSince(at)))초)")
        }
        model.expandedGroups = NotchModel.initialExpandedGroups
        model.controlCenterExpanded = false
        withAnimation(model.style.dashAnim) { model.dashboard = true }
        listTimer?.invalidate()
        listTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self, self.model.dashboard else { return }
            self.updateList()
        }
    }

    /// 제어 센터의 계산기 버튼: 알림 센터를 바로 닫고 이 화면에 계산기를 띄운다(인식 준비가 끝나기 전에는 아무 일도 하지 않는다)
    func openCalculator() {
        guard model.calculatorReady else { return }
        openOverlay { .calculator($0) }
    }

    /// 제어 센터의 스크롤 캡처 버튼과 단축키
    func openCapture() { openOverlay { .capture($0) } }

    /// 알림 센터를 닫고 이 화면을 덮는 기능(계산기, 스크롤 캡처)을 연다. 닫힐 때까지 노치는 마우스를 받지 않는다(calculatorOpen).
    private func openOverlay(_ event: (CalcPlace) -> NotchEvent) {
        guard !calculatorOpen else { return }
        if model.emojiMode { closeEmoji() }
        if model.clipboardMode { closeClipboard(backToDashboard: false) }
        openWork?.cancel(); closeWork?.cancel()
        hovering = false
        hoverFeedback(false)
        closeDashboard()
        calculatorOpen = true
        panel.ignoresMouseEvents = true
        onEvent(event(overlayPlace))
    }

    /// 이 화면에서 계산기와 스크롤 캡처의 카드가 뜰 자리
    var overlayPlace: CalcPlace {
        CalcPlace(screenID: screenID, size: screenFrame.size, notch: model.notch, hasNotch: model.hasNotch, topGap: model.style.topGap)
    }

    /// 다른 화면에서 시작한 스크롤 캡처가 이 화면도 덮는 동안 마우스를 받지 않는다
    func yieldToOverlay() {
        guard !calculatorOpen else { return }
        calculatorOpen = true
        panel.ignoresMouseEvents = true
    }

    func calculatorClosed() {
        guard calculatorOpen else { return }
        calculatorOpen = false
        waitsForExit = true
        if !demoMode { checkMouse() }
    }

    /// 단축키로 알림 센터를 연다. 마우스가 안으로 들어왔다가 나가면 평소처럼 닫힌다.
    func openDashboardByKey() {
        guard !calculatorOpen else { return }
        openWork?.cancel(); closeWork?.cancel()
        if model.emojiMode { closeEmoji() }
        if model.clipboardMode { closeClipboard(backToDashboard: false) }
        openDashboard()
        guard model.dashboard, !dashboardByKey else { return }
        dashboardByKey = true
        GlobalHotKey.dashboardEscape.set(Shortcut(keyCode: 53, mods: []))
        dashboardClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, !self.model.emojiMode, !self.model.clipboardMode else { return }
            self.closeDashboardByKey()
        }
    }

    /// 마우스가 위에 있어도 닫고, 벗어났다가 다시 올려야 열리게 한다
    func closeDashboardByKey() {
        openWork?.cancel(); closeWork?.cancel()
        hovering = false
        hoverFeedback(false)
        closeDashboard()
        guard !model.dashboard else { return }
        waitsForExit = true
        if !demoMode { checkMouse() }
    }

    /// 알림 센터가 어떻게 닫혔든 단축키로 열 때 건 감시를 거둔다
    func endDashboardByKey() {
        guard dashboardByKey else { return }
        dashboardByKey = false
        GlobalHotKey.dashboardEscape.set(nil)
        if let m = dashboardClickMonitor { NSEvent.removeMonitor(m); dashboardClickMonitor = nil }
    }

    /// 다른 화면에서 알림 센터가 열렸을 때: 이 화면의 것을 무엇이 열려 있든 바로 닫는다.
    /// 이모지, 클립보드 패널의 바깥 누르기 감시는 다른 앱으로 가는 클릭만 보아서, 다른 화면의 노치를 누르면 닫히지 않았다.
    func closeForOtherScreen() {
        openWork?.cancel(); closeWork?.cancel()
        if model.emojiMode { closeEmoji() } else if model.clipboardMode { closeClipboard(backToDashboard: false) } else {
            hovering = false
            closeDashboard()
        }
    }

    func closeDashboard() {
        guard model.dashboard, !model.emojiMode, !model.clipboardMode, !hovering, !scrubbing, !outputMenuOpen else { return }
        listTimer?.invalidate()
        withAnimation(model.style.dashCloseAnim) { model.dashboard = false }
        refresh()
    }
}
