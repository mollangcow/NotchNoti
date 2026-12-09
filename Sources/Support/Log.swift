// Log.swift: 로그 파일 쓰기와 로그용 도우미

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

// MARK: - 로그

final class Log {
    static let shared = Log()
    private let handle: FileHandle?
    let path: String
    private let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    init() {
        var p = ("~/Library/Logs/NotchNoti/notchnoti.log" as NSString).expandingTildeInPath
        if let i = args.firstIndex(of: "--log"), i + 1 < args.count { p = args[i + 1] }
        path = p
        try? FileManager.default.createDirectory(
            atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        // 로그 파일은 --log를 줄 때만 쓴다(개발용). 배포판에서는 알림 내용이 파일에 남지 않게 기본으로 끈다.
        if LaunchOptions.logToFile {
            FileManager.default.createFile(atPath: p, contents: nil)
            handle = FileHandle(forWritingAtPath: p)
        } else {
            handle = nil
        }
    }

    private let lock = NSLock()

    /// 여러 스레드(메인, 접근성 작업 스레드 등)에서 불러도 줄이 섞이지 않게 잠근다.
    func write(_ s: String) {
        lock.lock(); defer { lock.unlock() }
        let line = "[\(fmt.string(from: Date()))] \(s)\n"
        handle?.seekToEndOfFile()
        handle?.write(line.data(using: .utf8)!)
    }
}

func log(_ s: String) { Log.shared.write(s) }

/// 다른 Mac에서 알림이 안 뜰 때 원인을 찾도록 환경을 남긴다(알림 내용, 이름은 남기지 않는다):
/// 앱과 macOS 버전, 대상 앱이 깔린 이름, 시스템 설정의 앱별 알림 설정값(com.apple.ncprefs의 flags 원래 값).
/// flags 비트의 뜻은 공개돼 있지 않아 풀지 않고, 잘 되는 Mac의 값과 견주어 본다
/// (2026-12-06 이 Mac: 카카오톡 0x1080200e, 디스코드 0x92002006, 둘 다 노치에 잘 뜸).
func logEnvironment() {
    let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    log("환경: NotchNoti \(ver), macOS \(ProcessInfo.processInfo.operatingSystemVersionString), 언어 \(Locale.preferredLanguages.first ?? "?")")
    let prefs = NSDictionary(contentsOfFile: ("~/Library/Preferences/com.apple.ncprefs.plist" as NSString).expandingTildeInPath)
    let apps = prefs?["apps"] as? [[String: Any]] ?? []
    for t in targets where !t.bundleID.isEmpty {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: t.bundleID)
        let shown = url.map { $0.deletingPathExtension().lastPathComponent } ?? "설치 안 됨"   // 번역 안 함: 진단 로그
        let entry = apps.first { ($0["bundle-id"] as? String)?.lowercased() == t.bundleID.lowercased() }
        let flags = (entry?["flags"] as? NSNumber)?.intValue
        let preview = (entry?["content_visibility"] as? NSNumber).map { "\($0)" } ?? "-"
        log("환경: \(t.bundleID) 앱 이름 \(shown), 알림 설정 flags \(flags.map { String(format: "0x%x", $0) } ?? "기록 없음"), 미리보기 \(preview), 인식할 이름 \(t.names)")
    }
}


/// 로그에 알림 내용 대신 글자 수만 남긴다(보낸 사람, 본문 같은 개인 정보가 로그 파일에 남지 않게)
func lenOnly(_ s: String?) -> String {
    guard let s, !s.isEmpty else { return "-" }
    return "\(s.count)자"   // 번역 안 함: 로그용 글자 수
}
