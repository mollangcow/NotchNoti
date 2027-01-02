// NotchHub.swift: 화면마다 노치를 두고 내용을 함께 보낸다
//
// 노치 하나는 NotchController가 맡는다. NotchHub는 설정(DisplayChoice)에 맞게 화면마다 NotchController를 만들고 없애며,
// 알림, 음악, 시스템 OSD 같은 내용을 모든 노치에 함께 보낸다. 앱의 다른 부분은 NotchHub만 쓴다.

import Cocoa

// MARK: - 여러 노치 관리

/// 모든 화면의 노치가 함께 보이는 상태. 화면이 새로 생기면 그 노치는 이 묶음 하나로 지금 상태를 받는다(apply(to:)).
/// 여러 화면에 함께 보일 상태를 더할 때는 여기에 값 하나와 apply(to:)에 한 줄을 넣는다(빠뜨리면 새 화면에서만 틀리게 보인다).
struct SharedState {
    var music = MusicState()
    /// 마지막 입력 소스(새 노치도 그 칸에서 출발한다)
    var input = HUDState(kind: .input, level: 0)
    var voice = VoiceState()
    /// 통화 카드의 눈 버튼으로 노치 통화 표시를 숨겼는지(연결이 끊기면 풀림)
    var voiceHidden = false
    var timer = TimerState()
    /// 화면 계산기를 쓸 수 있는지(글자 인식 준비가 끝남)
    var calculatorReady = false
    /// 클립보드 기록 목록
    var clipboardItems: [ClipboardEntry] = []
    /// 셔플, 반복 상태(대시보드 음악 카드)
    var modes = PlaybackModes()
    /// 웹 재생의 미리보기 가림(설정)
    var webMask = WebPreviewMask()
    /// 메뉴 막대에서 앱 메뉴와 아이콘이 쓰는 폭(아일랜드가 피할 자리)
    var barUse: MenuBarUse?

    /// 새로 만든 노치에 지금 상태를 넣는다(통화보다 숨김을 먼저 넣어 숨긴 통화가 잠깐 보이지 않게 한다)
    func apply(to c: NotchController) {
        c.setBarUse(barUse)
        c.setInitialInput(input)
        c.setWebMask(webMask)   // 음악보다 먼저: 가린 제목과 커버가 잠깐 보이지 않게
        if music.hasTrack { c.updateMusic(music) }
        if voiceHidden { c.setVoiceHidden(true) }
        if voice.connected { c.updateVoice(voice) }
        if timer != TimerState() { c.updateTimer(timer) }
        c.model.calculatorReady = calculatorReady
        if !clipboardItems.isEmpty { c.updateClipboard(clipboardItems) }
        if c.model.modes != modes { c.model.modes = modes }
    }
}

final class NotchHub {
    private(set) var controllers: [NotchController] = []
    /// 데모, 스냅샷 등 하나만 필요할 때 쓰는 노치
    var primary: NotchController { controllers[0] }
    var model: NotchModel { primary.model }

    var listProvider: () -> [NotiItem]? = { nil } { didSet { controllers.forEach { $0.listProvider = listProvider } } }
    /// 노치들이 알리는 일을 앱으로 넘긴다(NotchActions.swift). 화면 사이 일은 route(_:)가 먼저 처리한다.
    var onEvent: (NotchEvent) -> Void = { _ in }
    /// 어느 노치에서든 대시보드가 열려 있는지
    var dashboardOpen: Bool { controllers.contains { $0.model.dashboard } }
    /// 어느 노치에서든 파형이 보이는지
    var waveformVisible: Bool { controllers.contains { $0.waveformVisible } }
    /// 어느 노치에서든 통화 파형이 보이는지
    var voiceWaveVisible: Bool { controllers.contains { $0.voiceWaveVisible } }

    /// 모든 노치가 함께 보이는 마지막 상태(새로 만든 노치에 넣어 준다)
    private var shared = SharedState()
    private var started = false
    private var fullscreenTimer: Timer?
    private var spaceObserver: NSObjectProtocol?
    private var activateObserver: NSObjectProtocol?
    private let menuBar = MenuBarWatcher()
    private var ticks = 0

    init() {
        controllers = [makeController()]
    }

    private func makeController() -> NotchController {
        let c = NotchController()
        c.listProvider = listProvider
        c.onEvent = { [weak self, weak c] in self?.route($0, from: c) }
        return c
    }

    /// 노치 하나가 알린 일: 여러 화면에 함께 적용할 일은 여기서 처리하고, 나머지는 앱으로 넘긴다
    private func route(_ event: NotchEvent, from sender: NotchController?) {
        switch event {
        case .voiceHidden(let hidden): setVoiceHidden(hidden)
        case .previewClosed: controllers.forEach { $0.closePreview() }
        case .dashboard:
            if let sender, sender.model.dashboard { Self.closeOthers(controllers, except: sender) }
            onEvent(.dashboard(dashboardOpen))
        case .emojiOpen: onEvent(.emojiOpen(emojiOpen))
        case .waveformVisible: onEvent(.waveformVisible(waveformVisible))
        case .voiceWaveVisible: onEvent(.voiceWaveVisible(voiceWaveVisible))
        default: onEvent(event)
        }
    }

    /// 알림 센터(이모지, 클립보드 패널 포함)는 한 화면에서만 연다: 한 화면에서 열리면 다른 화면의 것을 닫는다
    static func closeOthers(_ controllers: [NotchController], except opened: NotchController) {
        for c in controllers where c !== opened && c.model.dashboard { c.closeForOtherScreen() }
    }

    func start() {
        started = true
        primary.start()
        configure()
        ScreenList.shared.onChange = { [weak self] in
            self?.configure()
            // 해상도를 바꾸면 메뉴 막대 창이 알림보다 늦게 새 높이로 바뀔 수 있어, 1초 뒤 한 번 더 잰다
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.controllers.forEach { $0.relayout() } }
        }
        // 전체 화면 확인: 스페이스가 바뀔 때 바로, 그 밖에는 1초마다(초록 버튼, 창 크기 바뀜 등 알림이 없는 경우)
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.checkFullscreen()
            self?.checkActiveMenuBar()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self?.checkFullscreen() }   // 전환 애니메이션이 끝난 뒤 한 번 더
        }
        fullscreenTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.checkFullscreen()
            self?.checkActiveMenuBar()
            self?.ticks += 1
            if let n = self?.ticks, n % 2 == 0 { self?.checkMenuBarRoom() }
        }
        menuBar.onChange = { [weak self] use in
            guard let self else { return }
            log("메뉴 막대 자리: 앱 메뉴 \(Int(use.menus))pt, 아이콘 \(Int(use.icons))pt")
            self.shared.barUse = use
            self.controllers.forEach { $0.setBarUse(use) }
        }
        checkMenuBarRoom()
        // 맨 앞 앱이 바뀌면 활성 메뉴 막대도 바로 다시 본다(다른 화면의 창을 누르면 그 화면의 메뉴 막대가 활성이 된다)
        activateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.checkActiveMenuBar()
            self?.checkMenuBarRoom()
        }
        checkFullscreen()
        checkActiveMenuBar()
    }

    /// 화면마다 전체 화면인지 보고 그 노치에 알린다(설정 "전체 화면에서 숨기기"가 꺼져 있으면 늘 아님)
    func checkFullscreen() {
        let on = AppSettings.isOn(.displayFullscreenHide)
        for c in controllers {
            let fs = on && (ScreenInfo.screen(withID: c.screenID).map { ScreenInfo.isFullScreen($0) } ?? false)
            c.setFullscreen(fs)
        }
    }

    /// 아일랜드가 피할 메뉴 막대 아이콘과 앱 메뉴의 자리를 다시 읽는다(아일랜드가 있거나, 노치에 계속 떠 있는 표시가 있을 때만)
    private func checkMenuBarRoom() {
        guard !demoMode, controllers.contains(where: { !$0.model.hasNotch || $0.hasLastingInline }) else { return }
        menuBar.check()
    }

    /// 화면마다 메뉴 막대가 활성인지 알린다(비활성 화면의 아일랜드는 흐리게, 시스템 알약과 같게)
    func checkActiveMenuBar() {
        guard !demoMode else { return }   // 데모와 자체 점검은 실제 화면 상태와 상관없이 늘 활성으로 찍는다
        let active = ScreenInfo.activeScreenID()
        for c in controllers { c.setMenuBarActive(active == nil || c.screenID == active) }
    }

    /// 설정과 연결된 화면에 맞게 노치를 만들고 없애고 옮긴다
    func configure() {
        guard started else { return }
        AppSettings.shared.rememberScreens()
        let ids = ScreenInfo.targets(.current)
        guard !ids.isEmpty else { return }   // 화면이 하나도 없는 동안(덮개를 덮는 중 등)은 그대로 둔다
        // 화면마다 노치 하나: 이미 그 화면을 맡은 노치는 그대로, 남는 노치는 새 화면에 다시 쓰고, 모자라면 만든다
        var pool = controllers
        var next: [NotchController] = []
        for id in ids {
            let c: NotchController
            var fresh = false
            if let i = pool.firstIndex(where: { $0.screenID == id }) {
                c = pool.remove(at: i)
            } else if let i = pool.firstIndex(where: { !ids.contains($0.screenID) }) {
                c = pool.remove(at: i)
            } else {
                c = makeController()
                fresh = true
            }
            c.screenProvider = { ScreenInfo.screen(withID: id) }
            // 음악과 통화를 넣기 전에 정해, 끈 화면에 잠깐 보이지 않게 한다
            c.setPlayingHidden(!demoMode && AppSettings.shared.playingOffScreens.contains(id))
            if fresh {
                c.start()
                shared.apply(to: c)
            } else {
                c.relayout()
            }
            next.append(c)
        }
        pool.forEach { $0.stop() }
        controllers = next
        onEvent(.emojiOpen(emojiOpen))   // 이모지 패널을 연 화면이 빠졌으면 Esc를 놓아준다
        log("노치 화면: " + controllers.map { ScreenInfo.name($0.screenID) }.joined(separator: ", "))
    }

    // MARK: 모든 노치에 보내기

    /// 알림을 띄운다. 뜨는 방식(인라인, 살짝 펼침)은 화면마다 다르고, 알림 설정에서 끈 화면에는 띄우지 않고 알림 센터 목록에만 더한다.
    func show(_ item: NotiItem) {
        let shown = controllers.map(\.screenID)
        let on = demoMode ? shown : DisplayChoice.notiTargets(shown, off: AppSettings.shared.notiOffScreens)
        let peek = AppSettings.shared.notiPeekScreens
        for c in controllers {
            if on.contains(c.screenID) { c.show(item, peek: demoMode ? LaunchOptions.notiPeek : peek.contains(c.screenID)) } else { c.addToList(item) }
        }
    }
    /// 미리보기로 띄우지 않고 알림 센터 목록에만 더한다
    func addToList(_ item: NotiItem) { controllers.forEach { $0.addToList(item) } }

    func updateMusic(_ m: MusicState) {
        shared.music = m
        controllers.forEach { $0.updateMusic(m) }
    }

    func showHUD(_ state: HUDState) {
        if state.kind == .input { shared.input = state }   // 새로 만든 노치도 마지막 입력 소스 칸에서 출발하게
        controllers.forEach { $0.showHUD(state) }
    }

    /// 웹 재생의 미리보기 가림(설정 → 지금 재생 중 → 웹)
    func setWebMask(_ m: WebPreviewMask) {
        guard m != shared.webMask else { return }
        shared.webMask = m
        log("웹 재생 미리보기: 이름 \(m.hideTitle ? "비공개" : "표시"), 앨범 커버 \(m.hideArt ? "비공개" : "표시")")
        controllers.forEach { $0.setWebMask(m) }
    }

    /// 셔플, 반복 상태(대시보드 음악 카드)
    func updateModes(_ m: PlaybackModes) {
        shared.modes = m
        controllers.forEach { if $0.model.modes != m { $0.model.modes = m } }
    }

    func updateTimer(_ s: TimerState) {
        shared.timer = s
        controllers.forEach { $0.updateTimer(s) }
        if s.active { checkMenuBarRoom() }
    }

    /// 계산기나 스크롤 캡처가 닫힘(열지 못했을 때도)
    func calculatorClosed() { controllers.forEach { $0.calculatorClosed() } }

    func setCalculatorReady(_ on: Bool) {
        shared.calculatorReady = on
        controllers.forEach { $0.model.calculatorReady = on }
    }

    func updateClipboard(_ items: [ClipboardEntry]) {
        shared.clipboardItems = items
        controllers.forEach { $0.updateClipboard(items) }
    }

    func updateVoice(_ v: VoiceState) {
        shared.voice = v
        controllers.forEach { $0.updateVoice(v) }
        // 연결이 끊기면 숨김을 푼다(다음에 채널에 들어가면 다시 보인다). 표시를 먼저 내린 뒤 풀어 잠깐 다시 보이지 않게 한다.
        if !v.connected && shared.voiceHidden { setVoiceHidden(false) }
    }

    /// 노치와 아일랜드의 통화 표시를 숨기거나 다시 보인다(대시보드 통화 카드의 눈 버튼)
    func setVoiceHidden(_ hidden: Bool) {
        guard hidden != shared.voiceHidden else { return }
        shared.voiceHidden = hidden
        log("통화 표시: \(hidden ? "노치에서 숨김" : "다시 보임")")
        controllers.forEach { $0.setVoiceHidden(hidden) }
    }

    func setInitialInput(_ state: HUDState) {
        shared.input = state
        controllers.forEach { $0.setInitialInput(state) }
    }

    func setAvatar(_ image: NSImage, itemID: String) { controllers.forEach { $0.setAvatar(image, itemID: itemID) } }

    /// 화면 설정(파형 모양 등)이 바뀌면 다시 그린다
    func refresh() {
        controllers.forEach { $0.model.objectWillChange.send(); $0.refitInline() }   // 모양 설정 등이 바뀌면 떠 있는 인라인 폭도 다시 잰다
    }

    // MARK: 이모지 패널(한 화면에만 연다)

    var emojiOpen: Bool { controllers.contains { $0.emojiOpen } }

    func toggleEmoji() {
        if emojiOpen { closeEmoji(); return }
        let under = ScreenInfo.underMouse().map { ScreenInfo.id($0) }
        (controllers.first { $0.screenID == under } ?? primary).openEmoji()
    }

    func closeEmoji() { controllers.forEach { $0.closeEmoji() } }

    // MARK: 단축키로 여닫는 알림 센터

    /// 단축키: 알림 센터가 열려 있으면 닫고, 아니면 마우스가 있는 화면에 연다(이모지, 클립보드 패널이 떠 있으면 알림 센터로 바꾼다)
    func toggleDashboard() {
        let open = controllers.filter { $0.model.dashboard && !$0.model.emojiMode && !$0.model.clipboardMode }
        if !open.isEmpty { open.forEach { $0.closeDashboardByKey() }; return }
        let under = ScreenInfo.underMouse().map { ScreenInfo.id($0) }
        (controllers.first { $0.screenID == under } ?? primary).openDashboardByKey()
    }

    /// Esc: 단축키로 연 알림 센터를 닫는다
    func closeKeyDashboard() { controllers.filter(\.dashboardByKey).forEach { $0.closeDashboardByKey() } }

    // MARK: 클립보드 패널(한 화면에만 연다)

    /// 단축키: 열려 있으면 닫고, 아니면 마우스가 있는 화면에 연다
    func toggleClipboard() {
        let open = controllers.filter { $0.model.clipboardMode }
        if !open.isEmpty { open.forEach { $0.closeClipboard(backToDashboard: false) }; return }
        let under = ScreenInfo.underMouse().map { ScreenInfo.id($0) }
        (controllers.first { $0.screenID == under } ?? primary).openClipboard()
    }

    /// 스크롤 캡처는 모든 화면을 덮는다: 화면마다 카드 자리를 알려 주고, 노치들은 마우스를 받지 않게 한다.
    /// 노치를 띄우지 않는 화면은 아일랜드와 같은 자리를 쓴다.
    func coverForCapture() -> [CalcPlace] {
        controllers.forEach { $0.yieldToOverlay() }
        return NSScreen.screens.map { s in
            let id = ScreenInfo.id(s)
            return controllers.first { $0.screenID == id }?.overlayPlace
                ?? CalcPlace(screenID: id, size: s.frame.size, notch: CGSize(width: 90, height: max(24, s.safeAreaInsets.top)), hasNotch: false, topGap: max(3, s.safeAreaInsets.top))
        }
    }

    /// 단축키로 마우스가 있는 화면에서 스크롤 캡처를 연다
    func openCapture() {
        guard !controllers.contains(where: { $0.calculatorOpen }) else { return }
        let under = ScreenInfo.underMouse().map { ScreenInfo.id($0) }
        let c = controllers.first { $0.screenID == under } ?? primary
        Self.closeOthers(controllers, except: c)
        c.openCapture()
    }

    // MARK: 데모·확인용(첫 노치)

    func simulateHover(_ inside: Bool) { primary.simulateHover(inside) }
    func simulateHoverOnly(_ inside: Bool) { primary.hoverFeedback(inside) }
    func snapshot(to path: String) { primary.snapshot(to: path) }
}
