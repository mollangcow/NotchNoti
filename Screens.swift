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
        case .builtin: return "내장 화면"
        case .selected: return "고른 화면"
        case .all: return "모든 화면"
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
    static func menuBarHeight(_ s: NSScreen) -> CGFloat? {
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
        let visible = s.frame.maxY - s.visibleFrame.maxY
        return visible >= 16 ? visible : nil
    }

    /// 노치가 없는 화면에 그릴 가상 노치 폭. 가운데에 카메라가 없으므로 실제 노치(약 185~220pt)보다 훨씬 좁게 둔다.
    /// 음악 제목이나 통화 시간이 들어가면 그만큼 가운데가 넓어진다(NotchController.centerExtra).
    static let virtualNotchWidth: CGFloat = 80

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
    var onVoiceAction: (VoiceAction) -> Void = { _ in } { didSet { controllers.forEach { $0.onVoiceAction = onVoiceAction } } }
    /// 어느 노치에서든 파형이 보이는지가 바뀌면 알린다
    var onWaveformVisible: (Bool) -> Void = { _ in }
    var waveformVisible: Bool { controllers.contains { $0.waveformVisible } }

    /// 새로 만든 노치에 넣어 줄 마지막 상태
    private var lastMusic = MusicState()
    private var inputGlyph = ""
    private var lastVoice = VoiceState()
    private var started = false
    private var screenObserver: NSObjectProtocol?

    init() {
        controllers = [makeController()]
    }

    private func makeController() -> NotchController {
        let c = NotchController()
        c.listProvider = listProvider
        c.onMusicCommand = onMusicCommand
        c.onMusicSeek = onMusicSeek
        c.onVoiceAction = onVoiceAction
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
                    c.setInitialInputGlyph(inputGlyph)
                    if lastMusic.hasTrack { c.updateMusic(lastMusic) }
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

    func showHUD(_ state: HUDState) { controllers.forEach { $0.showHUD(state) } }

    func updateVoice(_ v: VoiceState) {
        lastVoice = v
        controllers.forEach { $0.updateVoice(v) }
    }

    func setInitialInputGlyph(_ g: String) {
        inputGlyph = g
        controllers.forEach { $0.setInitialInputGlyph(g) }
    }

    func setAvatar(_ image: NSImage, itemID: String) { controllers.forEach { $0.setAvatar(image, itemID: itemID) } }

    /// 화면 설정(파형 모양 등)이 바뀌면 다시 그린다
    func refresh() { controllers.forEach { $0.model.objectWillChange.send() } }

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
    func snapshot(to path: String) { primary.snapshot(to: path) }
}
