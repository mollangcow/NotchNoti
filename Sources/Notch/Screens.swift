// Screens.swift: 노치를 어느 화면에 띄울지(내장 화면은 늘, 외장 모니터는 켠 것만).
//
// 노치 하나는 NotchController가 맡는다. NotchHub는 설정에 맞게 화면마다 NotchController를 만들고 없애며,
// 알림, 음악, 시스템 OSD 같은 내용을 모든 노치에 함께 보낸다. 앱의 다른 부분은 NotchHub만 쓴다.

import Cocoa

// MARK: - 화면 정보

/// 노치를 띄울 화면(2026-12-29 상우님: 내장 화면은 늘 켜고, 외장 모니터는 하나씩 켜고 끈다)
struct DisplayChoice: Equatable {
    /// 연결한 적이 있는 외장 모니터의 켬/끔(화면 ID → 켬). 뽑았다 다시 꽂아도 그대로다.
    var external: [String: Bool] = [:]
    /// 처음 연결한 모니터에도 띄울지
    var newOn = false

    func isOn(_ id: String, builtin: Bool) -> Bool { builtin || (external[id] ?? newOn) }

    /// 노치를 띄울 화면 ID(내장 화면 먼저). 켠 화면이 하나도 없으면(맥북을 덮음, 내장 화면이 없는 맥) fallback 하나.
    func targets(_ screens: [(id: String, builtin: Bool)], fallback: String) -> [String] {
        let on = screens.filter { isOn($0.id, builtin: $0.builtin) }
        guard !on.isEmpty else { return [fallback] }
        return on.filter(\.builtin).map(\.id) + on.filter { !$0.builtin }.map(\.id)
    }

    /// 노치를 띄운 화면(shown) 가운데 알림을 띄울 화면(2026-12-29 상우님 요청). 고른 화면이 지금 하나도 없으면(모니터를 뽑음,
    /// 디스플레이 설정에서 끔) 알림을 놓치지 않게 첫 화면(내장 화면 먼저)에 띄운다.
    static func notiTargets(_ shown: [String], off: Set<String>) -> [String] {
        let on = shown.filter { !off.contains($0) }
        return on.isEmpty ? Array(shown.prefix(1)) : on
    }
    /// 화면 하나의 알림을 켜거나 끈 뒤의 끈 화면 목록. 지금 없는 화면의 선택은 그대로 둔다.
    static func notiOff(_ shown: [String], off: Set<String>, setting id: String, on: Bool) -> Set<String> {
        var chosen = Set(notiTargets(shown, off: off))
        if on { chosen.insert(id) } else { chosen.remove(id) }
        return off.subtracting(shown).union(Set(shown).subtracting(chosen))
    }

    /// 개발용 --display-mode <builtin|all>이 있으면 설정보다 우선한다. 데모와 점검은 사용자 설정과 연결된 모니터에 따라
    /// 달라지지 않게 늘 화면 하나에만 띄운다(2026-12-29: 모니터 세 대에 모두 떠 점검이 느리고 서로 겹쳤다).
    static let forced: DisplayChoice? = {
        switch LaunchOptions.displayMode.first {
        case "builtin": return DisplayChoice()
        case "all": return DisplayChoice(newOn: true)
        default: return demoMode ? DisplayChoice() : nil
        }
    }()
    static var current: DisplayChoice { forced ?? stored { UserDefaults.standard.object(forKey: $0) } }

    /// 저장된 값. 아직 없으면(v1.32까지에서 올라옴, 새로 설치) 예전 표시 방식(내장, 선택, 전체)에서 만든다.
    /// 예전 설정의 저장 이름은 여기에서만 쓴다.
    static func stored(_ read: (String) -> Any?) -> DisplayChoice {
        if let e = read(SettingKey.displayExternal.rawValue) as? [String: Bool] {
            return DisplayChoice(external: e, newOn: read(SettingKey.displayNewOn.rawValue) as? Bool ?? false)
        }
        switch read("display.mode") as? String {
        case "all": return DisplayChoice(newOn: true)
        case "selected":
            guard let id = read("display.screen") as? String, !id.isEmpty else { return DisplayChoice() }
            return DisplayChoice(external: [id: true])
        default: return DisplayChoice()
        }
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
        guard let s = screen(withID: id) else { return String(localized: "연결 안 됨") }
        return s.localizedName + (isBuiltin(s) ? String(localized: " (내장)") : "")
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
        var known = UserDefaults.standard.dictionary(forKey: SettingKey.menuBarHeights.rawValue) as? [String: Double] ?? [:]
        func remember(_ h: CGFloat) -> CGFloat {
            if known[key] != Double(h) { known[key] = Double(h); UserDefaults.standard.set(known, forKey: SettingKey.menuBarHeights.rawValue) }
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
    /// 메뉴 막대가 활성인 화면: 맨 앞 앱의 포커스된 창이 있는 화면(손쉬운 사용으로 읽음). 창이 없으면(빈 데스크톱을 누른
    /// Finder 등) 마우스가 있는 화면. 화면이 하나면 nil(늘 활성).
    static func activeScreenID() -> String? {
        let screens = NSScreen.screens
        guard screens.count > 1 else { return nil }
        let primaryHeight = screens.first?.frame.height ?? 0
        if let app = NSWorkspace.shared.frontmostApplication {
            let el = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(el, 0.2)
            if let w = attr(el, kAXFocusedWindowAttribute), CFGetTypeID(w) == AXUIElementGetTypeID(),
               let f = frame(w as! AXUIElement), f.width > 0 {
                let center = CGPoint(x: f.midX, y: primaryHeight - f.midY)   // 손쉬운 사용 좌표(위가 0) → 화면 좌표
                if let s = screens.first(where: { $0.frame.contains(center) }) { return id(s) }
            }
        }
        let m = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(m, $0.frame, false) }.map(id)
    }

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

    /// 연결된 화면 하나(설정의 목록과 미리보기)
    struct Connected: Identifiable, Equatable {
        let id: String, name: String, builtin: Bool, hasNotch: Bool
    }
    /// 연결된 화면 목록(내장 화면 먼저)
    static var connected: [Connected] {
        let all = NSScreen.screens.map {
            Connected(id: id($0), name: $0.localizedName, builtin: isBuiltin($0), hasNotch: $0.safeAreaInsets.top > 0)
        }
        return all.filter(\.builtin) + all.filter { !$0.builtin }
    }
    /// 지금 노치를 띄울 화면 ID
    static func targets(_ choice: DisplayChoice, _ screens: [Connected] = connected) -> [String] {
        guard !screens.isEmpty else { return [] }
        return choice.targets(screens.map { ($0.id, $0.builtin) }, fallback: id(builtinOrMain()))
    }
}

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

    /// 모든 노치가 함께 보이는 마지막 상태(새로 만든 노치에 넣어 준다)
    private var shared = SharedState()
    private var started = false
    private var screenObserver: NSObjectProtocol?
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
        c.onEvent = { [weak self] in self?.route($0) }
        return c
    }

    /// 노치 하나가 알린 일: 여러 화면에 함께 적용할 일은 여기서 처리하고, 나머지는 앱으로 넘긴다
    private func route(_ event: NotchEvent) {
        switch event {
        case .voiceHidden(let hidden): setVoiceHidden(hidden)
        case .dashboard: onEvent(.dashboard(dashboardOpen))
        case .waveformVisible: onEvent(.waveformVisible(waveformVisible))
        default: onEvent(event)
        }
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

    /// 아일랜드가 피할 메뉴 막대 아이콘과 앱 메뉴의 자리를 다시 읽는다(아일랜드가 있을 때만)
    private func checkMenuBarRoom() {
        guard !demoMode, controllers.contains(where: { !$0.model.hasNotch }) else { return }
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
        log("노치 화면: " + controllers.map { ScreenInfo.name($0.screenID) }.joined(separator: ", "))
    }

    // MARK: 모든 노치에 보내기

    /// 알림을 띄운다. 알림 설정에서 뺀 화면에는 띄우지 않고 알림 센터 목록에만 더한다.
    func show(_ item: NotiItem) {
        let shown = controllers.map(\.screenID)
        let on = demoMode ? shown : DisplayChoice.notiTargets(shown, off: AppSettings.shared.notiOffScreens)
        controllers.forEach { on.contains($0.screenID) ? $0.show(item) : $0.addToList(item) }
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

    // MARK: 데모·확인용(첫 노치)

    func simulateHover(_ inside: Bool) { primary.simulateHover(inside) }
    func simulateHoverOnly(_ inside: Bool) { primary.hoverFeedback(inside) }
    func snapshot(to path: String) { primary.snapshot(to: path) }
}
