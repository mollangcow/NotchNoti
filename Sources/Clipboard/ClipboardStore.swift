// ClipboardStore.swift: 클립보드 기록의 로컬 저장(JSON + files/), 중복 승격, 용량·개수 정리, NSPasteboard 복원.
// 모든 기록은 이 Mac 안(~/Library/Application Support/NotchNoti/clipboard/)에만 두고, 로그에는 내용을 남기지 않는다.

import Cocoa
import ImageIO
import UniformTypeIdentifiers

/// 서식 있는 텍스트(HTML, RTF, 마크다운) 원본 바이트 묶음
struct ClipboardRichPayload {
    var html: Data?
    var rtf: Data?
    var markdown: Data?

    var totalBytes: Int64 { Int64((html?.count ?? 0) + (rtf?.count ?? 0) + (markdown?.count ?? 0)) }
    var isEmpty: Bool { html == nil && rtf == nil && markdown == nil }
}

final class ClipboardStore {
    static let defaultDir = ("~/Library/Application Support/NotchNoti/clipboard" as NSString).expandingTildeInPath
    static let markdownType = NSPasteboard.PasteboardType("net.daringfireball.markdown")

    let dir: String
    private var filesDir: String { dir + "/files" }
    private var indexPath: String { dir + "/items.json" }
    private let fm = FileManager.default
    private let imageCache = NSCache<NSString, NSImage>()
    private let thumbCache = NSCache<NSString, NSImage>()
    private let thumbQueue = DispatchQueue(label: "local.notchnoti.clipthumb", qos: .userInitiated)

    private(set) var items: [ClipboardEntry] = []
    /// 최대 보관 개수(고정 항목은 제외)와 이미지 캐시 최대 용량(500MB)
    var maxItems: Int
    var maxImageBytes: Int64

    /// 앱 자신이 클립보드에 복원했을 때의 changeCount(다시 수집하는 무한 반복을 막는다)
    private(set) var lastWrittenChangeCount: Int?
    /// 저장 버튼으로 디스크에 쓴 직후의 파일 경로(ScreenshotWatcher가 중복 수집하지 않게 기억)
    private(set) var lastSavedPath: String? {
        get { savedLock.withLock { savedPath } }
        set { savedLock.withLock { savedPath = newValue } }
    }
    private let savedLock = NSLock()   // 스크롤 캡처는 다른 스레드에서 파일을 쓴다
    private var savedPath: String?

    init(directory: String = ClipboardStore.defaultDir, maxItems: Int = 100, maxImageBytes: Int64 = 500 * 1024 * 1024) {
        self.dir = directory
        self.maxItems = maxItems
        self.maxImageBytes = maxImageBytes
        imageCache.countLimit = 48
        thumbCache.countLimit = 120
        try? fm.createDirectory(atPath: filesDir, withIntermediateDirectories: true)
        load()
        prewarmThumbs()
    }

    private func load() {
        guard let d = fm.contents(atPath: indexPath),
              let decoded = try? JSONDecoder().decode([ClipboardEntry].self, from: d) else { return }
        items = decoded
    }

    private func save() {
        guard let d = try? JSONEncoder().encode(items) else { return }
        try? fm.createDirectory(atPath: filesDir, withIntermediateDirectories: true)
        fm.createFile(atPath: indexPath, contents: d)
    }

    // MARK: - 추가

    /// 새 텍스트/링크 항목을 넣는다. 같은 해시가 이미 있으면 맨 위로 올리고 시각만 갱신한다.
    @discardableResult
    func addText(_ text: String, kind: ClipboardKind, rich: ClipboardRichPayload = ClipboardRichPayload(),
                 sourceBundle: String? = nil, sourceApp: String? = nil, now: Date = Date()) -> ClipboardEntry {
        var hashInput = Data(kind.rawValue.utf8)
        hashInput.append(Data(text.utf8))
        if let h = rich.html { hashInput.append(h) }
        if let r = rich.rtf { hashInput.append(r) }
        let hash = ClipboardClassifier.sha256(hashInput)
        if let promoted = promoteExisting(hash: hash, now: now, sourceBundle: sourceBundle, sourceApp: sourceApp) { return promoted }

        let id = UUID()
        var richFiles: [String: String] = [:]
        if let h = rich.html { richFiles["html"] = writeFile(h, name: "\(id.uuidString).html") }
        if let r = rich.rtf { richFiles["rtf"] = writeFile(r, name: "\(id.uuidString).rtf") }
        if let m = rich.markdown { richFiles["md"] = writeFile(m, name: "\(id.uuidString).md") }
        let bytes = Int64(text.utf8.count) + rich.totalBytes

        let entry = ClipboardEntry(id: id, kind: kind, date: now, pinned: false, text: text,
                                   richFiles: richFiles.isEmpty ? nil : richFiles,
                                   byteSize: bytes, sourceBundle: sourceBundle, sourceApp: sourceApp, contentHash: hash)
        return insert(entry)
    }

    /// 새 이미지(PNG 데이터) 항목을 넣는다.
    @discardableResult
    func addImage(pngData: Data, width: Int, height: Int,
                  sourceBundle: String? = nil, sourceApp: String? = nil, now: Date = Date()) -> ClipboardEntry {
        let hash = ClipboardClassifier.sha256(pngData)
        if let promoted = promoteExisting(hash: hash, now: now, sourceBundle: sourceBundle, sourceApp: sourceApp) { return promoted }

        let id = UUID()
        let file = writeFile(pngData, name: "\(id.uuidString).png")
        let entry = ClipboardEntry(id: id, kind: .image, date: now, pinned: false,
                                   imageFile: file, imageWidth: width, imageHeight: height,
                                   byteSize: Int64(pngData.count), sourceBundle: sourceBundle, sourceApp: sourceApp, contentHash: hash)
        let saved = insert(entry)
        loadThumb(for: saved) { _ in }
        return saved
    }

    /// 새 파일 목록 항목을 넣는다.
    @discardableResult
    func addFiles(_ paths: [String], byteSize: Int64? = nil,
                  sourceBundle: String? = nil, sourceApp: String? = nil, now: Date = Date()) -> ClipboardEntry {
        let normalized = paths.map { ($0 as NSString).standardizingPath }
        let hash = ClipboardClassifier.sha256(Data(("file|" + normalized.joined(separator: "\n")).utf8))
        if let promoted = promoteExisting(hash: hash, now: now, sourceBundle: sourceBundle, sourceApp: sourceApp) { return promoted }

        let total = byteSize ?? Self.measureFileBytes(normalized)
        let entry = ClipboardEntry(id: UUID(), kind: .file, date: now, pinned: false,
                                   filePaths: normalized, byteSize: total,
                                   sourceBundle: sourceBundle, sourceApp: sourceApp, contentHash: hash)
        return insert(entry)
    }

    /// 앱을 켜며 이미 있던 클립보드를 읽는 동안 참: 기록에 있는 항목이면 새로 복사한 것이 아니므로 시각과 순서를 그대로 둔다
    var readingInitial = false

    private func promoteExisting(hash: String, now: Date, sourceBundle: String?, sourceApp: String?) -> ClipboardEntry? {
        guard let i = items.firstIndex(where: { $0.contentHash == hash }) else { return nil }
        if readingInitial { return items[i] }
        var e = items.remove(at: i)
        e.date = now
        if let b = sourceBundle, !b.isEmpty { e.sourceBundle = b }
        if let a = sourceApp, !a.isEmpty { e.sourceApp = a }
        items.insert(e, at: 0)
        save()
        return e
    }

    private func insert(_ entry: ClipboardEntry) -> ClipboardEntry {
        items.insert(entry, at: 0)
        trim()
        save()
        return entry
    }

    private func writeFile(_ data: Data, name: String) -> String {
        try? fm.createDirectory(atPath: filesDir, withIntermediateDirectories: true)
        let path = filesDir + "/" + name
        fm.createFile(atPath: path, contents: data)
        return name
    }

    private func deleteFiles(for entry: ClipboardEntry) {
        if let f = entry.imageFile {
            imageCache.removeObject(forKey: f as NSString)
            thumbCache.removeObject(forKey: f as NSString)
            try? fm.removeItem(atPath: filesDir + "/" + f)
        }
        entry.richFiles?.values.forEach { try? fm.removeItem(atPath: filesDir + "/" + $0) }
    }

    /// 최대 보관 개수(비고정 기준)와 이미지 총 용량 상한을 넘기면 오래된 비고정 항목부터 지운다.
    func trim() {
        var unpinnedCount = items.filter { !$0.pinned }.count
        while unpinnedCount > maxItems, let idx = items.lastIndex(where: { !$0.pinned }) {
            let removed = items.remove(at: idx)
            deleteFiles(for: removed)
            unpinnedCount -= 1
        }
        var imageBytes = items.filter { $0.kind == .image && !$0.pinned }.reduce(Int64(0)) { $0 + $1.byteSize }
        while imageBytes > maxImageBytes, let idx = items.lastIndex(where: { $0.kind == .image && !$0.pinned }) {
            let removed = items.remove(at: idx)
            deleteFiles(for: removed)
            imageBytes -= removed.byteSize
        }
    }

    // MARK: - 수정과 삭제

    func togglePin(id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].pinned.toggle()
        save()
    }

    func remove(id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        let removed = items.remove(at: i)
        deleteFiles(for: removed)
        save()
    }

    /// 탭별 지우기. pinOnly가 꺼져 있으면 고정 항목은 지키고 해당 종류의 일반 항목만 지운다.
    /// pinOnly가 켜져 있으면 해당 종류의 고정 항목을 지운다.
    func clear(kind: ClipboardKind?, pinOnly: Bool) {
        var kept: [ClipboardEntry] = []
        for item in items {
            let kindMatch = kind == nil || item.kind == kind
            let shouldRemove = kindMatch && (pinOnly ? item.pinned : !item.pinned)
            if shouldRemove { deleteFiles(for: item) } else { kept.append(item) }
        }
        guard kept.count != items.count else { return }
        items = kept
        save()
    }

    // MARK: - 파일 읽기, 드래그, 클립보드 복원

    func filePath(_ name: String) -> String { filesDir + "/" + name }

    func image(for entry: ClipboardEntry) -> NSImage? {
        guard let f = entry.imageFile else { return nil }
        if let cached = imageCache.object(forKey: f as NSString) { return cached }
        guard let img = NSImage(contentsOfFile: filePath(f)) else { return nil }
        imageCache.setObject(img, forKey: f as NSString)
        return img
    }

    /// 메모리에 이미 준비된 축소 썸네일만 즉시 반환한다(메인 스레드 디스크 읽기·디코딩 금지)
    func cachedThumb(for entry: ClipboardEntry) -> NSImage? {
        guard let f = entry.imageFile else { return nil }
        return thumbCache.object(forKey: f as NSString)
    }

    /// ImageIO 하드웨어 축소로 280px 썸네일을 백그라운드에서 만들어 캐시한다
    func loadThumb(for entry: ClipboardEntry, completion: @escaping (NSImage?) -> Void) {
        guard let f = entry.imageFile else { completion(nil); return }
        if let cached = thumbCache.object(forKey: f as NSString) { completion(cached); return }
        let url = URL(fileURLWithPath: filePath(f))
        thumbQueue.async { [weak self] in
            guard let self else { return }
            let img = Self.downsample(url: url, maxPixel: 280)
            if let img { self.thumbCache.setObject(img, forKey: f as NSString) }
            DispatchQueue.main.async { completion(img) }
        }
    }

    /// 최근 이미지 썸네일 최대 12장을 백그라운드에서 미리 준비해 패널을 열 때 바로 그리게 한다
    func prewarmThumbs() {
        let targets = items.filter { $0.kind == .image }.prefix(12)
        for entry in targets { loadThumb(for: entry) { _ in } }
    }

    private static func downsample(url: URL, maxPixel: Int) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    /// 이미지 항목을 macOS 스크린샷 저장 폴더(기본 데스크탑)에 PNG 파일로 저장한다.
    /// 폴더 쓰기가 막히면 저장 대화상자(NSSavePanel)로 이어진다.
    @discardableResult
    func saveImageToDisk(_ entry: ClipboardEntry) -> URL? {
        guard entry.kind == .image, let f = entry.imageFile else { return nil }
        let src = filePath(f)
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: src)) else { return nil }
        return writeToSaveFolder(data, date: entry.date) ?? askWhereToSave(data, date: entry.date)
    }

    /// PNG를 이미지 저장 위치에 쓴다. 같은 이름이 있으면 번호를 붙인다. 쓰지 못하면 nil
    func writeToSaveFolder(_ data: Data, date: Date) -> URL? {
        let fm = FileManager.default, dir = ScreenshotTargetSetting.saveDirectoryURL()
        let baseName = Self.saveFileName(for: date)
        var target = dir.appendingPathComponent(baseName + ".png")
        var n = 2
        while fm.fileExists(atPath: target.path) {
            target = dir.appendingPathComponent("\(baseName) \(n).png")
            n += 1
        }
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            lastSavedPath = target.path
            try data.write(to: target, options: .atomic)
            return target
        } catch { return nil }
    }

    /// 데스크탑 접근 권한이 없는 경우 등: 사용자가 직접 고를 수 있게 저장 창을 연다
    func askWhereToSave(_ data: Data, date: Date) -> URL? {
        let sp = NSSavePanel()
        sp.allowedContentTypes = [.png]
        sp.nameFieldStringValue = Self.saveFileName(for: date) + ".png"
        sp.directoryURL = ScreenshotTargetSetting.saveDirectoryURL()
        guard sp.runModal() == .OK, let chosen = sp.url else { return nil }
        lastSavedPath = chosen.path
        try? data.write(to: chosen, options: .atomic)
        return chosen
    }

    private static let saveDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yy.MM.dd_HH-mm-ss"
        return f
    }()

    private static func saveFileName(for date: Date) -> String {
        "Screenshot_\(saveDateFormatter.string(from: date))"
    }

    /// 다른 창으로 끌어다 놓을 파일 URL(이미지는 저장된 PNG 파일, 파일 항목은 첫 번째 존재하는 파일)
    func dragURL(for entry: ClipboardEntry) -> URL? {
        switch entry.kind {
        case .image:
            guard let f = entry.imageFile else { return nil }
            let p = filePath(f)
            return fm.fileExists(atPath: p) ? URL(fileURLWithPath: p) : nil
        case .file:
            guard let p = entry.filePaths?.first, fm.fileExists(atPath: p) else { return nil }
            return URL(fileURLWithPath: p)
        default:
            return nil
        }
    }

    /// 선택한 항목을 원본 서식과 함께 macOS 클립보드에 되돌려 놓는다.
    @discardableResult
    func copyToPasteboard(_ entry: ClipboardEntry, pasteboard: NSPasteboard = .general) -> Bool {
        pasteboard.clearContents()
        var wrote = false
        switch entry.kind {
        case .text, .link:
            let item = NSPasteboardItem()
            if let t = entry.text {
                item.setString(t, forType: .string)
                if entry.kind == .link { item.setString(t, forType: .URL) }
                wrote = true
            }
            if let htmlName = entry.richFiles?["html"], let d = fm.contents(atPath: filePath(htmlName)) {
                item.setData(d, forType: .html)
            }
            if let rtfName = entry.richFiles?["rtf"], let d = fm.contents(atPath: filePath(rtfName)) {
                item.setData(d, forType: .rtf)
            }
            if let mdName = entry.richFiles?["md"], let d = fm.contents(atPath: filePath(mdName)) {
                item.setData(d, forType: Self.markdownType)
            }
            if wrote { wrote = pasteboard.writeObjects([item]) }
        case .image:
            if let f = entry.imageFile, let data = fm.contents(atPath: filePath(f)) {
                let item = NSPasteboardItem()
                item.setData(data, forType: .png)
                if let img = NSImage(data: data), let tiff = img.tiffRepresentation {
                    item.setData(tiff, forType: .tiff)
                }
                wrote = pasteboard.writeObjects([item])
            }
        case .file:
            if let paths = entry.filePaths, !paths.isEmpty {
                let urls = paths.map { URL(fileURLWithPath: $0) as NSURL }
                wrote = pasteboard.writeObjects(urls)
            }
        }
        if wrote { lastWrittenChangeCount = pasteboard.changeCount }
        return wrote
    }

    /// 파일·폴더의 합산 크기(폴더는 한 단계 안의 파일만 가볍게 합산해 멈춤을 막는다)
    static func measureFileBytes(_ paths: [String]) -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        for p in paths {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: p, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                if let sub = try? fm.contentsOfDirectory(atPath: p) {
                    for s in sub.prefix(200) {
                        if let sz = (try? fm.attributesOfItem(atPath: p + "/" + s))?[.size] as? NSNumber {
                            total += sz.int64Value
                        }
                    }
                }
            } else if let sz = (try? fm.attributesOfItem(atPath: p))?[.size] as? NSNumber {
                total += sz.int64Value
            }
        }
        return total
    }
}
