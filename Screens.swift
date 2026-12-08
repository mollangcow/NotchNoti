// Screens.swift: 노치를 어느 화면에 띄울지(내장 화면, 고른 화면, 모든 화면).
//
// 노치 하나는 NotchController가 맡는다. NotchHub는 표시 방식에 맞게 화면마다 NotchController를 만들고 없애며,
// 알림, 음악, 시스템 OSD 같은 내용을 모든 노치에 함께 보낸다. 앱의 다른 부분은 NotchHub만 쓴다.

import Cocoa

// MARK: - 화면 정보

/// 노치를 띄울 화면을 고르는 방식
enum DisplayMode: String, CaseIterable, Identifiable {
    case builtin, selected, all
    var id: Self { self }
    var label: String {
        switch self {
        case .builtin: return "내장"
        case .selected: return "선택"
        case .all: return "전체"
        }
    }
    /// 개발용 --display-mode <builtin|selected|all>이 있으면 설정보다 우선한다
    static var current: DisplayMode {
        DisplayMode(rawValue: optionValues("--display-mode").first ?? AppSettings.string("display.mode", "builtin")) ?? .builtin
    }
}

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
        guard let s = screen(withID: id) else { return "연결 안 됨" }
        return s.localizedName + (isBuiltin(s) ? " (내장)" : "")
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
        var known = UserDefaults.standard.dictionary(forKey: "menuBarHeights") as? [String: Double] ?? [:]
        func remember(_ h: CGFloat) -> CGFloat {
            if known[key] != Double(h) { known[key] = Double(h); UserDefaults.standard.set(known, forKey: "menuBarHeights") }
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

    /// 설정에서 고를 화면 목록(ID, 이름)
    static var all: [(id: String, name: String)] {
        NSScreen.screens.map { s in (id(s), s.localizedName + (isBuiltin(s) ? " (내장)" : "")) }
    }
}

// MARK: - 여러 노치 관리

final class NotchHub {
    private(set) var controllers: [NotchController] = []
    /// 데모, 스냅샷 등 하나만 필요할 때 쓰는 노치
    var primary: NotchController { controllers[0] }
    var model: NotchModel { primary.model }

    var listProvider: () -> [NotiItem]? = { nil } { didSet { controllers.forEach { $0.listProvider = listProvider } } }
    var onMusicCommand: (Int) -> Void = { _ in } { didSet { controllers.forEach { $0.onMusicCommand = onMusicCommand } } }
    var onMusicSeek: (Double) -> Void = { _ in } { didSet { controllers.forEach { $0.onMusicSeek = onMusicSeek } } }
    var onMusicMode: (MusicModeAction) -> Void = { _ in } { didSet { controllers.forEach { $0.onMusicMode = onMusicMode } } }
    /// 어느 노치에서든 대시보드가 열려 있는지가 바뀌면 알린다
    var onDashboard: (Bool) -> Void = { _ in }
    var dashboardOpen: Bool { controllers.contains { $0.model.dashboard } }
    var onVoiceAction: (VoiceAction) -> Void = { _ in } { didSet { controllers.forEach { $0.onVoiceAction = onVoiceAction } } }
    var onOpenSettings: () -> Void = {} { didSet { controllers.forEach { $0.onOpenSettings = onOpenSettings } } }
    /// 어느 노치에서든 파형이 보이는지가 바뀌면 알린다
    var onWaveformVisible: (Bool) -> Void = { _ in }
    var waveformVisible: Bool { controllers.contains { $0.waveformVisible } }

    /// 새로 만든 노치에 넣어 줄 마지막 상태
    private var lastMusic = MusicState()
    private var inputState = HUDState(kind: .input, level: 0)
    private var lastVoice = VoiceState()
    /// 통화 카드의 눈 버튼으로 노치 통화 표시를 숨겼는지(모든 화면에 함께 적용, 연결이 끊기면 풀림)
    private var voiceHidden = false
    private var started = false
    private var screenObserver: NSObjectProtocol?
    private var fullscreenTimer: Timer?
    private var spaceObserver: NSObjectProtocol?

    init() {
        controllers = [makeController()]
    }

    private func makeController() -> NotchController {
        let c = NotchController()
        c.listProvider = listProvider
        c.onMusicCommand = onMusicCommand
        c.onMusicSeek = onMusicSeek
        c.onMusicMode = onMusicMode
        c.onDashboard = { [weak self] _ in
            guard let self else { return }
            self.onDashboard(self.dashboardOpen)
        }
        c.onVoiceAction = onVoiceAction
        c.onVoiceHide = { [weak self] in self?.setVoiceHidden($0) }
        c.onOpenSettings = onOpenSettings
        c.onWaveformVisible = { [weak self] _ in
            guard let self else { return }
            self.onWaveformVisible(self.waveformVisible)
        }
        return c
    }

    func start() {
        started = true
        primary.start()
        configure()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.configure()
        }
        // 전체 화면 확인: 스페이스가 바뀔 때 바로, 그 밖에는 1초마다(초록 버튼, 창 크기 바뀜 등 알림이 없는 경우)
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.checkFullscreen()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self?.checkFullscreen() }   // 전환 애니메이션이 끝난 뒤 한 번 더
        }
        fullscreenTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.checkFullscreen() }
        checkFullscreen()
    }

    /// 화면마다 전체 화면인지 보고 그 노치에 알린다(설정 "전체 화면에서 숨기기"가 꺼져 있으면 늘 아님)
    func checkFullscreen() {
        let on = AppSettings.isOn("display.fullscreenHide")
        for c in controllers {
            let fs = on && (ScreenInfo.screen(withID: c.screenID).map { ScreenInfo.isFullScreen($0) } ?? false)
            c.setFullscreen(fs)
        }
    }

    /// 표시 방식(설정)과 연결된 화면에 맞게 노치를 만들고 없애고 옮긴다
    func configure() {
        guard started else { return }
        let mode = DisplayMode.current
        if mode == .all {
            // 화면마다 노치 하나: 이미 그 화면을 맡은 노치는 그대로, 남는 노치는 새 화면에 다시 쓰고, 모자라면 만든다
            let screens = NSScreen.screens
            let ids = screens.map { ScreenInfo.id($0) }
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
                if fresh {
                    c.start()
                    c.setInitialInput(inputState)
                    if lastMusic.hasTrack { c.updateMusic(lastMusic) }
                    if voiceHidden { c.setVoiceHidden(true) }
                    if lastVoice.connected { c.updateVoice(lastVoice) }
                } else {
                    c.relayout()
                }
                next.append(c)
            }
            pool.forEach { $0.stop() }
            if !next.isEmpty { controllers = next }
        } else {
            // 화면 하나: 노치도 하나만 둔다
            for c in controllers.dropFirst() { c.stop() }
            controllers = [primary]
            switch mode {
            case .builtin: primary.screenProvider = { ScreenInfo.builtinOrMain() }
            case .selected:
                let id = AppSettings.string("display.screen", "")
                primary.screenProvider = { ScreenInfo.screen(withID: id) ?? ScreenInfo.builtinOrMain() }
            case .all: break
            }
            primary.relayout()
        }
        log("노치 화면: \(mode.label), " + controllers.map { ScreenInfo.name($0.screenID) }.joined(separator: ", "))
    }

    // MARK: 모든 노치에 보내기

    func show(_ item: NotiItem) { controllers.forEach { $0.show(item) } }

    func updateMusic(_ m: MusicState) {
        lastMusic = m
        controllers.forEach { $0.updateMusic(m) }
    }

    func showHUD(_ state: HUDState) {
        if state.kind == .input { inputState = state }   // 새로 만든 노치도 마지막 입력 소스 칸에서 출발하게
        controllers.forEach { $0.showHUD(state) }
    }

    /// 셔플, 반복 상태(대시보드 음악 카드)
    func updateModes(_ m: PlaybackModes) {
        controllers.forEach { if $0.model.modes != m { $0.model.modes = m } }
    }

    func updateVoice(_ v: VoiceState) {
        lastVoice = v
        controllers.forEach { $0.updateVoice(v) }
        // 연결이 끊기면 숨김을 푼다(다음에 채널에 들어가면 다시 보인다). 표시를 먼저 내린 뒤 풀어 잠깐 다시 보이지 않게 한다.
        if !v.connected && voiceHidden { setVoiceHidden(false) }
    }

    /// 노치와 아일랜드의 통화 표시를 숨기거나 다시 보인다(대시보드 통화 카드의 눈 버튼)
    func setVoiceHidden(_ hidden: Bool) {
        guard hidden != voiceHidden else { return }
        voiceHidden = hidden
        log("통화 표시: \(hidden ? "노치에서 숨김" : "다시 보임")")
        controllers.forEach { $0.setVoiceHidden(hidden) }
    }

    func setInitialInput(_ state: HUDState) {
        inputState = state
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

    // MARK: 데모·확인용(첫 노치)

    func simulateHover(_ inside: Bool) { primary.simulateHover(inside) }
    func simulateHoverOnly(_ inside: Bool) { primary.hoverFeedback(inside) }
    func snapshot(to path: String) { primary.snapshot(to: path) }
}
