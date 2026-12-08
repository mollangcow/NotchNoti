// NotchController.swift: 노치 창과 제어(NotchController): 창 배치, 인라인 폭 계산, 마우스 오버, 알림과 HUD 순서.

import Cocoa
import SwiftUI
import Combine
import CoreAudio

// MARK: - 창과 제어

/// 키 창이 될 수 있는 패널(이모지 패널의 포커스를 돌려줄 때 잠깐 쓰는 보이지 않는 창)
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class NotchPanel: NSPanel {
    /// 이모지 검색창에 글자를 칠 수 있게, 이모지 패널이 열려 있는 동안만 키 창(입력 포커스)이 될 수 있다.
    /// 다른 앱을 앞으로 가져오지 않는 패널이라 키 창이 돼도 쓰던 앱은 그대로 앞에 있다.
    var allowKey = false
    override var canBecomeKey: Bool { allowKey }
    override var canBecomeMain: Bool { false }
}

/// 앞에 있지 않은 창에서도 첫 클릭부터 버튼이 눌리게 한다.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct ShapeSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    /// 크기를 보내지 않는 다른 뷰는 기본값(0)을 내므로, 0이 아닌 값만 남긴다.
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let n = nextValue()
        if n != .zero { value = n }
    }
}

final class NotchController {
    let model = NotchModel()
    private let panel: NotchPanel
    private var hovering = false
    private var notiUntil = Date.distantPast
    private var hudUntil = Date.distantPast
    private var notiWing: CGFloat = 60
    /// 지금 떠 있는 알림의 크기 규격(NotiSize)
    private(set) var notiSize = NotiSize.small
    /// 알림 인라인이 뜬 시각(몇 초 떠 있었는지 로그에 남기려고)
    private var notiShownAt: Date?
    private var refreshWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var openWork: DispatchWorkItem?
    /// 마우스를 올린 뒤 이만큼(초) 머물러야 대시보드를 펼친다(스치듯 지나갈 때는 펼치지 않는다)
    private let openDelay: TimeInterval = 0.2
    private var listTimer: Timer?
    private var screenFrame = CGRect.zero
    /// 지금 검은 노치 모양의 크기(오목 곡선 제외). 마우스가 이 안에 있는지로 대시보드를 열고 닫는다.
    private var shapeSize = CGSize(width: 200, height: 32)
    private var mouseMonitors: [Any] = []
    /// 위쪽 오목 곡선이 양옆으로 튀어나오는 만큼 창을 더 넓힌다.
    private let earPad: CGFloat = 18   // ≥ NotchShape.earWidth(10)
    /// NotchNoti가 받은 최근 알림. 알림 기록에 반영되기 전(약 5초) 목록의 빈틈을 메운다.
    private var recent: [NotiItem] = []

    var onMusicCommand: (Int) -> Void = { _ in }
    var onMusicSeek: (Double) -> Void = { _ in }
    var onMusicMode: (MusicModeAction) -> Void = { _ in }
    /// 대시보드가 열리고 닫힐 때(셔플, 반복 상태를 열려 있는 동안만 읽는다)
    var onDashboard: (Bool) -> Void = { _ in }
    /// 대시보드 디스코드 보이스 카드의 버튼(마이크, 헤드셋, 연결 끊기)
    var onVoiceAction: (VoiceAction) -> Void = { _ in }
    /// 통화 카드의 눈 버튼을 눌렀을 때(모든 화면에 함께 적용하려고 NotchHub가 받는다)
    var onVoiceHide: (Bool) -> Void = { _ in }
    /// 알림 센터의 오른쪽 클릭 메뉴에서 "설정…"을 골랐을 때
    var onOpenSettings: () -> Void = {}
    /// 재생 막대를 끄는 중. 이때는 마우스가 패널 밖으로 나가도 닫지 않고, 마우스를 계속 받는다.
    private var scrubbing = false
    /// 알림 센터에 남아 있는 대상 앱 알림(최신순). 읽을 수 없으면 nil.
    var listProvider: () -> [NotiItem]? = { nil }
    /// 파형이 화면에 보이는지가 바뀔 때 알린다(안 보이면 소리 탭을 끄는 데 쓴다)
    var onWaveformVisible: (Bool) -> Void = { _ in }
    private(set) var waveformVisible = false
    private var waveSub: AnyCancellable?
    private var dashSub: AnyCancellable?
    /// 이 노치를 띄울 화면을 알려 준다(NotchHub가 정한다). nil이면 노치 있는 화면, 없으면 주 화면.
    var screenProvider: () -> NSScreen? = { nil }
    /// 지금 이 노치가 떠 있는 화면의 ID(디스플레이 UUID)
    private(set) var screenID = ""
    private var observers: [NSObjectProtocol] = []
    private var frontObserver: NSObjectProtocol?
    /// 마지막으로 맨 앞에 있던 앱(NotchNoti 자신은 뺀다: 설정 창을 열어도 브라우저에서 넘어간 것으로 보지 않게)
    private var lastFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    /// 맨 앞 앱의 번들 ID(점검(SelfTest)이 바꿔 끼운다)
    lazy var frontBundle: () -> String? = { [weak self] in self?.lastFront }

    init() {
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        // 창은 크기를 바꾸지 않고 늘 최대 크기로 둔다. 마우스는 검은 모양 안에 있을 때만 받는다(mouseMoved).
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        let view = NotchView(model: model,
                             onTapInline: { [weak self] in self?.tappedInline() },
                             onShapeSize: { [weak self] in self?.shapeChanged($0) },
                             onMusic: { [weak self] in self?.handleMusic($0) },
                             onOpenItem: { [weak self] in self?.openFromList($0) },
                             onClearAll: { [weak self] in self?.clearAll() },
                             onDismissItem: { [weak self] in self?.dismiss($0) },
                             onEmoji: { [weak self] in self?.pickEmoji($0) },
                             onVoice: { [weak self] in self?.onVoiceAction($0) },
                             onVoiceHide: { [weak self] in
                                 guard let self else { return }
                                 self.onVoiceHide(!self.model.voiceHidden)
                             },
                             onOutputMenu: { [weak self] in self?.showOutputMenu() })
        panel.contentView = FirstMouseHostingView(rootView: view)
    }

    /// 노치 자리에 창을 띄워 둔다.
    /// 창 크기를 바꾸면 macOS가 한 프레임 동안 이전 내용을 커진 창의 아래쪽(화면 중간쯤)에 그리는 문제가 있어서,
    /// 창은 대시보드까지 들어가는 최대 크기로 고정하고 그 안에서 모양만 움직인다.
    func start() {
        layoutScreen()
        setPanel(fixedPanelSize())
        panel.orderFrontRegardless()
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.relayout()
            // 해상도를 바꾸면 메뉴 막대 창이 알림보다 늦게 새 높이로 바뀔 수 있어, 1초 뒤 한 번 더 잰다
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.relayout() }
        })
        if !demoMode { startMouseTracking() }
        // 웹 재생을 멈춘 뒤 다른 앱으로 넘어가면 음악 표시를 내린다(pausedUntil). 맨 앞 앱이 바뀔 때마다 다시 판단한다.
        frontObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                                         object: nil, queue: .main) { [weak self] note in
            guard let self,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
            self.lastFront = app.bundleIdentifier
            guard self.pausedSince != nil else { return }
            if MusicSource.source(of: self.pausedBundle) == .web && !self.frontIsBrowser { self.webPauseLeft = true }
            self.refresh()
        }
        // 소리 출력 기기: 처음 목록을 읽고, 기기가 바뀌면 다시 읽는다
        refreshOutputs()
        AudioOutput.observe { [weak self] in self?.refreshOutputs() }
        // 창이 가려지면(화면 잠금, 디스플레이 꺼짐 등) 파형 그리기를 멈춘다
        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                               object: panel, queue: .main) { [weak self] _ in
            guard let self else { return }
            let on = self.panel.occlusionState.contains(.visible)
            if on != self.model.panelOnScreen {
                self.model.panelOnScreen = on
                log("노치 창 \(on ? "보임" : "가려짐"): 파형 \(on ? "다시 그림" : "멈춤")")
            }
        })
        // 파형이 실제로 보이는 경우: 음악(또는 곡 정보) 인라인, 대시보드 닫힘, 창이 화면에 보임
        waveSub = Publishers.CombineLatest3(model.$inline, model.$dashboard, model.$panelOnScreen)
            .map { inline, dash, on in on && !dash && (inline == .music || inline == .trackInfo || inline == .musicVoice) }
            .removeDuplicates()
            .sink { [weak self] v in
                guard let self else { return }
                self.waveformVisible = v
                DispatchQueue.main.async { self.onWaveformVisible(v) }
            }
        dashSub = model.$dashboard.removeDuplicates().sink { [weak self] open in
            DispatchQueue.main.async { self?.onDashboard(open) }
        }
        log("노치 배치: 화면 \(screenFrame.size) 노치 \(model.notch) (실제 노치=\(model.hasNotch)) 창 \(panel.frame.size)")
    }

    // MARK: 마우스

    /// 마우스가 움직일 때마다 검은 모양 안에 있는지 본다. 다른 앱 위에서 움직일 때는 전역 감시로,
    /// NotchNoti 창 위에서 움직일 때는 앱 안 감시로 받는다.
    private func startMouseTracking() {
        let kinds: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: { [weak self] _ in self?.checkMouse() }) {
            mouseMonitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: kinds, handler: { [weak self] e in
            self?.checkMouse()
            return e
        }) {
            mouseMonitors.append(l)
        }
        // 알림 센터가 펼쳐져 있을 때 두 손가락 탭(오른쪽 클릭)하면 설정과 종료 메뉴를 띄운다(2026-12-07 상우님 요청).
        // 노치 창이 마우스를 받는 동안(모양 안)에만 이 창으로 오므로, 모양 밖의 오른쪽 클릭에는 반응하지 않는다.
        if let r = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown], handler: { [weak self] e in
            guard let self, e.window === self.panel, self.model.dashboard, !self.model.emojiMode, !self.outputMenuOpen else { return e }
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
        add("설정…", symbol: "gearshape", key: ",") { [weak self] in self?.onOpenSettings() }
        menu.addItem(.separator())
        add("NotchNoti 종료", symbol: "power", key: "q") { NSApp.terminate(nil) }
        log("알림 센터: 오른쪽 클릭 메뉴")
        let at = view.convert(panel.mouseLocationOutsideOfEventStream, from: nil)
        outputMenuOpen = true
        menu.popUp(positioning: nil, at: at, in: view)   // 메뉴가 닫힐 때까지 여기서 기다린다
        outputMenuOpen = false
        checkMouse()
    }

    private func shapeChanged(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        if abs(size.height - shapeSize.height) > 1 || abs(size.width - shapeSize.width) > 1 {
            log("모양 크기: \(Int(size.width))×\(Int(size.height)) (대시보드=\(model.dashboard))")
        }
        shapeSize = size
        if !demoMode { checkMouse() }   // 마우스가 가만히 있어도 모양이 커지거나 줄면 다시 판정한다
    }

    /// 검은 모양(위쪽 오목 곡선 폭 10pt 포함)이 화면에서 차지하는 영역.
    /// 아일랜드는 모양 위 여백(topGap)까지 넣어, 마우스를 화면 맨 위로 밀어 올려도 안에 있는 것으로 본다.
    private func shapeRect() -> CGRect {
        let ear = NotchShape.earWidth(10)   // 대시보드일 때 가장 큰 위쪽 곡선 폭
        let gap = model.style.topGap
        // 아일랜드 사이드 캡슐이 떠 있으면 그 자리(오른쪽)까지 넣는다
        let side = model.sideCapsuleShown ? Island.splitGap + model.sideCapsuleWidth : 0
        return CGRect(x: screenFrame.midX - shapeSize.width / 2 - ear, y: screenFrame.maxY - gap - shapeSize.height,
                      width: shapeSize.width + ear * 2 + side, height: shapeSize.height + gap)
    }

    private func checkMouse() {
        let p = NSEvent.mouseLocation
        let r = shapeRect()
        // 화면 맨 위 줄도 포함되게 윗변은 1pt 여유를 둔다
        var inside = p.x >= r.minX - 2 && p.x <= r.maxX + 2 && p.y >= r.minY - 2 && p.y <= r.maxY + 1
        // 전체 화면에서는 마우스를 올려도 반응하지 않는다(메뉴 막대를 보려고 화면 위로 올릴 때 알림 센터가 열리지 않게).
        // 알림이 떠 있거나 알림 센터가 열려 있으면 평소처럼 누르고 볼 수 있게 둔다.
        if model.fullscreen && model.inline != .notification && !model.dashboard { inside = false }
        if scrubbing || outputMenuOpen { return }   // 끄는 중이나 출력 기기 메뉴가 떠 있는 동안은 창이 마우스를 계속 받아야 한다
        panel.ignoresMouseEvents = !inside
        if inside != hovering { hovered(inside) }
    }

    private func handleMusic(_ action: MusicAction) {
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
            }
            onMusicCommand(c)
        case .seek(let seconds):
            // 도우미가 새 위치를 알려 주기 전까지 막대가 되돌아가 보이지 않게 먼저 반영해 둔다.
            model.music.elapsed = seconds
            model.music.timestamp = Date()
            onMusicSeek(seconds)
        case .shuffle:
            // 누른 즉시 버튼을 바꿔 두고(다음 읽기에서 실제 상태로 맞춰진다) 음악 앱에 보낸다
            guard let on = model.modes.shuffle else { return }
            model.modes.shuffle = !on
            onMusicMode(.shuffle(!on))
        case .cycleRepeat:
            guard let r = model.modes.repeatMode else { return }
            let next = PlaybackModes.nextRepeat(r, bundle: model.modes.bundle)
            model.modes.repeatMode = next
            onMusicMode(.repeatMode(next))
        case .scrubbing(let on):
            scrubbing = on
            if !on { checkMouse() }   // 놓은 자리가 패널 밖이면 이제 닫는다
        }
    }

    private func layoutScreen() {
        let screen = screenProvider() ?? ScreenInfo.builtinOrMain()
        // --fake-no-notch: 노치가 없는 화면(외장 모니터)처럼 그려 본다(확인용)
        if !args.contains("--fake-no-notch"), screen.safeAreaInsets.top > 0,
           let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            model.notch = CGSize(width: screen.frame.width - l.width - r.width, height: screen.safeAreaInsets.top)
            model.hasNotch = true
        } else {
            // 노치가 없는 화면(외장 모니터 등): 아일랜드 체계. 메뉴 막대 안에 위아래로 Island.gap씩 띄운 알약이고,
            // 빈 알약의 폭은 높이에 비례한다. 인라인 내용은 inlineArtSize, inlineTop이 알약 높이에 맞춰 줄어든다.
            // 실제 메뉴 막대 창의 높이(없으면 24pt: macOS 26 이후 노치 없는 화면의 기본 메뉴 막대 높이)
            var bar = ScreenInfo.menuBarHeight(screen) ?? 24
            if let v = optionValues("--fake-menubar").first.flatMap(Double.init) { bar = v }   // 확인용: 외장 모니터 메뉴 막대 높이 흉내
            let h = Island.height(menuBar: bar)
            model.notch = CGSize(width: Island.idleWidth(height: h), height: h)
            model.hasNotch = false
        }
        screenFrame = screen.frame
        screenID = ScreenInfo.id(screen)
        // 대시보드는 화면 아래로 넘치지 않게: 화면 높이 − 노치(알약)와 위 여백 − 아래 여유 40pt, 최대 540pt
        let room = screen.frame.height - model.notch.height - model.style.topGap - model.dashHeaderExtra - 40
        model.dashboardMaxHeight = max(200, min(540, room))
    }

    /// 화면이 바뀌었을 때(연결·해제, NotchHub가 다른 화면을 고름) 그 화면 위쪽 가운데로 옮긴다
    func relayout() {
        let before = screenID
        layoutScreen()
        setPanel(fixedPanelSize())
        refitInline()
        if before != screenID, !before.isEmpty { log("노치 화면 옮김: \(ScreenInfo.name(screenID))") }
        log("노치 배치(\(ScreenInfo.name(screenID))): 노치 \(Int(model.notch.width))×\(Int(model.notch.height)) 실제 노치=\(model.hasNotch)")
        // 위치 점검용(2026-12-07: 메뉴 막대 아이콘을 시스템 설정에서 끄면 아일랜드가 밀려 뜬다는 제보): 화면, 창 자리, 메뉴 막대 창 높이
        let sf = screenFrame, pf = panel.frame
        log("노치 자리: 화면 x\(Int(sf.minX)) y\(Int(sf.minY)) \(Int(sf.width))×\(Int(sf.height)), 창 x\(Int(pf.minX)) y\(Int(pf.minY)) \(Int(pf.width))×\(Int(pf.height)), 메뉴 막대 창 \(ScreenInfo.screen(withID: screenID).flatMap { ScreenInfo.menuBarWindowHeight($0) }.map { "\(Int($0))pt" } ?? "없음")")
    }

    /// 화면 배치(알약 높이 등)나 모양 설정이 바뀌면 지금 떠 있는 인라인의 폭을 다시 잰다.
    /// 폭은 인라인 종류가 바뀔 때만 쟀기 때문에, 디스코드 통화 표시가 떠 있는 동안 메뉴 막대 높이를 다시 재면(화면 바뀜,
    /// 전체 화면에서 나옴, 해상도 바뀜) 아이콘은 커졌는데 알약 폭은 예전 그대로라 헤드셋 아이콘이 잘렸다(2026-12-08 제보).
    func refitInline() {
        model.restyle()   // 알약 모양 설정(캡슐, 스쿼클)이 바뀌었을 수 있다
        switch model.inline {
        case .none: return
        case .notification: if let item = model.item { measure(item) }
        case .trackInfo: measureTrack(model.music)
        default: break
        }
        let w = wing(for: model.inline)
        guard abs(w - model.wing) > 0.5 else { return }
        log("인라인 폭 다시 맞춤: 칸 \(Int(model.wing)) → \(Int(w))")
        withAnimation(model.style.quickAnim) { model.wing = w }
    }

    /// 이 노치를 없앤다(모든 화면 표시에서 화면이 빠지거나 표시 방식을 바꿀 때)
    func stop() {
        closeEmoji()
        mouseMonitors.forEach { NSEvent.removeMonitor($0) }
        mouseMonitors.removeAll()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        if let o = frontObserver { NSWorkspace.shared.notificationCenter.removeObserver(o); frontObserver = nil }
        listTimer?.invalidate()
        refreshWork?.cancel(); closeWork?.cancel(); openWork?.cancel()
        waveSub?.cancel()
        panel.orderOut(nil)
    }

    // MARK: 알림

    func show(_ item: NotiItem) {
        recent.insert(item, at: 0)
        if recent.count > 30 { recent.removeLast(recent.count - 30) }
        // 볼륨, 밝기, 한/A 표시가 떠 있으면 그것이 먼저다(우선순위: HUD > 알림 > 음악). 알림은 내용만 넣어 두고
        // HUD가 끝나면 뜬다. 2026-12-07 자체 점검(겹친 동작)에서 찾음: 예전엔 알림이 HUD를 바로 밀어냈다.
        let hudFirst = hudUntil > Date()
        notiUntil = Date().addingTimeInterval(NotiSize.medium.seconds)   // 전환 판단용(크기를 잰 뒤 바로 고친다)
        if hudFirst {
            model.item = item
            measure(item)
        } else {
            transition(to: .notification) {
                self.model.item = item
                self.measure(item)
            }
        }
        // 떠 있는 시간은 크기 규격에 따라(작음 6초, 보통 7초). HUD 뒤에 뜨면 실제로 보이는 때부터 센다.
        let start = max(Date(), hudFirst ? hudUntil : Date())
        notiUntil = start.addingTimeInterval(notiSize.seconds)
        notiShownAt = start
        scheduleRefresh()
        log("인라인 알림: 크기 \(notiSize.label)(양쪽 칸 \(notiWing)), \(Int(notiSize.seconds))초, 보낸 사람 표시 \(lenOnly(model.displayTitle))")
        if model.dashboard { updateList() }
    }

    /// 지금 떠 있는 내용의 번호(늦게 찾은 프로필 사진을 넣을 때 쓴다)
    var currentSeq: Int { model.seq }

    /// 늦게 찾은 프로필 사진을 지금 떠 있는 그 알림에 넣는다
    func setAvatar(_ image: NSImage, itemID: String) {
        guard model.inline == .notification, var item = model.item, item.id == itemID, item.avatar == nil else { return }
        item.avatar = image
        withAnimation(easeOutAnim(0.2)) { model.item = item }
        if let i = recent.firstIndex(where: { $0.id == item.id }) { recent[i].avatar = image }
    }

    /// 보낸 사람과 본문 표시 문구를 정하고, 글자 폭을 재서 양쪽 칸 폭을 정한다.
    private func measure(_ item: NotiItem) {
        // 보낸 사람과 메시지는 설정(카카오톡, 디스코드별)에 따라 바꿔 보인다(NotiPrivacy)
        let p = NotiPrivacy.apply(item, inline: true)
        let shown = p.title
        model.displayBody = p.body
        model.displayTitle = shown
        // 왼쪽 칸: 바깥 여백 + 아이콘 + 간격 8 + 보낸 사람 + 노치 쪽 간격. 오른쪽 칸: 노치 쪽 간격 + 본문 + 바깥 여백.
        // 글자 폭은 반올림 오차로 "…"가 붙지 않게 1pt만 더한다. 좌우 칸은 더 긴 쪽에 맞춘 같은 폭이다.
        // 글자 시작과 끝 자리(notiTextLeading, notiTextTrailing)는 화면(NotchView.inlineRow)과 같은 값이다.
        let lead = model.metrics.notiTextLeading, trail = model.metrics.notiTextTrailing, gap = model.musicInnerGap
        let leftNeed = lead + textWidth(shown, .systemFont(ofSize: model.inlineTextSize, weight: .semibold)) + gap
        let rightNeed = gap + textWidth(model.displayBody, .systemFont(ofSize: model.inlineTextSize)) + trail
        // 크기는 두 가지 규격(NotiSize) 중 내용이 들어가는 작은 것으로 고정한다(글자 폭에 따라 제각각이지 않게, 넘치면 "…")
        notiSize = NotiSize.fit(max(leftNeed, rightNeed), by: { $0.notchWing })
        notiWing = notiSize.notchWing
        if model.form == .island {
            // 아일랜드: 가운데 자리 없이 아이콘 + 보낸 사람 + 간격 + 본문 + 끝 여백이 들어가는 규격
            let total = lead
                + textWidth(shown, .systemFont(ofSize: model.inlineTextSize, weight: .semibold)) + Island.textGap
                + textWidth(model.displayBody, .systemFont(ofSize: model.inlineTextSize)) + trail
            notiSize = NotiSize.fit(total, by: { $0.islandWidth })
            notiWing = islandWing(notiSize.islandWidth)
        }
    }

    /// 아일랜드 인라인 전체 폭을 양쪽 칸 폭으로 바꾼다(빈 알약보다 좁아지지 않고, 대시보드 폭을 넘지 않는다)
    private func islandWing(_ total: CGFloat) -> CGFloat {
        // 빈 알약에 날짜·시간을 보이면 그 폭보다도 좁아지지 않게 한다(한/A 표시 등이 떴을 때 줄어들지 않게)
        (min(max(total, model.idleWidth), Island.maxWidth) - model.notch.width) / 2
    }

    /// 노치 줄을 눌렀을 때: 떠 있는 알림이면 그 앱을 열고, 아니면 (클릭으로 여는 설정일 때) 대시보드를 열고 닫는다
    private func tappedInline() {
        if model.inline == .notification, let item = model.item {
            open(item)
            notiUntil = .distantPast
            refresh()
            return
        }
        guard AppSettings.string("dashboard.open", "hover") == "click", !model.emojiMode else { return }
        if model.dashboard {
            closeWork?.cancel()
            withAnimation(model.style.dashCloseAnim) { model.dashboard = false }
            listTimer?.invalidate()
            refresh()
        } else {
            openDashboard()
        }
    }

    /// 앱 열기를 대신할 함수(자체 점검에서 실제 앱을 열지 않으려고 쓴다)
    var appOpener: ((NotiItem) -> Void)?

    /// 알림을 보낸 앱을 앞으로 가져온다.
    private func open(_ item: NotiItem) {
        if let appOpener { appOpener(item); return }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: HUD, 음악

    func showHUD(_ state: HUDState) {
        hudUntil = Date().addingTimeInterval(1.5)
        let input = state.kind == .input
        if model.inline == .hud && model.hud.kind == state.kind {
            // 같은 HUD면 내용만 바꾼다. 한/A는 원이 미끄러지는 곡선, 볼륨·밝기는 실제 값과 같은 0.18초 감속,
            // 음소거·해제는 막대가 흐려지고 아이콘이 바뀌는 0.2초. (노치가 펼쳐질 때는 transition의 곡선 하나로 함께 움직인다)
            let anim: Animation = input ? .timingCurve(0.3, 0, 0.2, 1, duration: 0.3 * animScale)
                : (state.muted != model.levelState(state.kind).muted ? .easeInOut(duration: 0.2 * animScale)
                   // 막대는 실제 값이 바뀌는 곡선(LevelRamp: 0.18초 ease-out)과 같게 움직인다
                   : .timingCurve(0.33, 1, 0.68, 1, duration: LevelRamp.duration * animScale))
            withAnimation(state.kind == .focus ? .easeInOut(duration: 0.2 * animScale) : anim) {
                model.hud = state
                applyHUD(state)
            }
            scheduleRefresh()
        } else {
            // 볼륨(또는 밝기) 표시가 안 보이던 상태에서 뜨면, 그 표시의 아이콘·막대 값은 애니메이션 없이 먼저 바꿔 둔다.
            // 펼쳐지는 동안 아이콘 모양이 함께 바뀌면 SF Symbols 교체 효과가 이전 아이콘을 이전 자리에 남겨 어긋나 보였다.
            // (한/A는 이전 글자 자리에서 새 글자 자리로 미끄러지는 것이 의도라 그대로 둔다)
            // 같은 HUD가 떠 있는 경우는 위에서 처리했으므로 여기 오면 그 표시는 안 보이는 상태다.
            if !input {
                var tr = Transaction(); tr.disablesAnimations = true
                withTransaction(tr) { applyHUD(state) }
            }
            transition(to: .hud) {
                self.model.hud = state
                self.applyHUD(state)
            }
        }
    }

    /// HUD 종류별로 따로 기억하는 상태에 넣는다(각 표시는 늘 그려 두고 자기 상태만 본다)
    private func applyHUD(_ state: HUDState) {
        switch state.kind {
        case .input: applyInput(state)
        case .focus: model.focusHUD = state
        case .volume, .brightness: model.setLevelState(state)
        }
    }

    /// 앱을 켤 때의 입력 소스 글자를 넣어 둔다(첫 전환도 이전 글자 자리에서 출발하게).
    func setInitialInput(_ state: HUDState) { applyInput(state) }

    /// 입력 소스 글자와 칸(또는 이름)을 넣는다. 칸 구성이 그대로면 글자만 바뀌어 원이 미끄러진다.
    private func applyInput(_ state: HUDState) {
        if model.inputOptions != state.options { model.inputOptions = state.options }
        if model.inputName != state.name { model.inputName = state.name }
        model.inputGlyph = state.glyph
    }

    /// 디스코드 보이스 상태가 바뀌었을 때(음악이 있으면 음악과 함께, 없으면 보이스만 보인다).
    /// 통화 표시를 숨긴 동안 마이크나 헤드셋이 바뀌면 잠깐(voicePeekSeconds) 보였다가 다시 숨긴다.
    /// 대시보드가 열려 있으면 통화 카드에 상태가 보이므로 잠깐 보이지 않는다.
    func updateVoice(_ v: VoiceState) {
        let old = model.voice
        let peek = model.voiceHidden && !model.dashboard && old.connected && v.connected
            && (v.muted != old.muted || v.deafened != old.deafened)
        if !v.connected { voicePeekEnd?.cancel() }
        changeVoice {
            self.model.voice = v
            if peek { self.model.voicePeek = true } else if !v.connected { self.model.voicePeek = false }
        }
        if peek {
            log("통화 표시: 숨긴 동안 마이크나 헤드셋이 바뀌어 잠깐 보임")
            voicePeekEnd?.cancel()
            let end = DispatchWorkItem { [weak self] in self?.endVoicePeek() }
            voicePeekEnd = end
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.voicePeekSeconds, execute: end)
        }
    }

    /// 숨긴 통화 표시를 잠깐 보이는 시간(초)
    static let voicePeekSeconds: TimeInterval = 2
    private var voicePeekEnd: DispatchWorkItem?

    /// 잠깐 보인 통화 표시를 다시 숨긴다
    func endVoicePeek() {
        voicePeekEnd?.cancel()
        voicePeekEnd = nil
        guard model.voicePeek else { return }
        changeVoice { self.model.voicePeek = false }
    }

    /// 노치와 아일랜드의 통화 표시를 숨기거나 다시 보인다(통화 카드의 눈 버튼)
    func setVoiceHidden(_ hidden: Bool) {
        guard hidden != model.voiceHidden else { return }
        voicePeekEnd?.cancel()
        changeVoice {
            self.model.voiceHidden = hidden
            self.model.voicePeek = false
        }
    }

    /// 통화 표시에 쓰는 값(통화 상태, 숨김, 잠깐 보임)을 바꾼다.
    /// 보일 표시가 바뀌면 전환으로, 그대로면 부드럽게 바꾼다.
    private func changeVoice(_ change: @escaping () -> Void) {
        let saved = (model.voice, model.voiceHidden, model.voicePeek)
        change()
        let k = desiredInline()
        (model.voice, model.voiceHidden, model.voicePeek) = saved
        if k != model.inline {
            transition(to: k, update: change)
        } else {
            withAnimation(.easeInOut(duration: 0.2 * animScale)) { change() }
            scheduleRefresh()
        }
    }

    /// 일시정지한 시각(재생 중이거나 곡이 없으면 nil)과 그때 재생하던 앱
    private var pausedSince: Date?
    /// 웹 재생을 멈춘 뒤 다른 앱으로 넘어간 적이 있는지. 그러면 브라우저로 돌아와도 다시 재생할 때까지 내린 채 둔다.
    private var webPauseLeft = false
    private var frontIsBrowser: Bool { MusicSource.source(of: frontBundle() ?? "") == .web }
    private var pausedBundle = ""
    /// 일시정지한 음악을 인라인에 남겨 두는 끝 시각: 설정(안 함, 1분, 5분, 계속)을 따르고,
    /// 웹 브라우저 재생은 설정과 상관없이 바로 내린다(2026-12-08 상우님 요청: 멈춘 영상이 남지 않게)
    private var pausedUntil: Date {
        guard let since = pausedSince else { return .distantPast }
        // 웹 브라우저 재생은 일시정지 시간 설정과 상관없이, 웹 브라우저가 맨 앞에 있는 동안만 남기고 다른 앱으로 넘어가면 내린다
        // (2026-12-08 상우님 결정). 예전에는 멈추자마자 내렸는데, 유튜브는 재생바를 눌러 위치를 옮길 때마다 0.1~0.2초
        // "멈춤"을 알려서 그때마다 음악 표시가 접혔다 펼쳐지며 다음 곡으로 넘어가는 것처럼 보였다.
        // 웹 브라우저는 재생한 브라우저와 같지 않아도 된다(사파리 재생은 웹 엔진(WebKit) 이름으로 잡히기도 한다).
        if MusicSource.source(of: pausedBundle) == .web {
            return !webPauseLeft && frontIsBrowser ? .distantFuture : .distantPast
        }
        guard let keep = PauseKeep.current.seconds else { return .distantFuture }
        return since.addingTimeInterval(keep)
    }

    func updateMusic(_ m: MusicState) {
        if m.hasTrack && !m.playing {
            if pausedSince == nil { pausedSince = Date() }
            pausedBundle = m.bundle
            if MusicSource.source(of: m.bundle) == .web && !frontIsBrowser { webPauseLeft = true }
        } else {
            pausedSince = nil
            webPauseLeft = false
        }
        let trackChanged = m.title != model.music.title || m.bundle != model.music.bundle
        if m.artwork !== model.music.artwork {
            // 색조 계산은 그림을 줄이고 픽셀을 훑어서 무겁다. 전환이 시작되는 순간 메인 스레드를 막지 않게 별도 스레드에서 하고,
            // 끝나면 그 사이 커버가 또 바뀌지 않았을 때만 색을 부드럽게 바꾼다.
            let art = m.artwork
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let tint = artworkTint(art)
                DispatchQueue.main.async {
                    guard let self, self.model.music.artwork === art else { return }
                    withAnimation(easeOutAnim(0.4)) { self.model.musicTint = tint }
                }
            }
        }
        // 다른 곡이 재생되기 시작하면(넘기기, 다음 곡 자동 재생, 음악 앱에서 다른 곡 고르기) 잠깐 곡 정보를 보인다.
        // 처음 켤 때(이전 곡 없음)나 일시정지 후 다시 재생(곡 그대로)은 해당하지 않는다.
        // 마지막으로 재생된 곡과 견준다: 음악 앱에서 곡을 고르면 새 제목이 "멈춤"으로 먼저 오고 곧 "재생"이 와서
        // (크롬 확인, 2026-12-06) 제목이 바뀌는 순간에는 재생 중이 아니기 때문이다. 예전에는 이때 곡 정보가 뜨지 않고
        // 노치 없는 화면의 가운데 제목이 바뀌며 이전 제목과 겹쳐 보였다.
        let playingKey = m.bundle + "\u{1}" + m.title
        let startedNew = m.hasTrack && m.playing && !lastPlayingKey.isEmpty && playingKey != lastPlayingKey
        if m.hasTrack && m.playing { lastPlayingKey = playingKey }
        if startedNew {
            trackInfoUntil = Date().addingTimeInterval(trackInfoSeconds)
            measureTrack(m)
            log("곡 정보 표시: 양쪽 칸 \(trackWing)")
        }
        // 보일 인라인 종류가 바뀌면(예: 음악 → 곡 정보) 새 음악 정보도 그 전환 애니메이션 안에서 함께 넣는다.
        // 따로 넣으면 바뀐 부분이 애니메이션 없이 먼저 최종 상태로 그려질 수 있다.
        let next = desiredInline(music: m)
        if next != model.inline {
            transition(to: next) { self.model.music = m }
        } else if trackChanged && (next == .music || next == .trackInfo) {
            transition(to: next) { self.model.music = m }   // 같은 종류면 바꿔 끼우는 전환
        } else {
            model.music = m
            scheduleRefresh()
        }
    }

    /// 곡 정보를 보이는 시간(초)
    private let trackInfoSeconds: TimeInterval = 3
    private var trackInfoUntil = Date.distantPast
    /// 마지막으로 재생 중이던 곡(앱과 제목). 다른 곡이 재생되기 시작했는지 볼 때 쓴다.
    private var lastPlayingKey = ""
    private var trackWing: CGFloat = 120

    /// 곡 정보 인라인의 폭은 대시보드(확장 패널) 폭과 같게 둔다. 제목·가수가 그 폭에 안 들어가면 끝을 "…"로 줄인다.
    private func measureTrack(_ m: MusicState) {
        trackWing = max((model.dashboardWidth - model.notch.width) / 2, model.musicWing)
        if model.form == .island {
            // 아일랜드: 대시보드 폭까지 늘 넓히지 않고 커버 + 제목 + 간격 + 가수 + 파형(통화 중이면 마이크, 헤드셋)만큼만
            // 글자 자리(trackTextLeading, trackTextTrailing)는 화면(NotchView.trackRooms)과 같은 값이다.
            // 아일랜드는 통화 중이어도 마이크·헤드셋이 사이드 캡슐에 있어 오른쪽은 파형이다.
            let size = model.inlineTextSize
            let total = model.trackTextLeading + textWidth(m.title, .systemFont(ofSize: size, weight: .semibold))
                + Island.trackGap + textWidth(m.artist, .systemFont(ofSize: size)) + model.trackTextTrailing
            // 제목과 가수가 짧아도 음악 캡슐(고정 폭)보다 좁아지지 않게 한다(곡 정보 → 음악으로 돌아갈 때 줄었다 늘지 않게)
            trackWing = islandWing(max(total, Island.musicWidth(height: model.notch.height)))
        }
    }



    // MARK: 인라인 전환

    /// music: 아직 화면 상태에 넣지 않은 새 음악 정보로 판단할 때(곡 바뀜 전환을 고를 때)
    /// (점검(SelfTest)이 지금 보이는 표시와 견주려고 밖에서도 부른다)
    func desiredInline(music: MusicState? = nil) -> InlineKind {
        let now = Date()
        let mu = music ?? model.music
        if hudUntil > now { return .hud }
        if notiUntil > now, model.item != nil { return .notification }
        // 전체 화면에서는 알림과 OSD만 띄운다(음악, 곡 정보, 통화는 숨김)
        if model.fullscreen { return .none }
        if trackInfoUntil > now, mu.hasTrack, mu.playing { return .trackInfo }
        // 재생 중이거나, 일시정지한 지 10분이 안 됐으면 음악을 보인다(스포티파이를 끄면 곡 정보가 비어 사라진다).
        // 디스코드 보이스 채널에도 연결돼 있으면 둘을 함께 보인다.
        if mu.hasTrack && (mu.playing || pausedUntil > now) { return model.voiceShown ? .musicVoice : .music }
        // 음악이 없을 때는 보이스 채널에 연결돼 있는 동안 계속 보인다
        if model.voiceShown { return .voice }
        return .none
    }

    /// 노치가 없는 화면에서 가운데 정보(음악 제목)가 들어갈 만큼 양쪽 칸에 더할 폭
    private func centerExtra(_ k: InlineKind) -> CGFloat {
        guard model.showsCenterInfo, k == .music || k == .voice || k == .musicVoice else { return 0 }
        let title = centerTitleWidth(k)
        guard title > 0 else { return 0 }
        // 양쪽 칸에는 이미 노치 쪽 간격(musicInnerGap)이 들어 있으므로 내용 폭만 맞추고, 양끝에 2pt씩만 더 띄운다
        return max(0, (title + 4 - model.notch.width) / 2)
    }

    /// 가운데에 보일 음악 제목의 폭(최대 centerTitleMax). 제목이 없거나 보이스만 있으면 0.
    private func centerTitleWidth(_ k: InlineKind) -> CGFloat {
        guard k != .voice, !model.music.title.isEmpty else { return 0 }
        return min(textWidth(model.music.title, .systemFont(ofSize: model.inlineTextSize, weight: .semibold)), InlineMetrics.centerTitleMax)
    }

    private func wing(for k: InlineKind) -> CGFloat {
        if model.form == .island, let total = islandTotal(k) { return islandWing(total) }
        let extra = centerExtra(k)
        switch k {
        case .none: return 0
        case .music: return model.musicWing + extra
        case .musicVoice: return model.musicVoiceWing + extra
        case .trackInfo: return trackWing
        // 입력 소스는 지구본과 입력 소스 칸(28pt 칸 수만큼, 또는 지금 글자와 이름)만 들어가는 폭으로 좁힌다
        case .hud:
            switch model.hud.kind {
            case .input: return model.inputHUDWing
            case .focus: return model.musicWing   // 아이콘 칸 + 켬/끔 한 칸
            default: return model.hudWing
            }
        case .notification: return notiWing
        case .voice: return model.inputWing + extra   // 왼쪽 디스코드 아이콘, 오른쪽 마이크와 헤드셋 두 칸
        }
    }

    /// 아일랜드 인라인의 전체 폭. 노치처럼 가운데(카메라) 자리를 비우지 않고 내용만큼만 넓힌다.
    /// 왼쪽 묶음, 가운데 글자(음악 제목), 오른쪽 묶음 순서이고, 가운데 글자가 알약 가운데에 오도록
    /// 양쪽 묶음은 더 긴 쪽에 맞춘다. nil이면 따로 재는 종류(곡 정보, 알림: measureTrack, measure).
    private func islandTotal(_ k: InlineKind) -> CGFloat? {
        let mg = model.inlineArtMargin, art = model.inlineArtSize, gap = model.musicInnerGap
        let icon = model.inlineSlotInset + model.inlineSlotSize   // 왼쪽 칸(디스코드 아이콘)
        func sides(_ l: CGFloat, _ r: CGFloat, _ c: CGFloat) -> CGFloat { max(l, r) * 2 + c }
        switch k {
        case .none: return model.notch.width
        // 음악 캡슐은 제목 길이와 상관없이 고정 폭(넘치는 제목은 자른다). 통화가 함께여도 가운데 캡슐은 음악만(통화는 사이드 캡슐).
        case .music, .musicVoice: return Island.musicWidth(height: model.notch.height)
        case .voice: return sides(icon + gap, gap + model.voiceRightBlock, centerTitleWidth(k))
        case .hud:
            switch model.hud.kind {
            case .input: return mg + art + Island.hudGap + model.inputBlock + mg    // 지구본, 간격, 입력 소스 칸
            case .focus: return mg + art + Island.hudGap + art + mg                        // 아이콘, 간격, 켬/끔
            default: return Island.levelWidth
            }
        case .trackInfo, .notification: return nil
        }
    }

    /// 지금 보여야 할 내용이 바뀌었으면 전환한다.
    private func refresh() {
        let k = desiredInline()
        if k != model.inline { transition(to: k) }
        scheduleRefresh()
    }

    /// 인라인 내용을 바꿔 끼운다. 내용과 폭은 같은 애니메이션 안에서 바뀐다.
    /// 곡선: 빈 노치가 펼쳐지거나 다시 접힐 때는 대시보드와 같은 ease-out(easeOutQuint, 0.36초).
    /// 볼륨·밝기 HUD가 끼어들거나 빠질 때, 떠 있는 내용이 다른 내용으로 바뀔 때(연달아 오는 알림 등)는
    /// 바로 반응하는 빠른 감속 곡선(0.24초)을 써서 키 입력이나 알림보다 전환이 늦게 밀려 보이지 않게 한다.
    private func transition(to k: InlineKind, update: (() -> Void)? = nil) {
        // 알림 인라인이 끝나면 몇 초 떠 있었는지, 무엇으로 바뀌었는지 남긴다("너무 빨리 닫힌다"를 확인하려고)
        if model.inline == .notification, k != .notification, let at = notiShownAt {
            let why = Date() >= notiUntil ? "시간이 다 됨" : (k == .hud ? "볼륨, 밝기 등 표시가 덮음" : "다른 표시로 바뀜")
            log("알림 인라인 끝: \(String(format: "%.1f", Date().timeIntervalSince(at)))초 떠 있음(\(why), 다음 \(k))")
            notiShownAt = nil
        }
        let fromNone = model.inline == .none, toNone = k == .none
        let involvesHUD = k == .hud || model.inline == .hud
        let anim = (!involvesHUD && (fromNone || toNone)) ? model.style.inlineAnim : model.style.quickAnim
        withAnimation(anim) {
            update?()
            model.inline = k
            model.wing = wing(for: k)
            model.seq += 1
        }
        scheduleRefresh()
    }

    /// HUD와 알림이 끝나는 시각에 다시 확인한다.
    private func scheduleRefresh() {
        refreshWork?.cancel()
        let now = Date()
        // 계속 남겨 두는 설정(distantFuture)은 다시 확인할 때가 없으므로 뺀다
        guard let next = [hudUntil, notiUntil, pausedUntil, trackInfoUntil].filter({ $0 > now && $0 < .distantFuture }).min() else { return }
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        refreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + next.timeIntervalSince(now) + 0.01, execute: work)
    }

    // MARK: 대시보드

    /// immediate: 데모처럼 지연 없이 바로 펼칠 때
    private var bumpWork: DispatchWorkItem?

    /// 전체 화면 여부가 바뀌면 모양을 숨기거나 되살리고, 보일 내용을 다시 정한다. 전체 화면에서 나오면 메뉴 막대 높이를 다시 잰다.
    func setFullscreen(_ on: Bool) {
        guard on != model.fullscreen else { return }
        log("전체 화면 \(on ? "들어감" : "나옴")(\(ScreenInfo.name(screenID))): 기본 표시 \(on ? "숨김" : "다시 보임")")
        withAnimation(model.style.inlineAnim) { model.fullscreen = on }
        if !on { relayout() }
        refresh()
        if !demoMode { checkMouse() }
    }

    /// 마우스를 올렸을 때의 반응: 모양이 빠르게(0.09초) 6% 커졌다가 3%로 돌아와 머물고, 벗어나면 원래 크기로 돌아온다.
    /// 스프링 없이 ease-out만 쓴다(노치·아일랜드 움직임과 같은 규칙). 이모지 패널이 열려 있으면 반응하지 않는다.
    /// 아일랜드 숨김(대기 표시 "숨김")이어도 올리면 다른 옵션처럼 알약이 뜬다(shapeVisible).
    func hoverFeedback(_ inside: Bool) {
        bumpWork?.cancel()
        guard inside, !model.emojiMode else {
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

    private func hovered(_ inside: Bool, immediate: Bool = false) {
        hovering = inside
        hoverFeedback(inside)
        closeWork?.cancel()
        openWork?.cancel()
        // 이모지 패널은 마우스가 아니라 fn·Esc·바깥 누르기로만 열고 닫는다
        if model.emojiMode { return }
        // 클릭으로 여는 설정이면 마우스를 올려도 열지 않는다(닫기는 마우스가 벗어날 때 그대로)
        if inside, AppSettings.string("dashboard.open", "hover") == "click", !immediate { return }
        if inside {
            guard !model.dashboard else { return }
            if immediate {
                openDashboard()
            } else {
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.hovering else { return }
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

    // MARK: 이모지 패널

    var emojiOpen: Bool { model.emojiMode }
    private var outsideClickMonitor: Any?
    /// 이모지 패널을 열기 전에 앞에 있던 앱(이모지를 넣을 곳, 닫을 때 포커스를 돌려줄 곳)
    private var appBeforeEmoji: NSRunningApplication?

    /// fn 키를 눌렀다 뗐을 때: 이모지 패널을 열거나 닫는다
    func toggleEmoji() {
        if model.emojiMode { closeEmoji() } else { openEmoji() }
    }

    func openEmoji() {
        guard !model.emojiMode else { return }
        openWork?.cancel(); closeWork?.cancel()
        model.emojiHover = ""
        model.emojiQuery = ""
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            appBeforeEmoji = front
        }
        withAnimation(model.style.dashAnim) {
            model.emojiMode = true
            model.dashboard = true
        }
        // 검색창에 바로 칠 수 있게 패널이 입력 포커스를 갖는다(쓰던 앱은 앞에 그대로 있다)
        panel.allowKey = true
        panel.makeKey()
        // 패널 바깥을 누르면 닫는다(패널 밖에서는 창이 마우스를 받지 않으므로 다른 앱으로 가는 클릭이다)
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closeEmoji()
        }
        log("이모지 패널 열림")
    }

    func closeEmoji() {
        guard model.emojiMode else { return }
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m); outsideClickMonitor = nil }
        releaseKey()
        withAnimation(model.style.dashCloseAnim) {
            model.dashboard = false
            model.emojiMode = false
        }
        model.emojiHover = ""
        refresh()
    }

    /// 이모지를 누르면: 최근 사용에 넣고, 지금 앞에 있는 앱의 입력창에 그 글자를 입력한다(클립보드는 건드리지 않는다)
    /// 검색창에 입력 포커스가 있으면 이모지가 그리로 들어가므로, 먼저 포커스를 쓰던 앱에 돌려주고 조금 뒤에 입력한다.
    private func pickEmoji(_ e: String) {
        EmojiData.addRecent(e)
        let hadKey = panel.isKeyWindow
        releaseKey(keepAllowed: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + (hadKey ? 0.06 : 0)) {
            let utf16 = Array(e.utf16)
            let src = CGEventSource(stateID: .hidSystemState)
            for down in [true, false] {
                guard let ev = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down) else { continue }
                ev.flags = []
                utf16.withUnsafeBufferPointer { ev.keyboardSetUnicodeString(stringLength: $0.count, unicodeString: $0.baseAddress) }
                ev.post(tap: .cghidEventTap)
            }
        }
    }

    /// 패널의 입력 포커스를 쓰던 앱(패널을 열기 전 앞에 있던 앱)에 돌려준다.
    /// 다른 앱을 가리지 않는 패널(nonactivating)은 다른 앱 창에 포커스를 줘도 키 창으로 남는다. 그래서 화면 밖의
    /// 보이지 않는 1×1 창에 키 창을 잠깐 넘겼다가 그 창을 내린다. 그러면 포커스가 쓰던 앱으로 돌아가고,
    /// 노치 창은 건드리지 않아 화면에 아무 변화가 없다.
    /// (예전: 노치 창을 내렸다 올려서 닫힘 애니메이션 중이나 끝난 뒤에 패널이 뜯어지거나 튀어 보였다)
    /// keepAllowed: 패널이 열려 있는 동안은 검색창을 다시 누르면 칠 수 있게 키 창 허용은 남겨 둔다.
    private func releaseKey(keepAllowed: Bool = false) {
        defer { panel.allowKey = keepAllowed }
        panel.allowKey = false
        guard panel.isKeyWindow else { return }
        if let app = appBeforeEmoji, NSRunningApplication.current.isActive,
           app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            app.activate()
        }
        keyTrampoline.makeKeyAndOrderFront(nil)
        keyTrampoline.orderOut(nil)
        log("이모지 패널: 입력 포커스를 \(appBeforeEmoji?.localizedName ?? "?")에 돌려줌(패널 키 창 \(panel.isKeyWindow))")
    }

    /// 키 창을 잠깐 넘겨받을 보이지 않는 창(화면 밖, 투명, 1×1)
    private lazy var keyTrampoline: NSPanel = {
        let p = KeyPanel(contentRect: NSRect(x: -10000, y: -10000, width: 1, height: 1),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.alphaValue = 0
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        return p
    }()

    private func openDashboard() {
        guard !model.dashboard, !model.emojiMode else { return }
        updateList(animated: false)
        // 펼칠 때와 닫을 때 모두 ease-out(처음에 빠르게 움직이고 끝에서 천천히 멈춘다)
        model.dashFromIdle = model.inline == .none
        if model.inline == .notification, let at = notiShownAt {
            log("알림 인라인 가림: 대시보드가 열림(뜬 지 \(String(format: "%.1f", Date().timeIntervalSince(at)))초)")
        }
        withAnimation(model.style.dashAnim) { model.dashboard = true }
        listTimer?.invalidate()
        listTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self, self.model.dashboard else { return }
            self.updateList()
        }
    }

    private func closeDashboard() {
        guard model.dashboard, !model.emojiMode, !hovering, !scrubbing, !outputMenuOpen else { return }
        listTimer?.invalidate()
        withAnimation(model.style.dashCloseAnim) { model.dashboard = false }
        refresh()
    }

    /// 알림 센터의 알림 목록에, 아직 기록에 반영되지 않은 방금 받은 알림을 더한다.
    /// "모두 지우기"를 누른 시각. 이 시각 이전에 온 알림은 대시보드 목록에 보이지 않는다(앱을 다시 켜도 유지).
    /// macOS 알림 센터의 알림 자체를 지우지는 않는다(다른 앱이 지울 공식 방법이 없다).
    private var clearedBefore: Date {
        get { UserDefaults.standard.object(forKey: "clearedBefore") as? Date ?? .distantPast }
        set { UserDefaults.standard.set(newValue, forKey: "clearedBefore") }
    }

    private func clearAll() {
        clearedBefore = Date()
        log("알림 목록: 모두 지우기(\(model.notifications.count)개)")
        withAnimation(.easeInOut(duration: 0.25)) { model.notifications = [] }
    }

    /// 하나씩 지운 알림(앱|보낸 사람|본문, 받은 시각). 같은 내용이라도 받은 시각이 30초 넘게 다르면 다른 알림으로 본다.
    /// 앱을 다시 켜도 유지하고, 이틀 지난 기록은 버린다.
    private var dismissed: [(sig: String, date: Date)] {
        get {
            let raw = UserDefaults.standard.array(forKey: "dismissedNotifications") as? [[String: Any]] ?? []
            return raw.compactMap { d in
                guard let s = d["sig"] as? String, let t = d["date"] as? Date else { return nil }
                return (s, t)
            }
        }
        set {
            let cutoff = Date().addingTimeInterval(-2 * 86400)
            let raw = newValue.filter { $0.date > cutoff }.map { ["sig": $0.sig, "date": $0.date] as [String: Any] }
            UserDefaults.standard.set(raw, forKey: "dismissedNotifications")
        }
    }

    private func signature(_ item: NotiItem) -> String {
        item.bundleID.lowercased() + "|" + item.title + "|" + item.body
    }

    /// 알림 센터에서 알림을 눌렀을 때: 대시보드를 닫고, 그 앱의 알림 묶음을 목록에서 지우고, 그 앱을 연다(2026-12-07 사용자 요청).
    /// 마우스가 아직 노치 위에 있어도 닫는다(hovering은 그대로 두어, 벗어났다가 다시 올려야 열린다).
    /// 같은 앱 알림이 인라인에 떠 있으면 그것도 내린다.
    func openFromList(_ item: NotiItem) {
        let key = item.bundleID.lowercased()
        let group = model.notifications.filter { $0.bundleID.lowercased() == key }
        dismissed.append(contentsOf: group.map { (signature($0), $0.date) })
        log("알림 목록: 눌러서 앱 열기, 그 앱 묶음 \(group.count)개 지우고 알림 센터 닫음")
        closeWork?.cancel()
        openWork?.cancel()
        listTimer?.invalidate()
        if model.inline == .notification, model.item?.bundleID.lowercased() == key { notiUntil = .distantPast }
        withAnimation(model.style.dashCloseAnim) {
            model.dashboard = false
            model.notifications.removeAll { $0.bundleID.lowercased() == key }
        }
        open(item)
        refresh()
    }

    private func dismiss(_ item: NotiItem) {
        dismissed.append((signature(item), item.date))
        log("알림 목록: 하나 지우기")
        withAnimation(groupAnim) { model.notifications.removeAll { $0.id == item.id } }
    }

    /// 다시 읽은 목록이 지금과 같으면(같은 알림, 같은 순서) 화면 상태를 건드리지 않는다.
    /// 바뀌었으면(새 알림 도착 등) 부드럽게 바꾼다.
    private func updateList(animated: Bool = true) {
        let list = mergedList()
        guard list.map(\.id) != model.notifications.map(\.id) else { return }
        log("알림 목록 바뀜: \(model.notifications.count)개 → \(list.count)개")
        if animated { withAnimation(groupAnim) { model.notifications = list } } else { model.notifications = list }
    }

    private func mergedList() -> [NotiItem] {
        let cut = clearedBefore
        let gone = dismissed
        return unfilteredList().filter { item in
            // 설정에서 끈 앱의 알림은 목록에도 넣지 않는다
            guard item.date > cut, AppSettings.appEnabled(item.bundleID) else { return false }
            let sig = signature(item)
            return !gone.contains { $0.sig == sig && abs($0.date.timeIntervalSince(item.date)) < 30 }
        }
    }

    private func unfilteredList() -> [NotiItem] {
        guard var list = listProvider() else { return recent }
        let cutoff = Date().addingTimeInterval(-20)
        for r in recent where r.date > cutoff {
            let dup = list.contains {
                $0.bundleID.lowercased() == r.bundleID.lowercased() && $0.title == r.title && $0.body == r.body
            }
            if !dup { list.append(r) }
        }
        return list.sorted { $0.date > $1.date }
    }

    // MARK: 창 크기

    /// 대시보드와 가장 넓은 인라인 표시가 모두 들어가는 고정 크기
    private func fixedPanelSize() -> CGSize {
        let w = max(model.dashboardWidth, model.notch.width + model.maxWing * 2)
        // 아일랜드는 위 여백과 대시보드 그림자가 들어갈 만큼 더 둔다
        let extra = model.form == .island ? model.style.topGap + 24 : 0
        // 아일랜드 사이드 캡슐은 가운데 캡슐 오른쪽 바깥에 뜨므로 창을 양쪽으로 그만큼 넓힌다(창은 화면 가운데 기준)
        let side = model.form == .island ? (Island.splitGap + model.sideCapsuleWidth) * 2 : 0
        return CGSize(width: w + earPad * 2 + side, height: model.notch.height + model.dashboardMaxHeight + extra)
    }

    private func setPanel(_ s: CGSize) {
        let f = screenFrame
        // 창 자리는 정수 pt로(창 폭이 홀수면 가운데가 0.5pt에 걸려 1배 해상도 화면에서 흐려진다)
        panel.setFrame(NSRect(x: (f.midX - s.width / 2).rounded(.down), y: (f.maxY - s.height).rounded(.down),
                              width: s.width, height: s.height),
                       display: true)
    }

    // MARK: 소리 출력 기기

    /// 출력 기기 메뉴나 시스템 출력 선택 창이 떠 있는 동안(그사이 마우스가 모양 밖으로 나가도 대시보드를 닫지 않는다)
    private var outputMenuOpen = false
    private var menuTargets: [MenuAction] = []

    private func refreshOutputs() {
        let list = AudioOutput.devices(), cur = AudioOutput.current()
        if list != model.outputs || cur != model.outputID {
            withAnimation(easeOutAnim(0.2)) {
                model.outputs = list
                model.outputID = cur
            }
            log("소리 출력: 기기 \(list.count)개, 지금 \(list.first { $0.id == cur }?.kind ?? "없음")")
        }
    }

    /// 대시보드의 출력 기기 버튼: 기기 목록 메뉴(지금 기기에 체크), 아래에 사운드 설정 열기
    func showOutputMenu() {
        guard let view = panel.contentView else { return }
        refreshOutputs()
        let menu = NSMenu()
        menuTargets = []
        func add(_ title: String, symbol: String, on: Bool = false, _ run: @escaping () -> Void) {
            let target = MenuAction(run)
            menuTargets.append(target)
            let item = NSMenuItem(title: title, action: #selector(MenuAction.fire), keyEquivalent: "")
            item.target = target
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.state = on ? .on : .off
            menu.addItem(item)
        }
        let header = NSMenuItem(title: "소리 출력", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for d in model.outputs {
            add(d.name, symbol: d.symbol, on: d.id == model.outputID) { [weak self] in
                if AudioOutput.select(d) { self?.refreshOutputs() }
            }
        }
        menu.addItem(.separator())
        // 아직 연결하지 않은 AirPlay 기기(홈팟 등)는 CoreAudio 목록에 없다. 시스템 출력 선택 창(AVRoutePickerView)은
        // 앱 안 재생기 소리만 옮겨 Mac 출력이 넘어가지 않았고(2026-12-07 사용자 확인), AirPlay 기기의 데이터 소스도
        // macOS 27에서는 읽히지 않는다. 그래서 홈팟을 고를 수 있는 시스템 설정의 사운드 화면을 연다.
        add("사운드 설정 열기…", symbol: "gearshape") {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") { NSWorkspace.shared.open(url) }
            log("소리 출력: 시스템 설정의 사운드 열기")
        }
        let at = view.convert(panel.mouseLocationOutsideOfEventStream, from: nil)
        outputMenuOpen = true
        menu.popUp(positioning: nil, at: at, in: view)   // 메뉴가 닫힐 때까지 여기서 기다린다
        outputMenuOpen = false
        checkMouse()   // 메뉴를 닫은 자리가 모양 밖이면 이제 닫는다
    }

    // MARK: 데모·진단

    /// 데모 확인용: 마우스를 올리고 내린 것처럼 동작시킨다.
    func simulateHover(_ inside: Bool) { hovered(inside, immediate: true) }

    /// 데모 확인용: 노치 창의 현재 모습을 PNG로 저장한다(화면 녹화 권한 없이 동작).
    /// 전환 중에도 실제로 화면에 보이는 값(애니메이션 중간값)으로 찍으려고, 레이어의 표시용 사본(presentation)을 그린다.
    /// cacheDisplay는 애니메이션 중간값을 반영하지 않아, 겹친 동작 점검에서 전환 중 모습이 멈춰 있거나 비어 보였다(2026-12-07).
    func snapshot(to path: String) {
        guard let v = panel.contentView else { return }
        let scale = panel.backingScaleFactor
        let size = v.bounds.size
        // --snap-top <pt>: 창 위쪽 그만큼만 그린다(인라인 점검용). 창 전체를 0.04초마다 그리면 메인 스레드가 밀려
        // 애니메이션이 제때 진행되지 못하고 그림이 실제 상태보다 늦게 따라갔다.
        let top = min(size.height, optionValues("--snap-top").first.flatMap(Double.init).map { CGFloat($0) } ?? size.height)
        if let layer = v.layer {
            let w = Int(size.width * scale), h = Int(top * scale)
            if let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.scaleBy(x: scale, y: scale)
                if !layer.isGeometryFlipped && !v.isFlipped { ctx.translateBy(x: 0, y: -(size.height - top)) }
                else { ctx.translateBy(x: 0, y: top); ctx.scaleBy(x: 1, y: -1) }
                (layer.presentation() ?? layer).render(in: ctx)
                if let img = ctx.makeImage() {
                    try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                    log("스냅샷 저장: \(path) (표시 \(model.inline), HUD \(model.hud.kind), 대시보드 \(model.dashboard))")
                    return
                }
            }
        }
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        log("스냅샷 저장: \(path)")
    }
}

/// NSMenuItem의 동작을 클로저로 받는다(메뉴 항목의 target은 NSObject여야 한다)
final class MenuAction: NSObject {
    let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
    @objc func fire() { run() }
}
