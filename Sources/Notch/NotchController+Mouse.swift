// NotchController+Mouse.swift: 노치 제어 중 마우스 오버, 펼치기와 접기, 오른쪽 클릭 메뉴

import Cocoa
import SwiftUI
import Combine
import CoreAudio

extension NotchController {
    // MARK: 마우스

    /// 마우스가 움직일 때마다 검은 모양 안에 있는지 본다. 다른 앱 위에서 움직일 때는 전역 감시로,
    /// NotchNoti 창 위에서 움직일 때는 앱 안 감시로 받는다.
    func startMouseTracking() {
        let kinds: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: { [weak self] _ in self?.checkMouse(moved: true) }) {
            mouseMonitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: kinds, handler: { [weak self] e in
            self?.checkMouse(moved: true)
            return e
        }) {
            mouseMonitors.append(l)
        }
        // 알림 센터가 펼쳐져 있을 때 두 손가락 탭(오른쪽 클릭)하면 설정과 종료 메뉴를 띄운다(2026-12-07 상우님 요청).
        // 노치 창이 마우스를 받는 동안(모양 안)에만 이 창으로 오므로, 모양 밖의 오른쪽 클릭에는 반응하지 않는다.
        if let r = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown], handler: { [weak self] e in
            guard let self, e.window === self.panel, self.model.dashboard, !self.model.emojiMode, !self.model.clipboardMode, !self.outputMenuOpen else { return e }
            self.showAppMenu()
            return nil
        }) {
            mouseMonitors.append(r)
        }
    }

    /// 알림 센터의 오른쪽 클릭 메뉴: 설정…, NotchNoti 종료. 메뉴가 떠 있는 동안은 마우스가 모양 밖으로 나가도 닫지 않는다.
    func showAppMenu() {
        guard let view = panel.contentView else { return }
        let menu = NSMenu()
        menuTargets = []
        func add(_ title: String, symbol: String, key: String = "", _ run: @escaping () -> Void) {
            let target = MenuAction(run)
            menuTargets.append(target)
            let item = NSMenuItem(title: title, action: #selector(MenuAction.fire), keyEquivalent: key)
            item.target = target
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            menu.addItem(item)
        }
        add(String(localized: "설정…"), symbol: "gearshape", key: ",") { [weak self] in self?.onEvent(.openSettings) }
        menu.addItem(.separator())
        add(String(localized: "NotchNoti 종료"), symbol: "power", key: "q") { NSApp.terminate(nil) }
        log("알림 센터: 오른쪽 클릭 메뉴")
        let at = view.convert(panel.mouseLocationOutsideOfEventStream, from: nil)
        outputMenuOpen = true
        menu.popUp(positioning: nil, at: at, in: view)   // 메뉴가 닫힐 때까지 여기서 기다린다
        outputMenuOpen = false
        checkMouse()
    }

    func shapeChanged(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        if abs(size.height - shapeSize.height) > 1 || abs(size.width - shapeSize.width) > 1 {
            log("모양 크기: \(Int(size.width))×\(Int(size.height)) (대시보드=\(model.dashboard))")
        }
        shapeSize = size
        if !demoMode { checkMouse() }   // 마우스가 가만히 있어도 모양이 커지거나 줄면 다시 판정한다
    }

    /// 검은 모양(위쪽 오목 곡선 폭 10pt 포함)이 화면에서 차지하는 영역.
    /// 아일랜드는 모양 위 여백(topGap)까지 넣어, 마우스를 화면 맨 위로 밀어 올려도 안에 있는 것으로 본다.
    func shapeRect() -> CGRect {
        let ear = NotchShape.earWidth(10)   // 대시보드일 때 가장 큰 위쪽 곡선 폭
        let gap = model.shapeTopGap
        // 옆 알약(통화, 타이머)이 떠 있으면 그 자리까지 넣는다
        let side = model.sideTotal, left = model.sideTimerLeft ? side : 0
        // 살짝 펼친 알림은 카드만 넣는다(위쪽 틈까지 막으면 그 자리의 메뉴 막대를 누를 수 없다)
        return CGRect(x: screenFrame.midX + model.shapeShift - shapeSize.width / 2 - ear - left, y: screenFrame.maxY - gap - shapeSize.height,
                      width: shapeSize.width + ear * 2 + side, height: shapeSize.height + (model.peekShown ? 0 : gap))
    }

    /// moved: 마우스가 실제로 움직여서 부른 것인지(모양이 바뀌어 다시 보는 것이 아니라)
    func checkMouse(moved: Bool = false) {
        let p = NSEvent.mouseLocation
        let r = shapeRect()
        // 화면 맨 위 줄도 포함되게 윗변은 1pt 여유를 둔다
        var inside = p.x >= r.minX - 2 && p.x <= r.maxX + 2 && p.y >= r.minY - 2 && p.y <= r.maxY + 1
        // 아이콘을 피해 왼쪽으로 옮긴 알약에서 가운데로 알림 센터를 열면, 알약이 있던 자리도 안으로 본다(열리자마자 닫히지 않게)
        if model.dashboard { inside = inside || openedFrom.contains(p) } else { openedFrom = r }
        // 전체 화면에서는 마우스를 올려도 반응하지 않는다(메뉴 막대를 보려고 화면 위로 올릴 때 알림 센터가 열리지 않게).
        // 알림이 떠 있거나 알림 센터가 열려 있으면 평소처럼 누르고 볼 수 있게 둔다.
        if model.fullscreen && !model.inline.hasButtons && !model.dashboard { inside = false }
        if scrubbing || outputMenuOpen || clipboardDragging { return }   // 끄는 중이나 출력 기기 메뉴가 떠 있는 동안은 창이 마우스를 계속 받아야 한다
        if calculatorOpen { panel.ignoresMouseEvents = true; return }
        if waitsForExit {
            if inside { inside = false } else { waitsForExit = false }
        }
        panel.ignoresMouseEvents = !inside
        if inside != hovering { hovered(inside) }
        if moved && inside { holdPreview() }
    }

    func handleMusic(_ action: MusicAction) {
        switch action {
        case .command(let c):
            if c == 2 {
                // 재생/일시정지는 아이콘이 바로 바뀌도록 먼저 반영한다(곧 도우미가 실제 상태를 알려 준다).
                var m = model.music
                m.elapsed = m.position(at: Date())
                m.timestamp = Date()
                m.playing.toggle()
                m.rate = m.playing ? 1 : 0
                model.music = m
                if m.hasTrack { setCoverPaused(!m.playing, wait: false) }
            }
            if c == 5 { backPressedAt = Date() } else if c == 4 { backPressedAt = .distantPast }
            onEvent(.musicCommand(c))
        case .seek(let seconds):
            // 도우미가 새 위치를 알려 주기 전까지 막대가 되돌아가 보이지 않게 먼저 반영해 둔다.
            model.music.elapsed = seconds
            model.music.timestamp = Date()
            onEvent(.musicSeek(seconds))
        case .shuffle:
            // 누른 즉시 버튼을 바꿔 두고(다음 읽기에서 실제 상태로 맞춰진다) 음악 앱에 보낸다
            guard let on = model.modes.shuffle else { return }
            model.modes.shuffle = !on
            onEvent(.musicMode(.shuffle(!on)))
        case .cycleRepeat:
            guard let r = model.modes.repeatMode else { return }
            let next = PlaybackModes.nextRepeat(r, bundle: model.modes.bundle)
            model.modes.repeatMode = next
            onEvent(.musicMode(.repeatMode(next)))
        case .scrubbing(let on):
            scrubbing = on
            if !on { checkMouse() }   // 놓은 자리가 패널 밖이면 이제 닫는다
        case .close:
            onEvent(.musicClose)
        }
    }

    func layoutScreen() {
        let screen = screenProvider() ?? ScreenInfo.builtinOrMain()
        // --fake-no-notch: 노치가 없는 화면(외장 모니터)처럼 그려 본다(확인용)
        if !LaunchOptions.fakeNoNotch, screen.safeAreaInsets.top > 0,
           let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            model.notch = CGSize(width: screen.frame.width - l.width - r.width, height: screen.safeAreaInsets.top)
            model.hasNotch = true
        } else {
            // 노치가 없는 화면(외장 모니터 등): 아일랜드 체계. 메뉴 막대 위아래 가운데에 놓인 24pt 알약이고(Island.height),
            // 빈 알약의 폭은 높이에 비례한다. 인라인 내용은 inlineArtSize, inlineTop이 알약 높이에 맞춰 줄어든다.
            // 실제 메뉴 막대 창의 높이(없으면 24pt: macOS 26 이후 노치 없는 화면의 기본 메뉴 막대 높이)
            var bar = ScreenInfo.menuBarHeight(screen) ?? 24
            if let v = LaunchOptions.fakeMenubar.first.flatMap(Double.init) { bar = v }   // 확인용: 외장 모니터 메뉴 막대 높이 흉내
            let h = Island.height(menuBar: bar)
            model.islandTopGap = Island.topGap(menuBar: bar, scale: screen.backingScaleFactor)
            model.notch = CGSize(width: Island.idleWidth(height: h), height: h)
            model.hasNotch = false
        }
        screenFrame = screen.frame
        screenID = ScreenInfo.id(screen)
        model.barRoom = barRoomNow()
        widePanel = needsWidePanel(model.barRoom)
        // 대시보드는 화면 아래로 넘치지 않게: 화면 높이 − 노치(알약)와 위 여백 − 아래 여유 40pt, 최대 540pt
        let room = screen.frame.height - model.notch.height - model.style.topGap - model.dashHeaderExtra - 40
        model.dashboardMaxHeight = max(200, min(540, room))
        // 이미지 히어로 미리보기 최대 폭·높이(가로 최대 720pt, 세로 최대 680pt, 화면 밖으로 넘치지 않게 제한)
        model.heroMaxWidth = max(model.dashboardWidth, min(720, screen.frame.width - 120))
        model.heroMaxHeight = max(model.dashboardMaxHeight, min(680, room))
    }

    /// 화면이 바뀌었을 때(연결·해제, NotchHub가 다른 화면을 고름) 그 화면 위쪽 가운데로 옮긴다
    func relayout() {
        let before = screenID
        layoutScreen()
        setPanel(fixedPanelSize())
        refitInline()
        refresh()
        if before != screenID, !before.isEmpty { log("노치 화면 옮김: \(ScreenInfo.name(screenID))") }
        log("노치 배치(\(ScreenInfo.name(screenID))): 노치 \(Int(model.notch.width))×\(Int(model.notch.height)) 실제 노치=\(model.hasNotch)")
        // 위치 점검용(2026-12-07: 메뉴 막대 아이콘을 시스템 설정에서 끄면 아일랜드가 밀려 뜬다는 제보): 화면, 창 자리, 메뉴 막대 창 높이
        let sf = screenFrame, pf = panel.frame
        log("노치 자리: 화면 x\(Int(sf.minX)) y\(Int(sf.minY)) \(Int(sf.width))×\(Int(sf.height)), 창 x\(Int(pf.minX)) y\(Int(pf.minY)) \(Int(pf.width))×\(Int(pf.height)), 메뉴 막대 창 \(ScreenInfo.screen(withID: screenID).flatMap { ScreenInfo.menuBarWindowHeight($0) }.map { "\(Int($0))pt" } ?? "없음")")
    }

    /// 화면 배치(알약 높이 등)가 바뀌면 지금 떠 있는 인라인의 폭을 다시 잰다.
    /// 폭은 인라인 종류가 바뀔 때만 쟀기 때문에, 디스코드 통화 표시가 떠 있는 동안 메뉴 막대 높이를 다시 재면(화면 바뀜,
    /// 전체 화면에서 나옴, 해상도 바뀜) 아이콘은 커졌는데 알약 폭은 예전 그대로라 헤드셋 아이콘이 잘렸다(2026-12-08 제보).
    func refitInline() {
        model.restyle()
        switch model.inline {
        case .none: return
        case .notification: if let item = model.item { measure(item) }
        case .trackInfo: model.measureTrack(model.music)
        default: break
        }
        let w = model.wing(for: model.inline)
        guard abs(w - model.wing) > 0.5 else { return }
        log("인라인 폭 다시 맞춤: 칸 \(Int(model.wing)) → \(Int(w))")
        withAnimation(model.style.quickAnim) { model.wing = w }
    }

    /// 이 노치를 없앤다(모든 화면 표시에서 화면이 빠지거나 표시 방식을 바꿀 때)
    func stop() {
        closeEmoji()
        closeClipboard(backToDashboard: false)
        mouseMonitors.forEach { NSEvent.removeMonitor($0) }
        mouseMonitors.removeAll()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        if let o = frontObserver { NSWorkspace.shared.notificationCenter.removeObserver(o); frontObserver = nil }
        listTimer?.invalidate()
        refreshWork?.cancel(); closeWork?.cancel(); openWork?.cancel()
        idleTick?.invalidate(); idleTick = nil
        waveSub?.cancel()
        voiceWaveSub?.cancel()
        panel.orderOut(nil)
    }
}
