// FocusWatcher.swift: 집중 모드 켜짐과 꺼짐 감시

import Cocoa
import CoreAudio
import AudioToolbox
import Accelerate
import Carbon
import ScriptingBridge

// MARK: - 집중 모드(방해금지)

/// 집중 모드(방해금지, 수면 등)가 켜지고 꺼지는 것을 알린다. 표시만 하고 켜고 끄지는 않는다.
/// macOS가 집중 모드 상태를 적어 두는 파일(~/Library/DoNotDisturb/DB)을 1초마다 수정 시각으로 확인해, 바뀌었을 때만 읽는다.
/// - Assertions.json: 지금 켜져 있는 집중 모드 기록(비어 있으면 꺼짐)
/// - ModeConfigurations.json: 모드별 이름과 아이콘(SF Symbol)
/// 전체 디스크 접근 권한이 필요하다(알림 기록을 읽느라 이미 켜 둔 권한).
final class FocusWatcher {
    var onChange: (HUDState) -> Void = { _ in }
    /// 켜짐·꺼짐이 바뀐 순간(시스템 집중 모드 HUD를 숨기는 데 쓴다)
    var onToggle: () -> Void = {}
    private var dirSource: DispatchSourceFileSystemObject?
    private let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/DoNotDisturb/DB")
    private var timer: Timer?
    private var lastMod: Date?
    private var lastOn: Bool?
    /// 지금 집중 모드(방해금지)가 켜져 있는지(모르면 false)
    var isOn: Bool { lastOn ?? false }
    private var loggedShape = false

    func start() {
        check(initial: true)
        // 폴더가 바뀌면(파일을 새로 써 넣으면) 바로 확인한다. 1초 확인은 놓쳤을 때를 위한 예비다.
        let fd = open(dir.path, O_EVTONLY)
        if fd >= 0 {
            let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .extend],
                                                                queue: .main)
            src.setEventHandler { [weak self] in self?.check(initial: false) }
            src.setCancelHandler { close(fd) }
            src.resume()
            dirSource = src
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.check(initial: false) }
    }

    private func check(initial: Bool) {
        let file = dir.appendingPathComponent("Assertions.json")
        guard let mod = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else {
            if initial { log("집중 모드: \(file.path)를 읽지 못했습니다(전체 디스크 접근 권한 확인)") }
            return
        }
        guard mod != lastMod else { return }
        lastMod = mod
        guard let (on, modeID) = readAssertions(file) else { return }
        let info = modeInfo(modeID)
        if initial {
            log("집중 모드: 감시 시작 (지금 \(on ? "켜짐" : "꺼짐")\(on ? ", 모드 \(modeID ?? "?")" : ""))")
        } else if on != lastOn {
            log("집중 모드: \(on ? "켜짐" : "꺼짐")\(on ? " (모드 \(modeID ?? "?"))" : "")")
            onToggle()
            if LaunchOptions.traceFocusHud {
                for d in [0.1, 0.5, 1.0] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + d) { Self.logOverlayWindows(d) }
                }
            }
            onChange(HUDState(kind: .focus, level: 0, focusOn: on, symbol: info ?? "moon.fill"))
        }
        lastOn = on
    }

    /// 켜져 있는지와 켜진 모드 식별자. 구조를 모르면 처음 한 번 키 구조만 로그에 남긴다(내용은 남기지 않는다).
    private func readAssertions(_ file: URL) -> (Bool, String?)? {
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if !loggedShape {
            loggedShape = true
            log("집중 모드: Assertions.json 구조 \(Self.keyShape(json))")
        }
        let first = (json["data"] as? [[String: Any]])?.first
        let records = first?["storeAssertionRecords"] as? [[String: Any]] ?? []
        let details = records.first?["assertionDetails"] as? [String: Any]
        let modeID = details?["assertionDetailsModeIdentifier"] as? String
        return (!records.isEmpty, modeID)
    }

    /// 모드의 SF Symbol 이름(ModeConfigurations.json)
    private func modeInfo(_ modeID: String?) -> String? {
        guard let modeID,
              let data = try? Data(contentsOf: dir.appendingPathComponent("ModeConfigurations.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let first = (json["data"] as? [[String: Any]])?.first,
              let configs = first["modeConfigurations"] as? [String: Any],
              let config = configs[modeID] as? [String: Any],
              let mode = config["mode"] as? [String: Any] else { return nil }
        return mode["symbolImageName"] as? String
    }

    /// 진단: 화면에 떠 있는 창 중 일반 창보다 위층(layer > 0)인 것의 앱 이름·층·위치·크기를 남긴다(창 제목은 남기지 않는다).
    static func logOverlayWindows(_ after: Double) {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return }
        let me = ProcessInfo.processInfo.processIdentifier
        let rows = list.compactMap { w -> String? in
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            let pid = w[kCGWindowOwnerPID as String] as? Int32 ?? 0
            guard layer > 0, pid != me else { return nil }
            let owner = w[kCGWindowOwnerName as String] as? String ?? "?"
            let b = w[kCGWindowBounds as String] as? [String: CGFloat] ?? [:]
            let alpha = w[kCGWindowAlpha as String] as? CGFloat ?? 1
            return "\(owner)(pid \(pid)) 층 \(layer) 위치 \(Int(b["X"] ?? 0)),\(Int(b["Y"] ?? 0)) 크기 \(Int(b["Width"] ?? 0))×\(Int(b["Height"] ?? 0)) 투명도 \(String(format: "%.2f", alpha))"   // 번역 안 함: 진단 로그
        }
        log("집중 모드 진단(\(after)초 뒤) 위층 창 \(rows.count)개: " + rows.joined(separator: " | "))
    }

    /// 키 이름과 값의 종류만(깊이 5, 배열은 첫 항목)
    private static func keyShape(_ v: Any, _ depth: Int = 0) -> String {
        switch v {
        case let d as [String: Any]:
            guard depth < 5 else { return "{…}" }
            return "{" + d.keys.sorted().map { "\($0): \(keyShape(d[$0]!, depth + 1))" }.joined(separator: ", ") + "}"
        case let a as [Any]: return a.isEmpty ? "[]" : "[\(keyShape(a[0], depth + 1)) ×\(a.count)]"
        case is String: return "문자열"   // 번역 안 함: 진단 로그
        case is NSNumber: return "숫자"   // 번역 안 함: 진단 로그
        default: return "\(type(of: v))"
        }
    }
}
