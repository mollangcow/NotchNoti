// ClipboardFeature.swift: macOS 클립보드(NSPasteboard.general) 감시, 기본 스크린샷 자동 감지, 노치 연동.
// 비밀번호 관리자의 숨김/일시 복사는 기록하지 않고, 로그에는 항목 종류와 크기만 남긴다.

import Cocoa
import Darwin

/// 클립보드 패널에서 컨트롤러/기능으로 보내는 동작
enum ClipboardAction {
    case copy(UUID)
    case save(UUID)
    case togglePin(UUID)
    case delete(UUID)
    case clear(ClipboardKind?, pinOnly: Bool)
    case back
    case close
    case dragging(Bool)
}

final class ClipboardFeature: Feature {
    static let sharedStore = ClipboardStore(maxItems: AppSettings.clipboardLimit)

    private let notch: NotchHub
    private let store: ClipboardStore
    private var timer: Timer?
    private var lastChangeCount = -1
    private var wasOn = AppSettings.clipboardOn
    private var screenshotWatcher: ScreenshotWatcher?

    init(notch: NotchHub, store: ClipboardStore = ClipboardFeature.sharedStore) {
        self.notch = notch
        self.store = store
    }

    func start() {
        sync()
        GlobalHotKey.clipboard.action = { [weak self] in self?.notch.toggleClipboard() }
        updateShortcut()
        guard AppSettings.clipboardOn else { return }
        startWatching()
    }

    func applySettings() {
        store.maxItems = AppSettings.clipboardLimit
        store.trim()
        let on = AppSettings.clipboardOn
        defer { wasOn = on }
        if on != wasOn {
            if on { startWatching() } else { stopWatching() }
        }
        updateShortcut()
        sync()
    }

    func stop() {
        stopWatching()
        GlobalHotKey.clipboard.set(nil)
    }

    private func updateShortcut() {
        GlobalHotKey.clipboard.set(AppSettings.clipboardOn ? AppSettings.clipboardShortcut : nil)
    }

    func handle(_ event: NotchEvent) -> Bool {
        guard case .clipboard(let action) = event else { return false }
        switch action {
        case .copy(let id):
            if let entry = store.items.first(where: { $0.id == id }) {
                if store.copyToPasteboard(entry) {
                    lastChangeCount = NSPasteboard.general.changeCount
                    log("클립보드: \(entry.kind.rawValue) 복사(\(ClipboardLogic.byteString(entry.byteSize)))")
                }
            }
        case .save(let id):
            if let entry = store.items.first(where: { $0.id == id }) {
                if store.saveImageToDisk(entry) != nil {
                    log("클립보드: 이미지 파일 저장(\(ClipboardLogic.byteString(entry.byteSize)))")
                }
            }
        case .togglePin(let id):
            store.togglePin(id: id)
            sync()
        case .delete(let id):
            store.remove(id: id)
            sync()
        case .clear(let kind, let pinOnly):
            let before = store.items.count
            store.clear(kind: kind, pinOnly: pinOnly)
            log("클립보드: 지우기(\(kind?.rawValue ?? "all"), 고정=\(pinOnly), \(before - store.items.count)개 삭제)")
            sync()
        case .back, .close, .dragging:
            break
        }
        return true
    }

    private func startWatching() {
        if timer == nil {
            // 앱 시작 시점에 이미 클립보드에 들어 있던 항목도 최초 1회 읽어 들인다(중복이면 해시로 걸러진다)
            lastChangeCount = -1
            store.readingInitial = true
            poll(initial: true)
            store.readingInitial = false
            if AppSettings.clipboardSeenAt == nil { AppSettings.clipboardSeenAt = Date() }   // 처음 쓸 때: 지금까지의 기록은 본 것으로 둔다
            let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in self?.poll(initial: false) }
            t.tolerance = 0.1
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        if screenshotWatcher == nil {
            let w = ScreenshotWatcher { [weak self] png, width, height in
                guard let self else { return }
                let entry = self.store.addImage(pngData: png, width: width, height: height,
                                                sourceBundle: "com.apple.screenshot.launcher",
                                                sourceApp: String(localized: "스크린샷"))
                log("클립보드: macOS 스크린샷 감지(\(width)×\(height), \(ClipboardLogic.byteString(entry.byteSize)))")
                self.sync()
            }
            w.start()
            screenshotWatcher = w
        }
    }

    /// 스크롤 캡처로 만든 그림을 남기는 곳: 클립보드와, 이미지 저장 위치의 파일
    var captureOutput: CaptureOutput {
        let store = store
        return CaptureOutput(copy: { [weak self] in self?.addCapture($0, $1, $2) },
                             write: { store.writeToSaveFolder($0, date: Date()) != nil },
                             ask: { NSApp.activate(ignoringOtherApps: true); _ = store.askWhereToSave($0, date: Date()) })
    }

    /// 스크롤 캡처로 만든 그림을 시스템 클립보드와 기록에 넣는다(기록을 껐으면 시스템 클립보드에만)
    private func addCapture(_ png: Data, _ width: Int, _ height: Int) {
        guard AppSettings.clipboardOn else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setData(png, forType: .png)
            return
        }
        let entry = store.addImage(pngData: png, width: width, height: height, sourceApp: String(localized: "스크롤 캡처"))
        store.copyToPasteboard(entry)
        lastChangeCount = NSPasteboard.general.changeCount
        log("클립보드: 스크롤 캡처 넣음(\(width)×\(height), \(ClipboardLogic.byteString(entry.byteSize)))")
        sync()
    }

    private func stopWatching() {
        timer?.invalidate()
        timer = nil
        screenshotWatcher?.stop()
        screenshotWatcher = nil
    }

    private func sync() {
        notch.updateClipboard(store.items)
    }

    private func poll(initial: Bool) {
        let pb = NSPasteboard.general
        let count = pb.changeCount
        guard count != lastChangeCount else { return }
        lastChangeCount = count
        if store.lastWrittenChangeCount == count { return }

        let types = (pb.types ?? []).map(\.rawValue)
        guard !types.isEmpty, !ClipboardClassifier.isConcealed(types: types) else { return }

        let front = initial ? nil : NSWorkspace.shared.frontmostApplication
        let me = ProcessInfo.processInfo.processIdentifier
        let sourceBundle = front?.processIdentifier == me ? nil : front?.bundleIdentifier
        let sourceApp = front?.processIdentifier == me ? nil : front?.localizedName

        // 1. 파일 URL 확인
        let fileURLs = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        let filePaths = fileURLs.filter(\.isFileURL).map(\.path)

        // 2. 이미지 데이터 확인(파일이 없을 때만)
        let imageData: (png: Data, w: Int, h: Int)? = filePaths.isEmpty ? Self.readImage(from: pb) : nil

        // 3. 텍스트 확인
        let text = pb.string(forType: .string)

        guard let kind = ClipboardClassifier.classify(filePaths: filePaths, hasImage: imageData != nil, text: text) else { return }

        if ClipboardClassifier.isExcludedApp(bundleID: sourceBundle, kind: kind, excluded: AppSettings.clipboardExcludedApps) {
            log("클립보드: 제외 앱 항목 건너뜀(\(kind.rawValue))")
            return
        }

        switch kind {
        case .file:
            let entry = store.addFiles(filePaths, sourceBundle: sourceBundle, sourceApp: sourceApp)
            log("클립보드: 파일 \(filePaths.count)개 기록(\(ClipboardLogic.byteString(entry.byteSize)))")
        case .image:
            guard let img = imageData else { return }
            let isScreencapture = sourceBundle == "com.apple.screencaptureui" || sourceBundle == "com.apple.screenshot.launcher"
            let entry = store.addImage(pngData: img.png, width: img.w, height: img.h,
                                       sourceBundle: isScreencapture ? "com.apple.screenshot.launcher" : sourceBundle,
                                       sourceApp: isScreencapture ? String(localized: "스크린샷") : sourceApp)
            log("클립보드: 이미지 기록(\(img.w)×\(img.h), \(ClipboardLogic.byteString(entry.byteSize)))")
        case .link, .text:
            guard let text else { return }
            guard text.utf8.count <= 5 * 1024 * 1024 else { return }
            var rich = ClipboardRichPayload()
            if kind == .text {
                rich.html = pb.data(forType: .html)
                rich.rtf = pb.data(forType: .rtf)
                rich.markdown = pb.data(forType: ClipboardStore.markdownType)
            }
            let entry = store.addText(text, kind: kind, rich: rich, sourceBundle: sourceBundle, sourceApp: sourceApp)
            log("클립보드: \(kind.rawValue) 기록(\(ClipboardLogic.byteString(entry.byteSize)))")
        }
        sync()
    }

    /// 클립보드에서 PNG 데이터와 픽셀 해상도를 읽는다(PNG, TIFF, 일반 NSImage 순으로 시도, 50MB 초과 제외)
    static func readImage(from pb: NSPasteboard) -> (png: Data, w: Int, h: Int)? {
        if let png = pb.data(forType: .png), png.count <= 50 * 1024 * 1024,
           let rep = NSBitmapImageRep(data: png), rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            return (png, rep.pixelsWide, rep.pixelsHigh)
        }
        if let tiff = pb.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiff), rep.pixelsWide > 0, rep.pixelsHigh > 0,
           let png = rep.representation(using: .png, properties: [:]), png.count <= 50 * 1024 * 1024 {
            return (png, rep.pixelsWide, rep.pixelsHigh)
        }
        if let img = NSImage(pasteboard: pb) {
            return pngFromImage(img)
        }
        return nil
    }

    static func pngFromImage(_ img: NSImage) -> (png: Data, w: Int, h: Int)? {
        if let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let rep = NSBitmapImageRep(cgImage: cg)
            if rep.pixelsWide > 0, rep.pixelsHigh > 0,
               let png = rep.representation(using: .png, properties: [:]), png.count <= 50 * 1024 * 1024 {
                return (png, rep.pixelsWide, rep.pixelsHigh)
            }
        }
        if let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff), rep.pixelsWide > 0, rep.pixelsHigh > 0,
           let png = rep.representation(using: .png, properties: [:]), png.count <= 50 * 1024 * 1024 {
            return (png, rep.pixelsWide, rep.pixelsHigh)
        }
        return nil
    }
}

// MARK: - macOS 기본 스크린샷(⇧⌘3, ⇧⌘4, ⇧⌘5) 자동 감지

/// 파일로 저장되는 macOS 기본 스크린샷도 찍자마자 클립보드 이미지에 넣는다.
/// 1) Spotlight 질의(kMDItemIsScreenCapture == 1): 저장 폴더를 어디로 바꿨든 감지
/// 2) 설정된 스크린샷 폴더 감시(DispatchSource): Spotlight 색인 전에도 즉시 감지
private final class ScreenshotWatcher {
    private let onCapture: (Data, Int, Int) -> Void
    private let startedAt = Date()
    private var query: NSMetadataQuery?
    private var observer: NSObjectProtocol?
    private var dirSource: DispatchSourceFileSystemObject?
    private var dirFD: Int32 = -1
    private var seenPaths = Set<String>()
    private var knownFiles = Set<String>()

    init(onCapture: @escaping (Data, Int, Int) -> Void) {
        self.onCapture = onCapture
    }

    func start() {
        startMetadataQuery()
        startDirectoryWatch()
    }

    func stop() {
        if let o = observer { NotificationCenter.default.removeObserver(o); observer = nil }
        query?.stop()
        query = nil
        dirSource?.cancel()
        dirSource = nil
        if dirFD >= 0 { close(dirFD); dirFD = -1 }
    }

    private func startMetadataQuery() {
        let q = NSMetadataQuery()
        q.predicate = NSPredicate(format: "kMDItemIsScreenCapture == 1 && kMDItemFSCreationDate >= %@", startedAt as NSDate)
        q.searchScopes = [NSMetadataQueryUserHomeScope]
        observer = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidUpdate, object: q, queue: .main) { [weak self] note in
            guard let self else { return }
            let added = (note.userInfo?[kMDQueryUpdateAddedItems as String] as? [NSMetadataItem]) ?? []
            let changed = (note.userInfo?[kMDQueryUpdateChangedItems as String] as? [NSMetadataItem]) ?? []
            for item in added + changed {
                if let path = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                    self.consider(path: path, trusted: true)
                }
            }
        }
        q.start()
        query = q
    }

    private func startDirectoryWatch() {
        let dir = Self.screenshotDirectory()
        if let names = try? FileManager.default.contentsOfDirectory(atPath: dir) {
            knownFiles = Set(names)
        }
        let fd = open(dir, O_EVTONLY)
        guard fd >= 0 else { return }
        dirFD = fd
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        src.setEventHandler { [weak self] in self?.scanDirectory(dir) }
        src.resume()
        dirSource = src
    }

    private func scanDirectory(_ dir: String) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return }
        let current = Set(names)
        let added = current.subtracting(knownFiles)
        knownFiles = current
        for name in added {
            // macOS가 쓰는 도중의 숨김 임시 파일(.스크린샷 …)은 건너뛴다
            guard !name.hasPrefix(".") else { continue }
            let path = (dir as NSString).appendingPathComponent(name)
            consider(path: path, trusted: false)
        }
    }

    private func consider(path: String, trusted: Bool) {
        if path == ClipboardFeature.sharedStore.lastSavedPath { return }
        let ext = (path as NSString).pathExtension.lowercased()
        guard ["png", "jpg", "jpeg", "heic", "tiff", "webp"].contains(ext) else { return }
        guard !seenPaths.contains(path) else { return }
        if !trusted, !Self.hasScreenCaptureXattr(path) { return }
        seenPaths.insert(path)
        // 파일 쓰기가 끝날 때까지 잠시 기다렸다가 읽는다
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, let data = FileManager.default.contents(atPath: path), data.count <= 50 * 1024 * 1024 else { return }
            let loaded: (png: Data, w: Int, h: Int)?
            if ext == "png", let rep = NSBitmapImageRep(data: data), rep.pixelsWide > 0, rep.pixelsHigh > 0 {
                loaded = (data, rep.pixelsWide, rep.pixelsHigh)
            } else if let img = NSImage(data: data) {
                loaded = ClipboardFeature.pngFromImage(img)
            } else {
                loaded = nil
            }
            guard let loaded else { return }
            DispatchQueue.main.async { self.onCapture(loaded.png, loaded.w, loaded.h) }
        }
    }

    static func screenshotDirectory() -> String {
        if let raw = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"), !raw.isEmpty {
            return (raw as NSString).expandingTildeInPath
        }
        return ("~/Desktop" as NSString).expandingTildeInPath
    }

    static func hasScreenCaptureXattr(_ path: String) -> Bool {
        getxattr(path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
    }
}
