// CalculatorFeature.swift: 화면 계산기 기능. 제어 센터의 버튼을 누르면 그 화면을 멈춘 그림으로 덮고, 숫자를 눌러 계산하게 한다.
// 화면 녹화 권한이 필요하다. 찍은 화면은 계산하는 동안 메모리에만 두고, 저장하거나 보내지 않는다.

import Cocoa
import ScreenCaptureKit

enum ScreenPermission {
    static var granted: Bool { CGPreflightScreenCaptureAccess() }
    /// 권한을 묻는다(이미 거부했으면 macOS가 창을 띄우지 않는다)
    @discardableResult static func request() -> Bool {
        let ok = CGRequestScreenCaptureAccess()
        log("권한: 화면 녹화 \(ok ? "허용됨" : "요청함")")
        return ok
    }
}

final class CalculatorFeature: Feature {
    private let ready: (Bool) -> Void
    private let closed: () -> Void
    private let openSettings: () -> Void
    private var wasOn = AppSettings.calculatorOn
    /// 글자 인식 준비(NumberReader.prepare): 시작했는지, 끝났는지
    private var preparing = false, prepared = false
    private var opening = false
    private var panel: CalcPanel?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init(ready: @escaping (Bool) -> Void, closed: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.ready = ready
        self.closed = closed
        self.openSettings = openSettings
    }

    func start() { prepare() }

    func applySettings() {
        let on = AppSettings.calculatorOn
        defer { wasOn = on }
        guard on != wasOn else { return }
        if on {
            prepare()
            if !ScreenPermission.granted { ScreenPermission.request() }
        } else { close() }
    }

    func stop() { close() }

    func handle(_ event: NotchEvent) -> Bool {
        guard case .calculator(let place) = event else { return false }
        open(place)
        return true
    }

    /// 버튼을 켠 사람의 Mac에서만 준비한다. 처음 한 번은 30초 넘게 걸리고, 가장 낮은 우선순위(background)로는 4분이 넘어 utility로 돌린다.
    private func prepare() {
        guard AppSettings.calculatorOn, !preparing else { return }
        preparing = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let t = Date()
            NumberReader.prepare()
            log("계산기: 글자 인식 준비 끝(\(String(format: "%.1f", Date().timeIntervalSince(t)))초)")
            DispatchQueue.main.async { self?.prepared = true; self?.ready(true) }
        }
    }

    private func open(_ place: CalcPlace) {
        guard prepared, panel == nil, !opening else { return }   // 이미 여는 중
        guard ScreenPermission.granted else {
            closed()
            ScreenPermission.request()
            openSettings()   // 알림 센터 설정의 계산기 권한 줄에서 시스템 설정을 바로 열 수 있다
            return
        }
        guard let screen = ScreenInfo.screen(withID: place.screenID) else { closed(); return }
        opening = true
        Task { @MainActor in
            defer { opening = false }
            do {
                let image = try await Self.capture(screen)
                show(CalcSession(image: image, place: place), on: screen)
            } catch { closed(); log("계산기: 화면을 찍지 못함(\((error as NSError).domain) \((error as NSError).code))") }
        }
    }

    /// 그 화면을 찍는다. NotchNoti의 창(닫히는 중인 알림 센터 등)은 뺀다.
    private static func capture(_ screen: NSScreen) async throws -> CGImage {
        let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == id }) else { throw CocoaError(.featureUnsupported) }
        let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let config = SCStreamConfiguration()
        config.width = Int(screen.frame.width * screen.backingScaleFactor)
        config.height = Int(screen.frame.height * screen.backingScaleFactor)
        config.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, excludingApplications: me, exceptingWindows: []),
                                                          configuration: config)
    }

    private func show(_ session: CalcSession, on screen: NSScreen) {
        let p = CalcPanel(session: session, frame: screen.frame)
        session.onClose = { [weak self] in self?.close() }
        panel = p
        p.makeKeyAndOrderFront(nil)
        // 다른 창으로 넘어가거나 화면이 바뀌면 멈춘 그림이 실제 화면과 달라지므로 닫는다
        watch(.default, NSWindow.didResignKeyNotification, p)
        watch(.default, NSApplication.didChangeScreenParametersNotification, nil)
        watch(NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification, nil)
        DispatchQueue.global(qos: .userInitiated).async {
            let t = Date(), list = NumberReader.read(session.image)
            log("계산기: 숫자 \(list.count)개 찾음(\(String(format: "%.2f", Date().timeIntervalSince(t)))초)")
            DispatchQueue.main.async { session.found(list) }
        }
    }

    private func watch(_ center: NotificationCenter, _ name: Notification.Name, _ object: AnyObject?) {
        observers.append((center, center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in self?.close() }))
    }

    private func close() {
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        guard let p = panel else { return }
        panel = nil
        p.orderOut(nil)
        closed()
    }
}
