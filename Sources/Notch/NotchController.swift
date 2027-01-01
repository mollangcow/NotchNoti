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

private let notchDarkAppearance = NSAppearance(named: .darkAqua)

/// 앞에 있지 않은 창에서도 첫 클릭부터 버튼이 눌리게 한다.
/// 라이트 모드 macOS에서 SwiftUI가 새로 붙이는 AppKit ScrollView·TextField·FieldEditor가
/// 첫 프레임에 흰 바탕이나 포커스 링을 그리지 않도록 붙는 즉시 다크 외관과 투명 배경을 강제한다.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        appearance = notchDarkAppearance
        sanitizeDarkSubtree(self)
    }

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        sanitizeDarkSubtree(subview)
    }

    func sanitizeDarkSubtree(_ root: NSView? = nil) {
        let v = root ?? self
        v.appearance = notchDarkAppearance
        if let sv = v as? NSScrollView {
            sv.drawsBackground = false
            sv.backgroundColor = .clear
        } else if let cv = v as? NSClipView {
            cv.drawsBackground = false
            cv.backgroundColor = .clear
        } else if let tf = v as? NSTextField {
            tf.drawsBackground = false
            tf.backgroundColor = .clear
            tf.focusRingType = .none
        } else if let tv = v as? NSTextView {
            tv.drawsBackground = false
            tv.backgroundColor = .clear
        }
        for child in v.subviews {
            sanitizeDarkSubtree(child)
        }
    }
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
    let panel: NotchPanel
    var hovering = false
    var notiUntil = Date.distantPast
    /// 마우스를 올려 미리보기를 붙잡아 둔 동안, 붙잡을 때 남아 있던 시간(아니면 nil)
    var notiHeld: TimeInterval?
    var hudUntil = Date.distantPast
    /// 알림 인라인이 뜬 시각(몇 초 떠 있었는지 로그에 남기려고)
    var notiShownAt: Date?
    var refreshWork: DispatchWorkItem?
    var closeWork: DispatchWorkItem?
    /// 빈 아일랜드 날짜, 시간을 분마다 고치는 타이머(scheduleIdleTick)
    var idleTick: Timer?
    var openWork: DispatchWorkItem?
    /// 마우스를 올린 뒤 이만큼(초) 머물러야 대시보드를 펼친다(스치듯 지나갈 때는 펼치지 않는다)
    let openDelay: TimeInterval = 0.2
    var listTimer: Timer?
    var screenFrame = CGRect.zero
    /// 지금 검은 노치 모양의 크기(오목 곡선 제외). 마우스가 이 안에 있는지로 대시보드를 열고 닫는다.
    var shapeSize = CGSize(width: 200, height: 32)
    var mouseMonitors: [Any] = []
    /// 위쪽 오목 곡선이 양옆으로 튀어나오는 만큼 창을 더 넓힌다.
    let earPad: CGFloat = 18   // ≥ NotchShape.earWidth(10)
    /// NotchNoti가 받은 최근 알림. 알림 기록에 반영되기 전(약 5초) 목록의 빈틈을 메운다.
    var recent: [NotiItem] = []

    /// 노치 밖에 맡길 일(재생 조작, 디스코드 버튼, 설정 열기, 대시보드와 파형 상태 등)을 알린다(NotchActions.swift)
    var onEvent: (NotchEvent) -> Void = { _ in }
    /// 재생 막대를 끄는 중. 이때는 마우스가 패널 밖으로 나가도 닫지 않고, 마우스를 계속 받는다.
    var scrubbing = false
    /// 알림 센터에 남아 있는 대상 앱 알림(최신순). 읽을 수 없으면 nil.
    var listProvider: () -> [NotiItem]? = { nil }
    /// 파형이 화면에 보이는지(바뀌면 onEvent로 알린다. 안 보이면 소리 탭을 끄는 데 쓴다)
    var waveformVisible = false
    var waveSub: AnyCancellable?
    /// 통화 파형이 화면에 보이는지(바뀌면 onEvent로 알린다. 안 보이면 디스코드 소리와 마이크 받기를 끄는 데 쓴다)
    var voiceWaveVisible = false
    var voiceWaveSub: AnyCancellable?
    var dashSub: AnyCancellable?
    /// 이 노치를 띄울 화면을 알려 준다(NotchHub가 정한다). nil이면 노치 있는 화면, 없으면 주 화면.
    var screenProvider: () -> NSScreen? = { nil }
    /// 지금 이 노치가 떠 있는 화면의 ID(디스플레이 UUID)
    var screenID = ""
    /// 메뉴 막대에서 앱 메뉴와 아이콘이 쓰는 폭(NotchHub가 알려 준다)
    var barUse: MenuBarUse?
    /// 왼쪽으로 옮긴 아일랜드가 들어가게 창을 넓혔는지
    var widePanel = false
    /// 알림 센터를 열기 직전의 모양 자리(가운데에서 벗어난 알약에서 열면 마우스가 알림 센터 밖일 수 있다)
    var openedFrom = CGRect.zero
    var observers: [NSObjectProtocol] = []
    var frontObserver: NSObjectProtocol?
    /// 마지막으로 맨 앞에 있던 앱(NotchNoti 자신은 뺀다: 설정 창을 열어도 브라우저에서 넘어간 것으로 보지 않게)
    var lastFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    /// 맨 앞 앱의 번들 ID(점검(SelfTest)이 바꿔 끼운다)
    lazy var frontBundle: () -> String? = { [weak self] in self?.lastFront }

    // 확장 파일(NotchController+*.swift)에서 쓰는 상태
    /// 앱 열기를 대신할 함수(자체 점검에서 실제 앱을 열지 않으려고 쓴다)
    var appOpener: ((NotiItem) -> Void)?
    var voicePeekEnd: DispatchWorkItem?
    /// 일시정지한 시각(재생 중이거나 곡이 없으면 nil)과 그때 재생하던 앱
    var pausedSince: Date?
    /// 웹 재생을 멈춘 뒤 다른 앱으로 넘어간 적이 있는지. 그러면 브라우저로 돌아와도 다시 재생할 때까지 내린 채 둔다.
    var webPauseLeft = false
    var pausedBundle = ""
    /// 곡 정보를 보이는 시간(초)
    let trackInfoSeconds: TimeInterval = 3
    var trackInfoUntil = Date.distantPast
    /// 마지막으로 재생 중이던 곡(앱과 제목). 다른 곡이 재생되기 시작했는지 볼 때 쓴다.
    var lastPlayingKey = ""
    /// 음악 카드를 흐린 뒤 실제로 없애는 일(updateMusic)
    var cardLeaveWork: DispatchWorkItem?
    /// 이전 곡 버튼을 마지막으로 누른 때(곡이 바뀌면 커버를 아래로 밀지 정한다)
    var backPressedAt = Date.distantPast
    /// 마우스를 올렸을 때 커졌다가 조금 돌아오는 두 번째 움직임(hoverFeedback)
    var bumpWork: DispatchWorkItem?
    var outsideClickMonitor: Any?
    var clipboardKeyMonitor: Any?
    var clipboardClickMonitor: Any?
    var heroClickDown: (point: NSPoint, previewID: UUID)?
    var clipboardDragging = false
    /// 알림 센터를 거치지 않고 단축키로 바로 열었는지(뒤로 가거나 닫으면 알림 센터로 돌아가지 않고 모두 닫는다)
    var clipboardDirect = false
    var clipboardDragEndMonitor: Any?
    var clipboardCopiedWork: DispatchWorkItem?
    var clipboardMakeKeyWork: DispatchWorkItem?
    /// 이모지 패널을 열기 전에 앞에 있던 앱(이모지를 넣을 곳, 닫을 때 포커스를 돌려줄 곳)
    var appBeforeEmoji: NSRunningApplication?
    /// 키 창을 잠깐 넘겨받을 보이지 않는 창(화면 밖, 투명, 1×1)
    lazy var keyTrampoline: NSPanel = {
        let p = KeyPanel(contentRect: NSRect(x: -10000, y: -10000, width: 1, height: 1),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.alphaValue = 0
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        return p
    }()
    /// 출력 기기 메뉴나 시스템 출력 선택 창이 떠 있는 동안(그사이 마우스가 모양 밖으로 나가도 대시보드를 닫지 않는다)
    var outputMenuOpen = false
    /// 화면 계산기가 화면을 덮고 있는 동안(마우스가 위로 가도 알림 센터를 열지 않는다)
    var calculatorOpen = false
    /// 계산기를 닫은 뒤 마우스가 한 번 모양 밖으로 나갈 때까지(×를 누른 자리에서 알림 센터가 열리지 않게)
    var waitsForExit = false
    /// 단축키로 연 알림 센터인지(마우스가 밖에 있어도 열려 있으므로 바깥 누르기, Esc, 단축키로 닫는다)
    var dashboardByKey = false
    var dashboardClickMonitor: Any?
    var menuTargets: [MenuAction] = []

    init() {
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.appearance = NSAppearance(named: .darkAqua)   // 라이트 모드에서 ScrollView·TextField가 첫 프레임에 흰 바탕을 그리지 않게
        panel.hasShadow = false
        panel.canHide = false   // 설정 창이 열린 동안 Dock 메뉴의 "가리기"를 골라도 노치는 남는다
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        // 창은 크기를 바꾸지 않고 늘 최대 크기로 둔다. 마우스는 검은 모양 안에 있을 때만 받는다(mouseMoved).
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        let view = NotchView(model: model, send: { [weak self] in self?.handle($0) })
        panel.contentView = FirstMouseHostingView(rootView: view)
    }

    /// 노치 자리에 창을 띄워 둔다.
    /// 창 크기를 바꾸면 macOS가 한 프레임 동안 이전 내용을 커진 창의 아래쪽(화면 중간쯤)에 그리는 문제가 있어서,
    /// 창은 대시보드까지 들어가는 최대 크기로 고정하고 그 안에서 모양만 움직인다.
    /// 빈 아일랜드의 날짜, 시간: 분이 바뀔 때마다 기준 시각을 고쳐 글자와 알약 폭을 함께 바꾼다(글자 길이가 바뀌면 폭도 부드럽게)
    func scheduleIdleTick() {
        idleTick?.invalidate()
        let now = Date()
        let next = Calendar.current.nextDate(after: now, matching: DateComponents(second: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(60)
        let t = Timer(fire: next.addingTimeInterval(0.05), interval: 0, repeats: false) { [weak self] _ in
            guard let self else { return }
            if self.model.form == .island {
                withAnimation(self.model.style.quickAnim) { self.model.idleNow = Date() }
            }
            self.scheduleIdleTick()
        }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        idleTick = t
    }

    func start() {
        layoutScreen()
        setPanel(fixedPanelSize())
        panel.orderFrontRegardless()
        if !demoMode { startMouseTracking() }
        scheduleIdleTick()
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
            .map { inline, dash, on in on && !dash && (inline.showsMusic || inline == .trackInfo) }
            .removeDuplicates()
            .sink { [weak self] v in
                guard let self else { return }
                self.waveformVisible = v
                DispatchQueue.main.async { self.onEvent(.waveformVisible(v)) }
            }
        // 통화 파형이 실제로 보이는 경우: 통화만 뜬 표시(노치 안 타이머가 자리를 쓰지 않을 때), 대시보드 닫힘, 창이 화면에 보임.
        // 값이 바뀌기 직전에 불리므로 다음 차례에 모델에서 다시 읽는다.
        voiceWaveSub = Publishers.CombineLatest4(model.$inline, model.$dashboard, model.$panelOnScreen, model.$timer)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    let m = self.model
                    let v = m.panelOnScreen && !m.dashboard && m.inline == .voice && !m.timerInside
                    guard v != self.voiceWaveVisible else { return }
                    self.voiceWaveVisible = v
                    self.onEvent(.voiceWaveVisible(v))
                }
            }
        dashSub = model.$dashboard.removeDuplicates().sink { [weak self] open in
            DispatchQueue.main.async { self?.onEvent(.dashboard(open)) }
            if !open { self?.endDashboardByKey() }
        }
        log("노치 배치: 화면 \(screenFrame.size) 노치 \(model.notch) (실제 노치=\(model.hasNotch)) 창 \(panel.frame.size) 위 여백 (\(model.style.topGap))")
    }

    // MARK: 화면 동작

    /// 노치 화면(NotchView, 대시보드)에서 생긴 동작을 처리한다. 새 버튼은 NotchViewAction에 넣고 여기서 처리한다.
    func handle(_ action: NotchViewAction) {
        switch action {
        case .tapInline: tappedInline()
        case .closePreview: onEvent(.previewClosed)
        case .shapeSize(let size): shapeChanged(size)
        case .music(let m): handleMusic(m)
        case .openItem(let item): openFromList(item)
        case .clearAll: clearAll()
        case .dismissItem(let item): dismiss(item)
        case .clearGroup(let bundle): clearGroup(bundle)
        case .toggleGroup(let bundle): toggleGroup(bundle)
        case .emoji(let e): pickEmoji(e)
        case .voice(let v): onEvent(.voice(v))
        case .toggleVoiceHidden: onEvent(.voiceHidden(!model.voiceHidden))
        case .outputMenu: showOutputMenu()
        case .timerMenu: showTimerMenu()
        case .stopwatchButton: stopwatchTapped()
        case .timer(let t): onEvent(.timer(t))
        case .calculatorButton: openCalculator()
        case .captureButton: openCapture()
        case .clipboardButton: openClipboard()
        case .clipboard(let a): handleClipboard(a)
        case .toggleControlCenter:
            withAnimation(groupAnim) { model.controlCenterExpanded.toggle() }
        }
    }

    // MARK: 창 크기

    /// 대시보드와 가장 넓은 인라인 표시가 모두 들어가는 고정 크기
    func fixedPanelSize() -> CGSize {
        let w = max(model.heroMaxWidth, model.dashboardWidth, model.notch.width + model.maxWing * 2)
        // 아일랜드는 위 여백과 대시보드 그림자가 들어갈 만큼 더 둔다
        let extra = model.form == .island ? model.style.topGap + 24 : 0
        // 아일랜드 사이드 캡슐은 가운데 캡슐 오른쪽 바깥에 뜨므로 창을 양쪽으로 그만큼 넓힌다(창은 화면 가운데 기준)
        let side = model.form == .island ? model.sideMax * 2 : 0
        // 아이콘을 피해 왼쪽으로 옮기면 가장 넓은 인라인이 모두 왼쪽에 놓일 수 있다
        let shifted = widePanel ? Island.maxWidth * 2 : 0
        let maxH = max(model.dashboardMaxHeight, model.heroMaxHeight)
        return CGSize(width: max(w + side, shifted) + earPad * 2, height: model.notch.height + maxH + extra)
    }

    /// 메뉴 막대에 남은 자리를 다시 계산한다(아이콘이 늘거나 줄 때, 맨 앞 앱이 바뀔 때, 화면이 바뀔 때)
    func setBarUse(_ use: MenuBarUse?) {
        barUse = use
        let room = barRoomNow()
        guard room != model.barRoom else { return }
        if needsWidePanel(room) != widePanel, !widePanel {
            widePanel = true
            setPanel(fixedPanelSize())
        }
        withAnimation(model.style.quickAnim) {
            model.barRoom = room
            if model.hasNotch { model.wing = model.wing(for: model.inline) }   // 타이머가 옆 알약과 노치 안을 오가면 폭도
        }
        refresh()   // 노치 옆 칸이 막히거나 비면 접고 편다
        if !demoMode { checkMouse() }
    }

    func barRoomNow() -> BarRoom? {
        // 확인용 --fake-bar-room <왼쪽,오른쪽>: 화면 가운데에서 쓸 수 있는 거리
        if let v = LaunchOptions.fakeBarRoom { return v }
        return barUse?.room(screenWidth: screenFrame.width)
    }

    func needsWidePanel(_ room: BarRoom?) -> Bool {
        guard !model.hasNotch else { return false }   // 노치는 옮기지 않는다
        return room.map { $0.right < Island.maxWidth / 2 + model.sideMax } ?? false
    }

    func setPanel(_ s: CGSize) {
        let f = screenFrame
        // 창 자리는 정수 pt로(창 폭이 홀수면 가운데가 0.5pt에 걸려 1배 해상도 화면에서 흐려진다)
        var at = CGPoint.zero
        if let n = LaunchOptions.demoSlot { at = CGPoint(x: n % 2 == 0 ? -450 : 450, y: n < 2 ? 0 : -560) }
        panel.setFrame(NSRect(x: (f.midX - s.width / 2).rounded(.down) + at.x, y: (f.maxY - s.height).rounded(.down) + at.y,
                              width: s.width, height: s.height),
                       display: true)
    }

}

/// NSMenuItem의 동작을 클로저로 받는다(메뉴 항목의 target은 NSObject여야 한다)
final class MenuAction: NSObject {
    let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
    @objc func fire() { run() }
}
