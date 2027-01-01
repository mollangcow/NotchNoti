// CaptureFeature.swift: 스크롤 캡처 기능. 고른 범위에서 스크롤되는 부분만 찾아 긴 그림 한 장으로 잇고, 지우거나 복사하거나 파일로 저장한다.
// 화면 녹화 권한이 필요하다. 찍은 장면은 메모리에만 두고, 복사하거나 저장한 그림만 남긴다.

import Cocoa
import SwiftUI

/// 완성한 그림(PNG)을 남기는 곳
struct CaptureOutput {
    /// 클립보드에 넣는다(가로, 세로 점 수)
    let copy: (Data, Int, Int) -> Void
    /// 저장 위치에 파일로 쓴다(다른 스레드에서 부른다). 쓰지 못하면 false
    let write: (Data) -> Bool
    /// 저장 위치에 쓰지 못했을 때 저장할 곳을 묻는다
    let ask: (Data) -> Void
}

final class CaptureFeature: Feature {
    private let notch: NotchHub
    private let output: CaptureOutput
    private let openSettings: () -> Void
    /// 화면 하나를 덮는 창과 카드
    private struct Cover { let session: CaptureSession; let panel: CapturePanel; let card: CaptureCardPanel; let screen: NSScreen }
    /// 범위를 고르는 동안에는 모든 화면, 고른 뒤에는 그 화면 하나
    private var covers: [Cover] = []
    private var follow: Timer?
    private var stream: CaptureStream?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var wasOn = AppSettings.captureOn

    init(notch: NotchHub, output: CaptureOutput, openSettings: @escaping () -> Void) {
        self.notch = notch
        self.output = output
        self.openSettings = openSettings
    }

    func start() {
        GlobalHotKey.capture.action = { [weak self] in self?.shortcutPressed() }
        GlobalHotKey.captureEscape.action = { [weak self] in self?.close() }
        updateShortcut()
    }

    func applySettings() {
        let on = AppSettings.captureOn
        if on, !wasOn, !ScreenPermission.granted { ScreenPermission.request() }
        if !on { close() }
        wasOn = on
        updateShortcut()
    }

    func stop() { close(); GlobalHotKey.capture.set(nil) }

    func handle(_ event: NotchEvent) -> Bool {
        guard case .capture(let place) = event else { return false }
        open(place)
        return true
    }

    private func updateShortcut() { GlobalHotKey.capture.set(AppSettings.captureOn ? AppSettings.captureShortcut : nil) }

    /// 단축키: 열기 → (찍는 중이면) 완료, 범위를 고르는 중이면 닫기
    private func shortcutPressed() {
        switch session?.phase {
        case nil: notch.openCapture()
        case .picking: close()
        case .recording: session?.finish()
        default: break
        }
    }

    private func open(_ place: CalcPlace) {
        guard session == nil else { return }
        guard ScreenPermission.granted else {
            notch.calculatorClosed()
            ScreenPermission.request()
            openSettings()
            return
        }
        for var place in notch.coverForCapture() {
            guard let screen = ScreenInfo.screen(withID: place.screenID) else { continue }
            place.width = 440
            let s = CaptureSession(place: place, windows: Self.windows(on: screen), scale: screen.backingScaleFactor, mode: AppSettings.captureMode)
            s.onMode = { [weak self] m in
                AppSettings.captureMode = m
                self?.covers.forEach { if $0.session.mode != m { $0.session.mode = m } }
            }
            s.onStart = { [weak self, weak s] t in if let s { self?.record(t, s) } }
            s.onFinish = { [weak self] in self?.finish() }
            s.onSave = { [weak self] in self?.store($0, file: $1) }
            s.onClose = { [weak self] in self?.close() }
            covers.append(Cover(session: s, panel: CapturePanel(session: s, frame: screen.frame), card: CaptureCardPanel(session: s, screen: screen.frame), screen: screen))
        }
        guard !covers.isEmpty else { notch.calculatorClosed(); return }
        // 시작한 화면을 맨 앞에 둔다(키보드를 먼저 받는 화면)
        if let i = covers.firstIndex(where: { $0.session.place.screenID == place.screenID }) { covers.swapAt(0, i) }
        for c in covers { c.panel.orderFrontRegardless(); c.card.orderFrontRegardless() }
        covers[0].panel.makeKey()
        watch(.default, NSApplication.didChangeScreenParametersNotification) { [weak self] in self?.close() }
        watch(NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification) { [weak self] in
            if self?.session?.phase != .trimming { self?.close() }
        }
        // 범위를 고르다 다른 앱으로 넘어가면 닫는다. 다른 화면의 덮개 창으로 옮겨 간 것은 그대로 둔다.
        watch(.default, NSWindow.didResignKeyNotification) { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.session?.phase == .picking, !self.covers.contains(where: { $0.panel.isKeyWindow }) else { return }
                self.close()
            }
        }
        // 마우스가 간 화면의 덮개 창이 키보드와 마우스 움직임을 받게 한다
        let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.followMouse() }
        RunLoop.main.add(t, forMode: .common)
        follow = t
    }

    private func followMouse() {
        guard session?.phase == .picking, NSEvent.pressedMouseButtons == 0 else { return }
        let p = NSEvent.mouseLocation
        guard let c = covers.first(where: { NSMouseInRect(p, $0.screen.frame, false) }), !c.panel.isKeyWindow else { return }
        for o in covers where o.session !== c.session { o.session.hover = nil }
        c.panel.makeKey()
    }

    /// 범위를 고른 화면만 남긴다
    private func keep(_ s: CaptureSession) {
        follow?.invalidate(); follow = nil
        covers.filter { $0.session !== s }.forEach(Self.dismiss)
        covers.removeAll { $0.session !== s }
    }

    /// 카드가 줄어들고 화면이 밝아진 뒤 창을 치운다. 마우스와 키보드는 바로 쓰던 앱에 돌려준다.
    private static func dismiss(_ c: Cover) {
        c.panel.passThrough(true)
        c.card.ignoresMouseEvents = true
        c.card.orderFrontRegardless()
        withAnimation(dashAnim) { c.session.open = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45 * animScale) { c.panel.orderOut(nil); c.card.orderOut(nil) }
    }

    /// 찍는 중인 것(고르는 동안에는 시작한 화면의 것)
    var session: CaptureSession? { covers.first?.session }
    private var panel: CapturePanel? { covers.first?.panel }
    private var card: CaptureCardPanel? { covers.first?.card }
    func session(on screenID: String) -> CaptureSession? { covers.first { $0.session.place.screenID == screenID }?.session }

    private func record(_ target: CaptureTarget, _ s: CaptureSession) {
        keep(s)
        guard let screen = covers.first?.screen else { return }
        panel?.passThrough(true)
        card?.orderFrontRegardless()
        GlobalHotKey.captureEscape.set(Shortcut(keyCode: 53, mods: []))
        let st = CaptureStream(onProgress: { [weak s] in s?.progress($0) }, onFail: { [weak self] in self?.close() })
        stream = st
        Task { @MainActor [weak self] in
            do { try await st.start(target, on: screen) } catch {
                log("스크롤 캡처: 찍지 못함(\((error as NSError).domain) \((error as NSError).code))")
                if self?.stream === st { self?.close() }
            }
        }
    }

    private func finish() {
        GlobalHotKey.captureEscape.set(nil)
        stream?.finish { [weak self] r in
            guard let self, let s = self.session, s.phase == .finishing else { return }
            self.stream = nil
            guard let r else { self.close(); return }
            log("스크롤 캡처: \(r.image.width)×\(r.image.height)")
            s.finished(r)
            self.panel?.passThrough(false)
            self.card?.orderFrontRegardless()
        }
    }

    /// 덮개를 먼저 걷고(폴더 접근을 묻는 macOS 창이 가려지지 않게) 그림을 남긴다
    private func store(_ image: CGImage, file: Bool) {
        let s = session, output = output
        panel?.passThrough(true)
        card?.orderFrontRegardless()
        let closeThis = { [weak self] in if let self, self.session === s { self.close() } }
        DispatchQueue.global(qos: .userInitiated).async {
            guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                DispatchQueue.main.async(execute: closeThis)
                return
            }
            DispatchQueue.main.sync { output.copy(png, image.width, image.height) }
            let written = !file || output.write(png)
            log("스크롤 캡처: \(file ? (written ? "파일과 클립보드에 저장" : "저장 위치에 쓰지 못함, 클립보드에만 넣음") : "복사")")   // 번역 안 함: 로그용
            DispatchQueue.main.async {
                guard written else {
                    closeThis()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5 * animScale) { output.ask(png) }
                    return
                }
                s?.phase = .saved(file: file)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: closeThis)
            }
        }
    }

    private func close() {
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        GlobalHotKey.captureEscape.set(nil)
        stream?.stop()
        stream = nil
        follow?.invalidate(); follow = nil
        guard !covers.isEmpty else { return }
        let old = covers
        covers = []
        old.forEach(Self.dismiss)
        notch.calculatorClosed()
    }

    private func watch(_ center: NotificationCenter, _ name: Notification.Name, _ object: AnyObject? = nil, _ act: @escaping () -> Void) {
        observers.append((center, center.addObserver(forName: name, object: object, queue: .main) { _ in act() }))
    }

    /// 그 화면에 보이는 앱 창들(앞에 있는 것부터)
    private static func windows(on screen: NSScreen) -> [CaptureSession.Window] {
        let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
        let b = CGDisplayBounds(id), me = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { d in
            guard d[kCGWindowLayer as String] as? Int == 0, d[kCGWindowOwnerPID as String] as? Int32 != me,
                  (d[kCGWindowAlpha as String] as? Double ?? 1) > 0.05, let n = d[kCGWindowNumber as String] as? CGWindowID,
                  let dict = d[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: dict),
                  r.width >= 100, r.height >= 100, r.intersects(b) else { return nil }
            return CaptureSession.Window(id: n, frame: r.offsetBy(dx: -b.minX, dy: -b.minY))
        }
    }
}
