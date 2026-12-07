// NotchNoti: 카카오톡과 디스코드의 macOS 알림을 노치 위치의 창에 띄운다.
//
// 기본 방식(배너 읽기): 두 앱의 배너를 켜 둔 채 손쉬운 사용 API로 배너를 읽는다. 읽자마자 배너가 든
//   알림 센터 창을 화면 밖으로 옮겨 가리고 '닫기' 동작으로 끝낸다. 손쉬운 사용 권한이 필요하다.
// --db 방식(알림 기록): 두 앱의 배너를 끄고(알림 센터에는 남김), macOS 알림 센터 기록
//   (~/Library/Group Containers/group.com.apple.usernoted/db2/db)에 새로 들어오는 알림을 읽는다.
//   전체 디스크 접근 권한이 필요하다. macOS가 기록을 약 5초 늦게 써서 노치에도 그만큼 늦게 뜬다.
//
// 실행 옵션
//   --db                  알림 기록 방식으로 실행한다.
//   --trace-db            (알림 기록 방식) 기록 파일이 바뀐 시각을 로그에 남긴다.
//   --dismiss-method <방법> (배너 읽기 방식, 진단) 닫는 방법 하나만 시험한다. none, close, close-late, cancel, move-window
//   --target-bundle <ID>  테스트용 대상 앱을 번들 ID로 추가한다(알림 기록 방식). 예: com.apple.ScriptEditor2
//   --target <앱 이름>    테스트용 대상 앱을 배너의 앱 이름으로 추가한다(배너 읽기 방식).
//   --probe-db            알림 기록의 구조를 로그에 적고 끝낸다(내용은 적지 않음).
//   --demo                권한 없이 가짜 알림 두 개로 노치 화면만 확인한다.
//   --snap <폴더>         데모에서 인라인 모습과 마우스를 올려 펼친 모습을 PNG로 저장한다.
//   --no-dismiss          (배너 읽기 방식) 원래 배너를 숨기지 않는다(비교용).
//   --close-banner        (배너 읽기 방식) 원래 배너에 '닫기'도 보낸다. 빨리 사라지지만 알림 센터에서도 지워진다.
//   --log <경로>          로그 파일 위치. 기본값 ~/Library/Logs/NotchNoti/notchnoti.log

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

// MARK: - 설정

struct TargetApp {
    let names: [String]      // 배너 설명 맨 앞에 오는 앱 이름
    let bundleID: String
}

let args = CommandLine.arguments

/// 같은 옵션을 여러 번 줄 수 있다. 예: --target "스크립트 편집기"
func optionValues(_ name: String) -> [String] {
    args.indices.compactMap { i in args[i] == name && i + 1 < args.count ? args[i + 1] : nil }
}

/// 테스트용: --target <앱 이름>으로 대상 앱을 더 넣을 수 있다.
let targets = [
    TargetApp(names: ["카카오톡", "KakaoTalk"], bundleID: "com.kakao.KakaoTalkMac"),
    TargetApp(names: ["Discord", "디스코드"], bundleID: "com.hnc.Discord"),
] + optionValues("--target").map { TargetApp(names: [$0], bundleID: "") }
  // 확인용 --target-pair "<배너의 앱 이름>=<번들 ID>": 배너와 알림 기록 양쪽에서 알아보는 대상
  + optionValues("--target-pair").compactMap { v in
      let p = v.split(separator: "=", maxSplits: 1).map(String.init)
      return p.count == 2 ? TargetApp(names: [p[0]], bundleID: p[1]) : nil
  }
  + optionValues("--target-bundle").map { id in
      let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
          .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id
      return TargetApp(names: [name], bundleID: id)
  }

let axMode = !args.contains("--db")


/// 노치에 음악을 보여 줄 앱(번들 ID). 다른 앱(Chrome 영상 등)이 재생 중이면 음악 표시를 하지 않는다.
// 음악을 보여 줄 앱은 설정(음악 탭)에서 고른다: MusicSource(Settings.swift)

let ncBundleID = "com.apple.notificationcenterui"
let demoMode = args.contains("--demo")
let dismissOriginal = !args.contains("--no-dismiss")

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
        if args.contains("--log") {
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
        let shown = url.map { $0.deletingPathExtension().lastPathComponent } ?? "설치 안 됨"
        let entry = apps.first { ($0["bundle-id"] as? String)?.lowercased() == t.bundleID.lowercased() }
        let flags = (entry?["flags"] as? NSNumber)?.intValue
        let preview = (entry?["content_visibility"] as? NSNumber).map { "\($0)" } ?? "-"
        log("환경: \(t.bundleID) 앱 이름 \(shown), 알림 설정 flags \(flags.map { String(format: "0x%x", $0) } ?? "기록 없음"), 미리보기 \(preview), 인식할 이름 \(t.names)")
    }
}


/// 로그에 알림 내용 대신 글자 수만 남긴다(보낸 사람, 본문 같은 개인 정보가 로그 파일에 남지 않게)
func lenOnly(_ s: String?) -> String {
    guard let s, !s.isEmpty else { return "-" }
    return "\(s.count)자"
}

// MARK: - 알림 기록(DB) 진단

/// macOS가 알림 센터 기록을 두는 곳. 전체 디스크 접근 권한이 있어야 읽을 수 있다.
let usernotedDir = ("~/Library/Group Containers/group.com.apple.usernoted" as NSString).expandingTildeInPath

func isSQLite(_ path: String) -> Bool {
    guard let h = FileHandle(forReadingAtPath: path) else { return false }
    defer { try? h.close() }
    return h.readData(ofLength: 16) == "SQLite format 3\0".data(using: .ascii)
}

/// sqlite 질의 결과를 행마다 넘긴다. 실패하면 오류 문구를 돌려준다.
@discardableResult
func query(_ db: OpaquePointer?, _ sql: String, _ row: (OpaquePointer?) -> Void) -> String? {
    var st: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return String(cString: sqlite3_errmsg(db)) }
    defer { sqlite3_finalize(st) }
    while sqlite3_step(st) == SQLITE_ROW { row(st) }
    return nil
}

func colText(_ st: OpaquePointer?, _ i: Int32) -> String {
    sqlite3_column_text(st, i).map { String(cString: $0) } ?? "-"
}

func colData(_ st: OpaquePointer?, _ i: Int32) -> Data? {
    guard let p = sqlite3_column_blob(st, i) else { return nil }
    return Data(bytes: p, count: Int(sqlite3_column_bytes(st, i)))
}

/// 값의 종류만 적는다(알림 내용은 로그에 남기지 않는다).
func shape(_ v: Any, _ depth: Int = 0) -> String {
    switch v {
    case let d as [String: Any]:
        guard depth < 2 else { return "{…}" }
        return "{" + d.keys.sorted().map { "\($0): \(shape(d[$0]!, depth + 1))" }.joined(separator: ", ") + "}"
    case is [Any]: return "배열"
    case is String: return "문자열"
    case is Data: return "데이터"
    case is NSNumber: return "숫자"
    case is Date: return "날짜"
    default: return "\(type(of: v))"
    }
}

/// 첨부 구조 진단용: 깊이 4까지 키와 값의 종류를 적는다. 문자열은 파일 경로나 URL로 보이면 마지막 이름만,
/// 아니면 길이만 적는다(알림 내용은 남기지 않는다).
func detailShape(_ v: Any, _ depth: Int = 0) -> String {
    switch v {
    case let d as [String: Any]:
        guard depth < 4 else { return "{…}" }
        return "{" + d.keys.sorted().map { "\($0): \(detailShape(d[$0]!, depth + 1))" }.joined(separator: ", ") + "}"
    case let a as [Any]:
        guard depth < 4 else { return "[…]" }
        return "[" + a.prefix(3).map { detailShape($0, depth + 1) }.joined(separator: ", ") + (a.count > 3 ? ", …(\(a.count)개)" : "") + "]"
    case let s as String:
        if s.hasPrefix("/") || s.hasPrefix("file:") || s.hasPrefix("http") {
            return "경로(…/\((s as NSString).lastPathComponent))"
        }
        return "문자열(\(s.count)자)"
    case let d as Data: return "데이터(\(d.count)B)"
    case is NSNumber: return "숫자"
    case is Date: return "날짜"
    default: return "\(type(of: v))"
    }
}

/// --probe-discord: 최근 디스코드 기록의 uncc(데이터)·unct(문자열)를 살펴 프로필 사진이 어디 있는지 찾는다.
/// 클래스 이름, 키, 경로의 마지막 이름, 해시 앞 8자만 적고 알림 내용은 적지 않는다.
func probeDiscord() {
    var db: OpaquePointer?
    guard sqlite3_open_v2(usernotedDir + "/db2/db", &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
        log("기록 열기 실패"); return
    }
    defer { sqlite3_close(db) }
    var unctValues: [String] = []
    query(db, """
        SELECT r.rec_id, r.data FROM record r JOIN app a ON a.app_id = r.app_id
        WHERE lower(a.identifier) LIKE '%discord%' ORDER BY r.rec_id DESC LIMIT 2
        """) { st in
        guard let data = colData(st, 1),
              let p = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let req = p["req"] as? [String: Any] else { return }
        let id = colText(st, 0)
        if let unct = req["unct"] as? String {
            let isHex = unct.allSatisfy { $0.isHexDigit }
            log("기록 \(id) unct: \(unct.prefix(8))… (40자 16진수=\(isHex && unct.count == 40))")
            unctValues.append(unct)
        }
        for key in ["uncc", "usda"] {
            guard let d = req[key] as? Data else { continue }
            guard let arch = try? PropertyListSerialization.propertyList(from: d, format: nil) else {
                log("기록 \(id) \(key): plist 아님(\(d.count)B), 앞 8바이트 \(d.prefix(8).map { String(format: "%02x", $0) }.joined())")
                continue
            }
            if let dict = arch as? [String: Any], let objs = dict["$objects"] as? [Any] {
                // NSKeyedArchiver 형식: 클래스 이름과 키, 경로만 적는다
                var classes: [String] = []
                var keys = Set<String>()
                var paths: [String] = []
                var dataSizes: [Int] = []
                for o in objs {
                    if let od = o as? [String: Any] {
                        if let cn = od["$classname"] as? String { classes.append(cn) }
                        od.keys.forEach { keys.insert($0) }
                    } else if let s = o as? String,
                              s.hasPrefix("/") || s.hasPrefix("file:") || s.hasPrefix("http") {
                        paths.append((s as NSString).lastPathComponent)
                    } else if let od = o as? Data {
                        dataSizes.append(od.count)
                    }
                }
                log("기록 \(id) \(key): 클래스=\(classes) 키=\(keys.sorted()) 경로=\(paths) 데이터 크기=\(dataSizes)")
                // 보낸 사람(_UNNotificationContact)의 imageName, 그리고 URL들이 가리키는 값
                func uid(_ v: Any?) -> Int? {
                    guard let v else { return nil }
                    let s = String(describing: v)
                    guard let r = s.range(of: #"value = (\d+)"#, options: .regularExpression) else { return nil }
                    return Int(s[r].split(separator: " ").last ?? "")
                }
                func resolve(_ v: Any?) -> Any? { uid(v).flatMap { $0 < objs.count ? objs[$0] : nil } }
                func describeURL(_ v: Any?) -> String {
                    guard let u = resolve(v) as? [String: Any], let rel = resolve(u["NS.relative"]) as? String else { return "-" }
                    let url = URL(string: rel)
                    return "\(url?.scheme ?? "?")://…/\(url?.lastPathComponent ?? "")"
                }
                for o in objs {
                    guard let od = o as? [String: Any] else { continue }
                    if let img = od["imageName"] {
                        let v = resolve(img)
                        let s = (v as? String).map { $0.hasPrefix("/") || $0.contains(".") ? "\"…/\(($0 as NSString).lastPathComponent)\"(\($0.count)자)" : "문자열(\($0.count)자)" }
                        log("  imageName: \(s ?? "\(v.map { "\(type(of: $0))" } ?? "없음")")")
                        if let full = v as? String, full.hasPrefix("/") {
                            log("  imageName 파일 존재=\(FileManager.default.fileExists(atPath: full)) 폴더=…/\(((full as NSString).deletingLastPathComponent as NSString).lastPathComponent)")
                        }
                    }
                    if od["contentURL"] != nil { log("  contentURL: \(describeURL(od["contentURL"]))") }
                    if od["associatedObjectUri"] != nil { log("  associatedObjectUri: \(describeURL(od["associatedObjectUri"]))") }
                    if let si = od["systemImage"] { log("  systemImage: \(String(describing: resolve(si) ?? si).prefix(40))") }
                }
            } else {
                log("기록 \(id) \(key): \(detailShape(arch))")
            }
        }
    }
    // 최근(--since-min 분, 기본 5분) 안에 바뀐 그림 파일을 캐시 폴더들에서 찾는다(프로필 사진 캐시 후보)
    let minutes = Double(optionValues("--since-min").first ?? "") ?? 5
    let cutoff = Date().addingTimeInterval(-minutes * 60)
    let tmpBase = (NSTemporaryDirectory() as NSString).deletingLastPathComponent
    for root in [tmpBase + "/C", tmpBase + "/T", tmpBase + "/0", NSHomeDirectory() + "/Library/Caches",
                 NSHomeDirectory() + "/Library/Group Containers/group.com.apple.UserNotifications"] {
        guard let e = FileManager.default.enumerator(atPath: root) else { continue }
        var hits: [String] = []
        var n = 0
        while let p = e.nextObject() as? String {
            n += 1
            if n > 60000 { break }
            if e.level > 7 { e.skipDescendants(); continue }
            guard let a = e.fileAttributes, (a[.type] as? FileAttributeType) == .typeRegular,
                  let m = a[.modificationDate] as? Date, m > cutoff else { continue }
            let size = a[.size] as? Int ?? 0
            let ext = (p as NSString).pathExtension.lowercased()
            let looksImage = ["png", "jpg", "jpeg", "heic", "gif", "webp", "tiff"].contains(ext)
                || p.lowercased().contains("image") || p.lowercased().contains("intent")
            if looksImage { hits.append("\(p) \(size)B") }
        }
        log("최근 그림 파일: \(root) (\(n)개 살펴봄) → \(hits.isEmpty ? "없음" : hits.prefix(15).joined(separator: ", "))")
    }
    // unct 해시 이름의 파일을 몇 군데에서 찾는다
    let home = NSHomeDirectory()
    var roots = [usernotedDir,
                 home + "/Library/Group Containers/group.com.apple.UserNotifications",
                 home + "/Library/Caches/com.apple.usernoted",
                 home + "/Library/Application Support/com.apple.usernoted"]
    let tmp = (NSTemporaryDirectory() as NSString).deletingLastPathComponent   // /var/folders/../T → ..
    roots.append(tmp + "/C")
    roots.append(tmp + "/0")
    let fm = FileManager.default
    for root in roots {
        guard let e = fm.enumerator(atPath: root) else { log("찾기: \(root) 열 수 없음"); continue }
        var found: [String] = []
        var count = 0
        while let p = e.nextObject() as? String {
            count += 1
            if count > 20000 { break }
            if e.level > 6 { e.skipDescendants(); continue }
            let name = (p as NSString).lastPathComponent
            if unctValues.contains(where: { name.contains($0) }) || name.lowercased().contains("discord") {
                let size = (try? fm.attributesOfItem(atPath: root + "/" + p))?[.size] as? Int ?? 0
                found.append("\(p.replacingOccurrences(of: unctValues.first ?? "@@", with: "(unct)")) \(size)B")
            }
        }
        log("찾기: \(root) (\(count)개 살펴봄) → \(found.isEmpty ? "없음" : found.joined(separator: ", "))")
    }
}

/// --probe-db: 알림 기록 폴더의 파일, 표 구조, 앱별 기록 수, 최근 기록의 항목 구조를 로그에 적는다.
func probeDB() {
    let fm = FileManager.default
    log("진단: \(usernotedDir) 목록")
    guard let e = fm.enumerator(atPath: usernotedDir) else {
        log("  목록을 읽지 못했습니다. 전체 디스크 접근 권한이 없을 수 있습니다.")
        return
    }
    var dbs: [String] = []
    while let p = e.nextObject() as? String {
        let full = usernotedDir + "/" + p
        let size = (try? fm.attributesOfItem(atPath: full))?[.size] as? Int ?? 0
        log("  \(p) \(size)B")
        if isSQLite(full) { dbs.append(full) }
        if e.level >= 3 { e.skipDescendants() }
    }
    if dbs.isEmpty {
        log("  SQLite 파일을 찾지 못했습니다. 목록이 비어 있으면 전체 디스크 접근 권한이 없는 것입니다.")
    }
    for path in dbs {
        log("SQLite 파일: \(path)")
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            log("  열기 실패: \(String(cString: sqlite3_errmsg(db)))"); continue
        }
        defer { sqlite3_close(db) }
        query(db, "SELECT name, sql FROM sqlite_master WHERE type='table'") { st in
            log("  표 \(colText(st, 0)): \(colText(st, 1))")
        }
        if let err = query(db, """
            SELECT a.identifier, COUNT(*) FROM record r JOIN app a ON a.app_id = r.app_id
            GROUP BY a.identifier ORDER BY 2 DESC LIMIT 15
            """, { st in log("  앱별 기록 수: \(colText(st, 0)) \(colText(st, 1))") }) {
            log("  앱별 기록 수 질의 실패: \(err)")
        }
        // 카카오톡·디스코드 기록의 제목 형태(글자는 가린다)
        query(db, """
            SELECT a.identifier, r.data FROM record r JOIN app a ON a.app_id = r.app_id
            WHERE a.identifier IN ('com.kakao.kakaotalkmac', 'com.hnc.discord') ORDER BY r.rec_id DESC LIMIT 4
            """) { st in
            let data = colData(st, 1)
            let plist = data.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) }
            guard let p = plist as? [String: Any], let req = p["req"] as? [String: Any] else {
                log("  형태 \(colText(st, 0)): req 없음. 구조=\(plist.map { shape($0) } ?? "plist 아님(\(data?.count ?? 0)B)")")
                return
            }
            func mask(_ s: Any?) -> String {
                guard let s = s as? String else { return "-" }
                return String(s.map { c -> Character in
                    if let u = c.unicodeScalars.first, (0xAC00...0xD7A3).contains(u.value) { return "가" }
                    if c.isLetter { return "a" }
                    if c.isNumber { return "0" }
                    return c
                })
            }
            log("  형태 \(colText(st, 0)): 제목=\(mask(req["titl"])) 부제목=\(mask(req["subt"])) 본문 \((req["body"] as? String)?.count ?? 0)자 req 항목=\(req.keys.sorted())")
            if let atta = req["atta"] { log("    첨부(atta) 구조: \(detailShape(atta))") }
        }
        // 디스코드 기록은 위 질의에서 빠진 적이 있어 따로 본다
        query(db, """
            SELECT a.identifier, r.rec_id, length(r.data), r.data FROM record r JOIN app a ON a.app_id = r.app_id
            WHERE lower(a.identifier) LIKE '%discord%' ORDER BY r.rec_id DESC LIMIT 2
            """) { st in
            let plist = colData(st, 3).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) }
            log("  디스코드 기록 \(colText(st, 1)) (\(colText(st, 0)), \(colText(st, 2))B): \(plist.map { detailShape($0) } ?? "plist 아님")")
        }
        if let err = query(db, """
            SELECT r.rec_id, a.identifier, r.data FROM record r JOIN app a ON a.app_id = r.app_id
            ORDER BY r.rec_id DESC LIMIT 3
            """, { st in
                let data = colData(st, 2)
                let plist = data.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) }
                log("  최근 기록 \(colText(st, 0)) \(colText(st, 1)): \(plist.map { shape($0) } ?? "plist 아님(\(data?.count ?? 0)B)")")
            }) {
            log("  최근 기록 질의 실패: \(err)")
        }
    }
}

// MARK: - AX 도우미

func attr(_ el: AXUIElement, _ name: String) -> AnyObject? {
    var v: AnyObject?
    guard AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success else { return nil }
    return v
}

func str(_ el: AXUIElement, _ name: String) -> String? {
    guard let v = attr(el, name) else { return nil }
    if let s = v as? String { return s.isEmpty ? nil : s }
    if let a = v as? NSAttributedString { return a.string.isEmpty ? nil : a.string }
    return nil
}

func children(_ el: AXUIElement) -> [AXUIElement] {
    (attr(el, kAXChildrenAttribute) as? [AXUIElement]) ?? []
}

func actionNames(_ el: AXUIElement) -> [String] {
    var names: CFArray?
    guard AXUIElementCopyActionNames(el, &names) == .success else { return [] }
    return (names as? [String]) ?? []
}

/// 사용자 지정 동작은 "Name:닫기\nTarget:..." 형태로 온다. 이름 부분만 꺼낸다.
func actionLabel(_ raw: String) -> String {
    guard raw.hasPrefix("Name:") else { return raw }
    return raw.split(separator: "\n").first.map { String($0.dropFirst(5)) } ?? raw
}

func parent(_ el: AXUIElement) -> AXUIElement? {
    guard let v = attr(el, kAXParentAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
}

/// 진단용: 요소 아래 트리의 역할, 식별자, 이름, 동작 목록을 로그에 적는다.
func dumpTree(_ el: AXUIElement, _ depth: Int = 0, maxDepth: Int = 7) {
    guard depth <= maxDepth else { return }
    let role = str(el, kAXRoleAttribute) ?? "-"
    let sub = str(el, kAXSubroleAttribute) ?? ""
    let id = str(el, kAXIdentifierAttribute) ?? ""
    let desc = clean(str(el, kAXDescriptionAttribute) ?? "").prefix(40)
    let title = clean(str(el, kAXTitleAttribute) ?? "").prefix(40)
    let acts = actionNames(el).map(actionLabel)
    log(String(repeating: "  ", count: depth)
        + "\(role) \(sub) id=\(id) desc=\(desc) title=\(title) 동작=\(acts)")
    for c in children(el) { dumpTree(c, depth + 1, maxDepth: maxDepth) }
}

/// 배너 주변(배너와 그 부모 아래)에서 '닫기' 버튼을 찾는다.
func findCloseButton(near banner: AXUIElement) -> AXUIElement? {
    let names: Set<String> = ["닫기", "Close", "지우기", "Clear"]
    func search(_ el: AXUIElement, _ depth: Int) -> AXUIElement? {
        guard depth < 8 else { return nil }
        if str(el, kAXRoleAttribute) == kAXButtonRole as String {
            let label = clean(str(el, kAXDescriptionAttribute) ?? str(el, kAXTitleAttribute) ?? "")
            if names.contains(label) { return el }
        }
        for c in children(el) { if let b = search(c, depth + 1) { return b } }
        return nil
    }
    return search(banner, 0) ?? parent(banner).flatMap { search($0, 0) }
}

func frame(_ el: AXUIElement) -> CGRect? {
    guard let pv = attr(el, kAXPositionAttribute), let sv = attr(el, kAXSizeAttribute) else { return nil }
    var p = CGPoint.zero, s = CGSize.zero
    AXValueGetValue(pv as! AXValue, .cgPoint, &p)
    AXValueGetValue(sv as! AXValue, .cgSize, &s)
    return CGRect(origin: p, size: s)
}

/// 앱 이름과 사람 이름 앞뒤에 붙는 보이지 않는 방향 표시 문자(U+2068, U+2069 등)를 지운다.
func clean(_ s: String) -> String {
    let invisible: Set<Unicode.Scalar> = ["\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}",
                                          "\u{200E}", "\u{200F}", "\u{202A}", "\u{202B}",
                                          "\u{202C}", "\u{202D}", "\u{202E}"]
    let scalars = s.unicodeScalars.filter { !invisible.contains($0) }
    return String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
}

// MARK: - 알림 내용

struct NotiItem: Identifiable {
    /// 목록에서 같은 알림을 같은 줄로 알아보기 위한 식별자. 알림 기록에서 읽은 알림은 "rec-기록번호"로 고정되고,
    /// 방금 받은(아직 기록에 없는) 알림은 임의 값이다. 매번 새 값을 붙이면 다시 읽을 때마다 모든 줄이 새로 생긴 줄로
    /// 처리되어 깜빡이고 호버 상태가 풀린다.
    var id = UUID().uuidString
    let appName: String
    let bundleID: String
    let title: String
    let subtitle: String?
    let body: String
    let icon: NSImage
    /// 보낸 사람 프로필 사진(있으면 앱 아이콘 대신 원형으로 보이고, 앱 아이콘은 작은 배지가 된다)
    var avatar: NSImage? = nil
    /// 알림이 온 시각
    var date = Date()
}

/// 앱 아이콘. 디스크에서 불러오는 데 시간이 걸려서(화면을 그릴 때마다 부르면 애니메이션이 끊긴다) 한 번 불러오면 기억해 둔다.
private let appIconCache = NSCache<NSString, NSImage>()
func appIcon(_ bundleID: String) -> NSImage {
    if let cached = appIconCache.object(forKey: bundleID as NSString) { return cached }
    let icon: NSImage
    if !bundleID.isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
        icon = NSWorkspace.shared.icon(forFile: url.path)
    } else {
        icon = NSImage(systemSymbolName: "bell.fill", accessibilityDescription: nil) ?? NSImage()
    }
    appIconCache.setObject(icon, forKey: bundleID as NSString)
    return icon
}

/// 배너 요소에서 앱 이름, 제목, 부제목, 본문을 읽는다. 대상 앱이 아니면 nil.
/// 배너 설명의 맨 앞이 대상 앱 이름인지. 이름 뒤에는 띄어쓰기가 오는 게 보통이지만(2026-12-06 이 Mac),
/// macOS 버전이나 언어에 따라 쉼표, 쌍점, 줄바꿈이 올 수 있어 글자가 아닌 문자면 모두 받는다.
func matchTarget(_ desc: String) -> (TargetApp, String)? {
    for t in targets {
        for name in t.names where desc.hasPrefix(name) {
            let rest = desc.dropFirst(name.count)
            guard let c = rest.first else { return (t, name) }
            if !(c.isLetter || c.isNumber) { return (t, name) }
        }
    }
    return nil
}

/// 대상이 아닌 배너의 모양(내용은 빼고 길이와 구분 문자 종류만). 다른 Mac에서 카카오톡 배너를 못 알아볼 때 원인을 찾는 데 쓴다.
func bannerShape(_ raw: String?) -> String {
    let desc = clean(raw ?? "")
    guard !desc.isEmpty else { return "설명 없음" }
    let seps: [(Character, String)] = [(" ", "띄어쓰기"), (",", "쉼표"), (":", "쌍점"), ("\n", "줄바꿈"), ("·", "가운뎃점")]
    let first = desc.firstIndex { c in seps.contains { $0.0 == c } }
    let head = first.map { desc.distance(from: desc.startIndex, to: $0) } ?? desc.count
    let kind = first.flatMap { i in seps.first { $0.0 == desc[i] }?.1 } ?? "없음"
    let lower = desc.lowercased()
    let kakao = lower.contains("카카오") || lower.contains("kakao")
    return "설명 \(desc.count)자, 앞 낱말 \(head)자, 첫 구분 문자 \(kind), 카카오 낱말 \(kakao ? "있음" : "없음")"
}

func parseBanner(_ banner: AXUIElement) -> NotiItem? {
    let desc = clean(str(banner, kAXDescriptionAttribute) ?? "")
    guard let (target, name) = matchTarget(desc) else { return nil }

    var byID: [String: String] = [:]
    var ordered: [String] = []
    func walk(_ el: AXUIElement, _ depth: Int) {
        guard depth < 10 else { return }
        if str(el, kAXRoleAttribute) == kAXStaticTextRole as String, let v = str(el, kAXValueAttribute) {
            let text = clean(v)
            ordered.append(text)
            if let id = str(el, kAXIdentifierAttribute) { byID[id] = text }
        }
        for c in children(el) { walk(c, depth + 1) }
    }
    walk(banner, 0)

    let title = byID["title"] ?? ordered.first ?? name
    let subtitle = byID["subtitle"]
    let body = byID["body"] ?? (ordered.count > 1 ? ordered.last! : "")
    return NotiItem(appName: name, bundleID: target.bundleID, title: title,
                    subtitle: subtitle, body: body, icon: appIcon(target.bundleID))
}

func settable(_ el: AXUIElement, _ name: String) -> Bool {
    var b: DarwinBoolean = false
    return AXUIElementIsAttributeSettable(el, name as CFString, &b) == .success && b.boolValue
}

/// 요소에서 위로 올라가며 AXWindow를 찾는다.
func windowOf(_ el: AXUIElement) -> AXUIElement? {
    var cur: AXUIElement? = el
    for _ in 0..<10 {
        guard let c = cur else { return nil }
        if str(c, kAXRoleAttribute) == kAXWindowRole as String { return c }
        cur = parent(c)
    }
    return nil
}

func result(_ r: AXError) -> String { r == .success ? "성공" : "실패(\(r.rawValue))" }

/// 요소 아래에 남아 있는 알림 배너 수
func bannerCount(_ el: AXUIElement, _ depth: Int = 0) -> Int {
    guard depth < 12 else { return 0 }
    if str(el, kAXSubroleAttribute) == "AXNotificationCenterBanner" { return 1 }
    return children(el).reduce(0) { $0 + bannerCount($1, depth + 1) }
}

/// 화면 밖으로 옮겨 숨기기: 고정된 y(예전 -1000)가 아니라 실제 화면 배치로 판단한다.
/// 2026-12-06 고침: 외장 모니터가 내장 화면 위에 있으면 그 화면이 통째로 y −1440~0이라, 외장 모니터에 뜬
/// 시스템 집중 모드 창(과 알림 센터 창)을 "이미 숨긴 창"으로 보고 건너뛰었다.

/// 연결된 모든 화면(손쉬운 사용·CG 창 좌표: 주 화면 왼쪽 위 기준, 아래로 +). 어느 스레드에서 불러도 된다.
func axScreenRects() -> [CGRect] {
    var n: UInt32 = 0
    guard CGGetActiveDisplayList(0, nil, &n) == .success, n > 0 else { return [] }
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(n))
    guard CGGetActiveDisplayList(n, &ids, &n) == .success else { return [] }
    return ids.prefix(Int(n)).map { CGDisplayBounds($0) }
}

/// 창이 어느 화면에도 걸리지 않으면 숨긴 것(화면 밖으로 옮긴 것)으로 본다
/// screens: 점검(--selftest)에서 화면 배치를 흉내 낼 때만 넘긴다
func isOffscreen(_ f: CGRect, screens: [CGRect] = axScreenRects()) -> Bool { !screens.contains { $0.intersects(f) } }

/// 숨길 자리: 모든 화면보다 3000pt 더 위. 화면을 어떻게 배치했든 어느 화면에도 걸리지 않는다.
func offscreenOrigin(_ f: CGRect, screens: [CGRect] = axScreenRects()) -> CGPoint {
    let top = screens.map(\.minY).min() ?? 0
    return CGPoint(x: f.minX, y: top - f.height - 3000)
}

/// 창 윗변이 그 창이 걸친 화면의 윗변에서 몇 pt 아래에 있는지(어느 화면에도 없으면 nil)
func offsetBelowScreenTop(_ f: CGRect, screens: [CGRect] = axScreenRects()) -> CGFloat? {
    guard let s = screens.first(where: { $0.contains(CGPoint(x: f.midX, y: f.minY + 1)) }) else { return nil }
    return f.minY - s.minY
}

func setPosition(_ el: AXUIElement, _ p: CGPoint) -> AXError {
    var p = p
    return AXUIElementSetAttributeValue(el, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!)
}

/// 집중 모드를 켜고 끌 때 macOS가 메뉴 막대 아래(오른쪽 위)에 띄우는 HUD(MenuBarAgent 프로세스의 창)를 숨긴다.
/// 노치에 같은 내용을 띄우므로 중복을 없애려는 것이다.
///
/// 2026-12-06 확인: 층 101, 352×158(그림자 포함). 상태 파일이 바뀌고 0.1~0.5초 뒤 새 창으로 뜨고, 4~5초 뒤 사라지면서
/// 창도 없어진다(다시 쓰지 않음). 그래서 창을 화면 밖(위쪽 3000pt)으로 옮기기만 하고 되돌리지 않는다.
/// (예전엔 몇 초 뒤 되돌려서 아직 떠 있던 HUD가 다시 보였다.)
/// 가장 빨리 숨기려고 MenuBarAgent의 창 생성 알림(AXObserver)을 받아 그 자리에서 옮긴다. 놓칠 때를 위해
/// 집중 모드가 바뀐 뒤 1.5초 동안 0.025초마다 화면 창 목록도 확인한다.
/// 집중 모드가 바뀐 지 2초 안에 생긴 HUD 크기 창만 숨긴다(MenuBarAgent의 다른 창은 건드리지 않는다).
final class FocusHUDHider {
    private let lock = NSLock()
    private var _lastToggle = Date.distantPast
    private var lastToggle: Date {
        get { lock.lock(); defer { lock.unlock() }; return _lastToggle }
        set { lock.lock(); _lastToggle = newValue; lock.unlock() }
    }
    private var observer: AXObserver?
    private var observedPid: pid_t = 0
    private var searchUntil = Date.distantPast
    /// 창 생성 알림을 받는 전용 스레드의 런루프. 메인 스레드가 노치 애니메이션으로 바쁠 때 알림 처리가 밀려
    /// 시스템 HUD가 잠깐 보이는 일이 있어, UI와 상관없는 스레드에서 받는다.
    private var axRunLoop: CFRunLoop?

    init() {
        let ready = DispatchSemaphore(value: 0)
        let t = Thread { [weak self] in
            self?.axRunLoop = CFRunLoopGetCurrent()
            ready.signal()
            // 런루프가 바로 끝나지 않게 빈 포트를 하나 붙여 둔다
            RunLoop.current.add(NSMachPort(), forMode: .default)
            RunLoop.current.run()
        }
        t.name = "notchnoti.focushud"
        t.qualityOfService = .userInteractive
        t.start()
        ready.wait()
        observeMenuBarAgent()
    }

    /// 집중 모드가 바뀐 순간 부른다(메인 스레드)
    func toggled() {
        lastToggle = Date()
        observeMenuBarAgent()     // MenuBarAgent가 다시 시작됐으면 새로 감시한다
        searchUntil = Date().addingTimeInterval(1.5)
        axQueue.async { [weak self] in self?.search() }
    }

    func restore() {}   // 되돌리지 않는다(창은 저절로 없어진다)

    // MARK: 창 생성 알림

    private func observeMenuBarAgent() {
        guard let pid = Self.menuBarAgentPid() else {
            if observedPid == 0 { log("집중 모드 HUD: MenuBarAgent 프로세스를 찾지 못했습니다") }
            return
        }
        guard pid != observedPid else { return }
        var obs: AXObserver?
        let cb: AXObserverCallback = { _, element, _, refcon in
            guard let refcon else { return }
            Unmanaged<FocusHUDHider>.fromOpaque(refcon).takeUnretainedValue().created(element)
        }
        guard AXObserverCreate(pid, cb, &obs) == .success, let obs else {
            log("집중 모드 HUD: MenuBarAgent 창 생성 감시를 만들지 못했습니다")
            return
        }
        let app = AXUIElementCreateApplication(pid)
        let r = AXObserverAddNotification(obs, app, kAXWindowCreatedNotification as CFString,
                                          Unmanaged.passUnretained(self).toOpaque())
        CFRunLoopAddSource(axRunLoop ?? CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        if let rl = axRunLoop { CFRunLoopWakeUp(rl) }
        observer = obs
        observedPid = pid
        log("집중 모드 HUD: MenuBarAgent(pid \(pid)) 창 생성 감시 \(result(r))")
    }

    /// 새 창이 생기면(전용 스레드) HUD 크기면 바로 옮긴다. 시스템 HUD가 상태 파일보다 먼저 생길 수도 있어서
    /// 집중 모드 변화를 기다리지 않고 일단 숨기고, 1.5초 안에 집중 모드가 바뀌지 않았으면(다른 HUD) 원래 자리로 돌려놓는다.
    private func created(_ w: AXUIElement) {
        guard let f = frame(w), Self.looksLikeHUD(f) else { return }
        let at = Date()
        let r = setPosition(w, offscreenOrigin(f))
        log("집중 모드 HUD 숨기기(창 생성 즉시, 집중 모드 변화 \(String(format: "%.2f", at.timeIntervalSince(lastToggle)))초 뒤): \(result(r))")
        guard r == .success else { return }
        axQueue.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            let t = self.lastToggle
            let related = t > at.addingTimeInterval(-2) && t < at.addingTimeInterval(1.5)
            if !related, let now = frame(w), isOffscreen(now) {
                log("MenuBarAgent 창이 집중 모드와 상관없어 원래 자리로 돌려놓음: \(result(setPosition(w, f.origin)))")
            }
        }
    }

    // MARK: 예비: 화면 창 목록 확인

    private func search() {
        if let (pid, rect) = visibleHUD(), let w = axWindow(pid, rect), let f = frame(w) {
            log("집중 모드 HUD 숨기기(목록에서 찾음): \(result(setPosition(w, offscreenOrigin(f))))")
            return
        }
        guard Date() < searchUntil else { return }
        axQueue.asyncAfter(deadline: .now() + 0.025) { [weak self] in self?.search() }
    }

    private static func looksLikeHUD(_ f: CGRect) -> Bool {
        // HUD 크기이고, 어느 화면이든 그 화면 위쪽 300pt 안에 떠 있는 창(외장 모니터에 뜬 것도)
        guard (150...500).contains(f.width), (40...240).contains(f.height), let below = offsetBelowScreenTop(f) else { return false }
        return below < 300
    }

    /// MenuBarAgent 프로세스 번호(실행 파일 경로로 찾는다. 실행 중인 앱 목록에는 나오지 않았다)
    private static func menuBarAgentPid() -> pid_t? {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return nil }
        var pids = [pid_t](repeating: 0, count: Int(n) + 32)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var buf = [CChar](repeating: 0, count: 4096)
        for pid in pids.prefix(Int(max(count, 0))) where pid > 0 {
            if proc_pidpath(pid, &buf, UInt32(buf.count)) > 0, String(cString: buf).hasSuffix("/MenuBarAgent") { return pid }
        }
        return nil
    }

    /// 화면에 떠 있는 MenuBarAgent의 HUD 크기 창(CG 창 목록, 숨긴 것 제외)
    private func visibleHUD() -> (pid_t, CGRect)? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return nil }
        for w in list {
            guard (w[kCGWindowOwnerName as String] as? String) == "MenuBarAgent",
                  (w[kCGWindowLayer as String] as? Int ?? 0) >= 100,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
            if (200...500).contains(r.width), (60...240).contains(r.height), !isOffscreen(r) { return (pid, r) }
        }
        return nil
    }

    /// CG 창과 같은 손쉬운 사용 창(CG 크기에는 그림자가 들어 있어 AX 창이 그 안에 들어가면 같은 창으로 본다)
    private func axWindow(_ pid: pid_t, _ rect: CGRect) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        let wins = (attr(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        return wins.first { w in
            guard let f = frame(w) else { return false }
            return rect.insetBy(dx: -4, dy: -4).contains(f) && f.width > 100
        }
    }
}

/// 원래 배너를 화면에서 치운다.
/// 배너가 들어 있는 알림 센터 창을 화면 밖(위쪽 3000pt)으로 옮겨 바로 안 보이게 하고, 배너는 저절로
/// 사라지게(약 5.6초) 둔다. 그래야 알림이 알림 센터 목록과 기록(첨부된 프로필 사진 포함)에 남는다.
/// 배너가 사라진 뒤 창이 남아 있고 그 안에 다른 배너가 없으면 창을 원래 자리로 되돌린다.
/// --close-banner를 주면 예전처럼 '닫기' 동작도 보낸다(약 1.6초 만에 사라지지만 알림 센터에서도 지워진다).
/// 2026-12-05 실험: 창을 옮기면 배너가 화면에 보이지 않았다(사용자 확인). 취소 동작, 배너 자체 옮기기는 효과 없음.
/// 대상 배너 때문에 화면 밖으로 옮긴 알림 센터 창과 원래 자리(axQueue에서만 다룬다)
var hiddenBannerWindows: [(win: AXUIElement, home: CGPoint)] = []

/// 대상이 아닌 앱의 배너가 우리가 숨겨 둔 알림 센터 창에 들어오면, 그 배너가 보이도록 창을 원래 자리로 되돌린다
/// (2026-12-08: 카카오톡·디스코드 배너를 숨긴 뒤 약 5초 안에 다른 앱 알림이 같은 창에 오면 함께 가려져 아무 데도 안 보였다).
/// 그 창에 아직 남아 있는 대상 배너도 잠깐 함께 보이지만, 다른 앱 알림을 놓치는 것보다 낫다.
func revealHiddenWindow(of banner: AXUIElement) {
    guard let win = windowOf(banner), let f = frame(win), isOffscreen(f),
          let i = hiddenBannerWindows.firstIndex(where: { CFEqual($0.win, win) }) else { return }
    let home = hiddenBannerWindows.remove(at: i).home
    log("대상이 아닌 앱의 배너가 숨긴 알림 센터 창에 와서 창을 되돌림: \(result(setPosition(win, home)))")
}

func dismissBanner(_ banner: AXUIElement) {
    let win = windowOf(banner)
    var home: CGPoint?
    if let win, let f = frame(win) {
        if !isOffscreen(f) {
            home = f.origin
            hiddenBannerWindows.removeAll { CFEqual($0.win, win) }
            hiddenBannerWindows.append((win, f.origin))
            log("알림 센터 창 숨기기: \(result(setPosition(win, offscreenOrigin(f))))")
        } else {
            log("알림 센터 창은 이미 숨겨져 있음")
        }
    } else {
        log("배너가 든 창을 찾지 못해 숨기지 못했습니다")
    }
    if args.contains("--close-banner") {
        if let raw = actionNames(banner).first(where: { ["닫기", "Close"].contains(actionLabel($0)) }) {
            log("원래 배너 닫기: \(result(AXUIElementPerformAction(banner, raw as CFString)))")
        } else {
            log("원래 배너에서 '닫기' 동작을 찾지 못했습니다. 동작 목록: \(actionNames(banner).map(actionLabel))")
        }
    }
    watchUntilGone(banner, since: Date()) {
        // 창이 배너와 함께 없어졌으면 할 일이 없다(숨긴 창 목록에서만 뺀다).
        if let win, str(win, kAXRoleAttribute) == nil { hiddenBannerWindows.removeAll { CFEqual($0.win, win) } }
        guard let win, str(win, kAXRoleAttribute) != nil else { return }
        let remaining = bannerCount(win)
        if remaining > 0 {
            log("창에 배너 \(remaining)개가 남아 있어 아직 되돌리지 않음")
            return
        }
        let target = home ?? CGPoint(x: 0, y: 0)
        hiddenBannerWindows.removeAll { CFEqual($0.win, win) }
        log("알림 센터 창 되돌리기: \(result(setPosition(win, target)))")
    }
}

/// 진단용(--dismiss-method): 닫는 방법 하나만 써 보고, 배너가 사라지기까지 걸린 시간을 0.1초 단위로 잰다.
///   none: 아무것도 안 함(기준)  close: '닫기' 동작 즉시  close-late: 배너가 다 들어온 뒤(1.5초) '닫기' 동작
///   cancel: 취소 동작  move-window: 알림 센터 창을 화면 밖으로 옮겼다가 배너가 사라지면 되돌린다
func trialDismiss(_ banner: AXUIElement, _ method: String) {
    let start = Date()
    func closeAction() {
        guard let raw = actionNames(banner).first(where: { actionLabel($0) == "닫기" || actionLabel($0) == "Close" }) else {
            log("시험[\(method)]: '닫기' 동작 없음"); return
        }
        log("시험[\(method)]: '닫기' 동작 \(result(AXUIElementPerformAction(banner, raw as CFString)))")
    }
    var restore: (() -> Void)?
    switch method {
    case "none":
        log("시험[none]: 아무것도 하지 않음")
    case "close":
        closeAction()
    case "close-late":
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { closeAction() }
    case "cancel":
        log("시험[cancel]: 취소 동작 \(result(AXUIElementPerformAction(banner, kAXCancelAction as CFString)))")
    case "move-window":
        guard let win = windowOf(banner), let orig = frame(win) else { log("시험[move-window]: 창 없음"); return }
        func move(_ x: CGFloat, _ y: CGFloat) -> AXError {
            var p = CGPoint(x: x, y: y)
            return AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!)
        }
        let r = move(offscreenOrigin(orig).x, offscreenOrigin(orig).y)
        log("시험[move-window]: 창 옮기기 \(result(r)) 옮긴 뒤 창 위치 \(frame(win).map { "\($0)" } ?? "-")")
        restore = {
            let r2 = move(orig.minX, orig.minY)
            log("시험[move-window]: 창 되돌리기 \(result(r2)) 창 위치 \(frame(win).map { "\($0)" } ?? "-")")
        }
    default:
        log("시험: 모르는 방법 \(method)")
    }
    func poll() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            var v: AnyObject?
            let t = Date().timeIntervalSince(start)
            if AXUIElementCopyAttributeValue(banner, kAXRoleAttribute as CFString, &v) == .invalidUIElement {
                log(String(format: "시험[\(method)]: 배너가 감지 후 %.1f초 만에 사라짐", t))
                restore?()
            } else if t > 15 {
                log("시험[\(method)]: 15초 넘게 남아 있음: 위치 \(frame(banner).map { "\($0)" } ?? "-")")
                restore?()
            } else {
                poll()
            }
        }
    }
    poll()
}

/// 배너가 실제로 사라지는 데 얼마나 걸리는지 0.1초마다 확인해 로그에 남긴다(최대 15초).
/// 배너가 사라지거나 15초가 지나면 then을 부른다(axQueue에서 확인한다).
func watchUntilGone(_ banner: AXUIElement, since start: Date, then: (() -> Void)? = nil) {
    axQueue.asyncAfter(deadline: .now() + 0.1) {
        var v: AnyObject?
        let elapsed = String(format: "%.1f", Date().timeIntervalSince(start))
        if AXUIElementCopyAttributeValue(banner, kAXRoleAttribute as CFString, &v) == .invalidUIElement {
            log("원래 배너가 \(elapsed)초 만에 사라짐")
            then?()
        } else if Date().timeIntervalSince(start) > 15 {
            log("원래 배너가 15초 넘게 남아 있음: 위치 \(frame(banner).map { "\($0)" } ?? "-")")
            then?()
        } else {
            watchUntilGone(banner, since: start, then: then)
        }
    }
}

// MARK: - 배너 감시

/// 알림 센터에 묻는 접근성 작업(배너 감시, 숨기기, 사라짐 확인)을 도는 스레드.
/// 다른 프로세스에 묻는 작업이라 가끔 오래 걸리는데, 메인 스레드에서 돌면 그동안 노치 애니메이션 프레임이 빠져 끊겨 보인다.
let axQueue = DispatchQueue(label: "notchnoti.ax", qos: .userInitiated)

final class BannerWatcher {
    var onBanner: (NotiItem, AXUIElement) -> Void = { _, _ in }
    /// 알림 센터에 붙었는지(손쉬운 사용 권한이 있고 알림 센터 프로세스를 찾음)
    private(set) var attached = false
    private var pid: pid_t = 0
    private var app: AXUIElement?
    private var observer: AXObserver?
    private var timer: DispatchSourceTimer?
    private var seen = Set<String>()
    /// 사용자가 연 알림 센터 목록의 항목인지. 2026-12-06 macOS 27 확인:
    /// - 새로 온 배너: 스크롤 영역 바로 아래에 배너 하나만 있다.
    /// - 알림 센터 목록: 배너들이 id=AXNotificationListItems 묶음 안에 있고, 위젯 묶음(AXOpaqueProviderGrid)과
    ///   위젯 편집 버튼(id=widget-editor-button)이 함께 생긴다.
    /// (알림 기록 DB로 이미 받은 알림인지 보려 했지만, 읽기 전용으로 열면 최근 기록이 든 임시 파일을 못 읽어 쓸 수 없었다)
    private func isListItem(_ banner: AXUIElement, in win: AXUIElement) -> Bool {
        if let parent = attr(banner, kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID(),
           str(parent as! AXUIElement, kAXIdentifierAttribute) == "AXNotificationListItems" { return true }
        func panelParts(_ el: AXUIElement, _ d: Int) -> Bool {
            guard d < 6 else { return false }
            if str(el, kAXIdentifierAttribute) == "widget-editor-button" || str(el, kAXIdentifierAttribute) == "AXNotificationListItems"
                || str(el, kAXSubroleAttribute) == "AXOpaqueProviderGrid" { return true }
            return children(el).contains { panelParts($0, d + 1) }
        }
        return panelParts(win, 0)
    }

    /// 진단: 지금 보이는 배너마다 알림 센터 목록 항목으로 판별되는지 남긴다
    func debugListCheck() {
        guard let appEl = app else { return }
        for w in windows(appEl) {
            var bs: [AXUIElement] = []
            findBanners(w, 0, into: &bs)
            log("진단: 배너 \(bs.count)개, 목록 항목 판별 \(bs.map { isListItem($0, in: w) })")
        }
    }

    /// 진단(--trace-nc): 알림 센터 창의 구조를 역할, 하위 역할, 식별자, 크기, 자식 수로만 남긴다(글자 내용은 남기지 않는다).
    func dumpWindows(_ why: String) {
        guard let appEl = app else { return }
        var lines: [String] = []
        func walk(_ el: AXUIElement, _ depth: Int) {
            guard depth < 9, lines.count < 400 else { return }
            let kids = children(el)
            let role = str(el, kAXRoleAttribute) ?? "?"
            let sub = str(el, kAXSubroleAttribute).map { "/\($0)" } ?? ""
            let ident = str(el, kAXIdentifierAttribute).map { " id=\($0)" } ?? ""
            let f = frame(el).map { " \(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" } ?? ""
            lines.append(String(repeating: "  ", count: depth) + role + sub + ident + f + " 자식\(kids.count)")
            for k in kids { walk(k, depth + 1) }
        }
        for w in windows(appEl) { walk(w, 0) }
        log("알림 센터 구조(\(why)):\n" + lines.joined(separator: "\n"))
    }

    /// 배너 감시는 axQueue에서 돈다. onBanner도 axQueue에서 불리므로 화면 갱신은 받는 쪽에서 메인으로 넘긴다.
    func start() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if AXIsProcessTrustedWithOptions(opts) {
            log("손쉬운 사용 권한: 허용됨")
            axQueue.async { self.attach() }
            return
        }
        log("손쉬운 사용 권한: 없음. 시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 NotchNoti를 켜 주세요.")
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] t in
            guard AXIsProcessTrusted() else { return }
            t.invalidate()
            log("손쉬운 사용 권한: 허용됨")
            axQueue.async { self?.attach() }
        }
    }

    /// axQueue에서 부른다.
    private func attach() {
        guard let nc = NSRunningApplication.runningApplications(withBundleIdentifier: ncBundleID).first else {
            log("알림 센터 프로세스를 찾지 못했습니다. 3초 뒤 다시 시도합니다.")
            axQueue.asyncAfter(deadline: .now() + 3) { self.attach() }
            return
        }
        pid = nc.processIdentifier
        let appEl = AXUIElementCreateApplication(pid)
        app = appEl
        log("알림 센터 연결: pid \(pid)")
        attached = true

        var obs: AXObserver?
        let cb: AXObserverCallback = { _, _, _, refcon in
            let watcher = Unmanaged<BannerWatcher>.fromOpaque(refcon!).takeUnretainedValue()
            axQueue.async { watcher.scan() }
        }
        if AXObserverCreate(pid, cb, &obs) == .success, let obs {
            observer = obs
            let refcon = Unmanaged.passUnretained(self).toOpaque()
            for n in [kAXWindowCreatedNotification, kAXCreatedNotification, kAXLayoutChangedNotification] {
                AXObserverAddNotification(obs, appEl, n as CFString, refcon)
            }
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        }
        // AX 알림이 빠지는 경우에 대비해 0.3초마다도 확인한다.
        timer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: axQueue)
        t.schedule(deadline: .now() + 0.3, repeating: 0.3)
        t.setEventHandler { [weak self] in self?.scan() }
        t.resume()
        timer = t
        scan(initial: true)
    }

    private func windows(_ appEl: AXUIElement) -> [AXUIElement] {
        var out = (attr(appEl, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        for c in children(appEl) where str(c, kAXRoleAttribute) == kAXWindowRole as String
            && !out.contains(where: { CFEqual($0, c) }) {
            out.append(c)
        }
        return out
    }

    /// id가 widgets-overlay-view인 요소의 하위 요소 수. 알림 센터 패널이 열리면 위젯이 들어올 것으로 본다.
    private func widgetChildren(_ el: AXUIElement, _ depth: Int = 0) -> Int {
        guard depth < 8 else { return 0 }
        if str(el, kAXIdentifierAttribute) == "widgets-overlay-view" { return children(el).count }
        for c in children(el) {
            let n = widgetChildren(c, depth + 1)
            if n > 0 { return n }
        }
        return 0
    }

    private func findBanners(_ el: AXUIElement, _ depth: Int, into out: inout [AXUIElement]) {
        guard depth < 12 else { return }
        if str(el, kAXSubroleAttribute) == "AXNotificationCenterBanner" {
            out.append(el)
            return
        }
        for c in children(el) { findBanners(c, depth + 1, into: &out) }
    }

    /// initial이 true면 이미 떠 있는 배너는 처리하지 않고 기억만 한다.
    func scan(initial: Bool = false) {
        guard let appEl = app else { return }
        if NSRunningApplication(processIdentifier: pid) == nil {
            log("알림 센터 프로세스가 종료되었습니다. 다시 연결합니다.")
            app = nil; observer = nil; timer?.cancel(); timer = nil
            axQueue.asyncAfter(deadline: .now() + 1) { self.attach() }
            return
        }

        var current = Set<String>()
        for win in windows(appEl) {
            var banners: [AXUIElement] = []
            findBanners(win, 0, into: &banners)
            // 한 번에 처음 보는 배너가 둘 이상 생기면, 새 알림이 아니라 사용자가 알림 센터 목록을 연 것이다
            // (NotchNoti가 꺼져 있던 동안 쌓인 알림들). 이때 창을 옮기면 알림 센터가 바로 닫혀 버린다.
            let keys = banners.map { str($0, kAXIdentifierAttribute) ?? str($0, kAXDescriptionAttribute) ?? "" }
            let fresh = keys.filter { !seen.contains($0) }
            if !initial, fresh.count >= 2 {
                log("처음 보는 배너 \(fresh.count)개가 한꺼번에 생겨 알림 센터 목록으로 보고 건너뜁니다.")
                keys.forEach { current.insert($0); seen.insert($0) }
                continue
            }
            for b in banners {
                let key = str(b, kAXIdentifierAttribute) ?? str(b, kAXDescriptionAttribute) ?? ""
                current.insert(key)
                guard !seen.contains(key) else { continue }
                seen.insert(key)
                guard !initial else { continue }

                // 알림 센터 패널(지난 알림 목록)이 열린 경우는 건너뛴다.
                // macOS 27에서는 새 배너 창도 화면 전체 크기라서 창 크기로는 구별할 수 없다.
                // 그래서 위젯 영역에 내용이 있는가, 목록 묶음(AXNotificationListItems) 안의 항목인가로 판별한다
                // (처음 보는 배너가 한꺼번에 둘 이상이면 위에서 이미 건너뛴다).
                // 예전엔 배너 윗변이 화면 위쪽 300pt 안인지도 봤는데, PiP 영상이 오른쪽 위에 있으면 macOS가 배너를
                // PiP 아래로 내려 띄워 이 조건에 걸렸다. 그래서 배너를 숨기지도 아일랜드에 띄우지도 못했다
                // (2026-12-07 다른 Mac 제보). 위치는 진단 기록에만 남긴다.
                if args.contains("--trace-nc") { dumpWindows("새 배너") }
                let bFrame = frame(b)
                let widgetCount = widgetChildren(win)
                log("새 배너 진단: 배너 위치 \(bFrame.map { "\($0)" } ?? "-") 창 안 배너 \(banners.count)개 위젯 하위 요소 \(widgetCount)개")
                if let f = bFrame, let below = offsetBelowScreenTop(f), below > 300 {
                    log("새 배너 진단: 화면 위에서 \(Int(below))pt 아래에 뜸(PiP 등으로 내려온 배너)")
                }
                if widgetCount > 0 || isListItem(b, in: win) {
                    log("알림 센터 목록이 열린 상태의 항목이라 건너뜁니다(창을 옮기지 않음).")
                    continue
                }

                guard let item = parseBanner(b) else {
                    // 다른 앱 알림의 내용(설명 문자열에 앱 이름, 제목, 본문이 들어 있다)은 남기지 않는다
                    log("대상이 아닌 앱의 배너(\(bannerShape(str(b, kAXDescriptionAttribute))))")
                    revealHiddenWindow(of: b)
                    continue
                }
                log("대상 배너: 앱=\(item.appName) 제목 \(lenOnly(item.title)) 부제목 \(lenOnly(item.subtitle)) 본문 \(lenOnly(item.body))")
                onBanner(item, b)
            }
        }
        seen.formIntersection(current)
    }
}

// MARK: - 프로필 사진

/// 첨부 경로(pat)를 실제 파일 경로로 바꾼다. 절대 경로, file: URL, 첨부 폴더 기준 상대 경로를 모두 받는다.
func attachmentPath(_ pat: String) -> String {
    if pat.hasPrefix("file:") { return URL(string: pat)?.path ?? pat }
    if pat.hasPrefix("/") { return pat }
    return usernotedDir + "/attachments/" + (pat as NSString).lastPathComponent
}

/// 보낸 사람(앱 + 알림 제목)별 프로필 사진을 기억한다.
/// 카카오톡은 알림에 프로필 사진을 jpeg 첨부로 붙이고, macOS는 그것을 알림 기록 폴더의 attachments에 둔다.
/// 알림 기록은 약 5초 늦게 써지므로, 배너가 뜬 순간에는
///   1) 방금 생긴 첨부 파일이 있으면 그것을 쓰고  2) 없으면 이전 알림 기록에서 배워 둔 사진을 쓴다.
/// 배운 사진은 ~/Library/Application Support/NotchNoti/avatars에 복사해 둬서 알림 센터를 비워도 남는다.
final class AvatarStore {
    static let shared = AvatarStore()
    private let dir = ("~/Library/Application Support/NotchNoti/avatars" as NSString).expandingTildeInPath
    private var map: [String: String] = [:]   // "번들 ID 소문자|제목" → 복사해 둔 파일 이름
    private var mapPath: String { dir + "/map.json" }

    init() {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        if let d = FileManager.default.contents(atPath: mapPath),
           let m = try? JSONDecoder().decode([String: String].self, from: d) { map = m }
        // 첨부를 붙이지 않는 앱에 잘못 기억된 사진(예전 버그로 다른 앱 첨부를 배운 것)을 지운다
        let wrong = map.keys.filter { k in !Self.attachmentApps.contains(String(k.split(separator: "|").first ?? "")) }
        if !wrong.isEmpty {
            wrong.forEach { map.removeValue(forKey: $0) }
            if let d = try? JSONEncoder().encode(map) { FileManager.default.createFile(atPath: mapPath, contents: d) }
            log("프로필 사진: 첨부를 붙이지 않는 앱에 잘못 기억된 사진 \(wrong.count)개를 지움")
        }
    }

    private func key(_ bundle: String, _ title: String) -> String { bundle.lowercased() + "|" + title }

    /// 알림에 프로필 사진을 첨부로 붙이는 앱(소문자). 디스코드는 첨부가 없어서, 방금 생긴 첨부를 쓰면
    /// 직전에 온 다른 앱(카카오톡)의 사진을 가져다 쓰게 된다(2026-12-06 실제로 일어남).
    static let attachmentApps: Set<String> = ["com.kakao.kakaotalkmac"]
    private func usesAttachments(_ bundle: String) -> Bool { Self.attachmentApps.contains(bundle.lowercased()) }
    /// 이미 어떤 알림에 쓴 첨부 파일 이름(한 첨부를 두 알림에 쓰지 않게)
    private var usedAttachments = Set<String>()

    /// 첨부 파일을 복사해 두고 보낸 사람과 연결한다.
    func learn(bundle: String, title: String, from src: String) {
        let fm = FileManager.default
        let name = (src as NSString).lastPathComponent
        let dst = dir + "/" + name
        if !fm.fileExists(atPath: dst) { try? fm.copyItem(atPath: src, toPath: dst) }
        guard fm.fileExists(atPath: dst), NSImage(contentsOfFile: dst) != nil else { return }
        let k = key(bundle, title)
        guard map[k] != name else { return }
        map[k] = name
        if let d = try? JSONEncoder().encode(map) { fm.createFile(atPath: mapPath, contents: d) }
        log("프로필 사진 기억: \(bundle) (제목 \(title.count)자) → \(name.prefix(8))…")
    }

    func remembered(bundle: String, title: String) -> NSImage? {
        map[key(bundle, title)].flatMap { NSImage(contentsOfFile: dir + "/" + $0) }
    }

    /// 첨부 폴더에서 within초 안에 생긴 가장 새 파일(이미 다른 알림에 쓴 것은 빼고)
    func freshAttachment(within: TimeInterval) -> String? {
        let fm = FileManager.default
        let folder = usernotedDir + "/attachments"
        guard let names = try? fm.contentsOfDirectory(atPath: folder) else { return nil }
        let now = Date()
        return names.compactMap { n -> (String, Date)? in
            let p = folder + "/" + n
            guard let a = try? fm.attributesOfItem(atPath: p),
                  let c = (a[.creationDate] as? Date) ?? (a[.modificationDate] as? Date),
                  now.timeIntervalSince(c) <= within, !usedAttachments.contains(n) else { return nil }
            return (p, c)
        }.max { $0.1 < $1.1 }?.0
    }

    /// 방금 생긴 첨부를 이 알림의 사진으로 쓴다(첨부를 붙이는 앱일 때만, 한 첨부는 한 알림에만)
    private func takeFresh(for item: NotiItem, within: TimeInterval) -> (String, NSImage)? {
        guard usesAttachments(item.bundleID),
              let fresh = freshAttachment(within: within), let img = NSImage(contentsOfFile: fresh) else { return nil }
        usedAttachments.insert((fresh as NSString).lastPathComponent)
        return (fresh, img)
    }

    /// 진단용: 첨부 폴더 파일들이 몇 초 전에 생겼는지
    func attachmentAges() -> String {
        let fm = FileManager.default
        let folder = usernotedDir + "/attachments"
        guard let names = try? fm.contentsOfDirectory(atPath: folder) else { return "읽을 수 없음" }
        let now = Date()
        return names.map { n in
            let a = try? fm.attributesOfItem(atPath: folder + "/" + n)
            let c = (a?[.creationDate] as? Date) ?? .distantPast
            return "\(n.prefix(8))… \(Int(now.timeIntervalSince(c)))초 전"
        }.joined(separator: ", ")
    }

    /// 배너가 뜬 순간 보낸 사람 사진을 찾는다.
    func avatar(for item: NotiItem) -> NSImage? {
        if let (fresh, img) = takeFresh(for: item, within: 3) {
            log("프로필 사진: 방금 생긴 첨부 사용 (\((fresh as NSString).lastPathComponent.prefix(8))…)")
            learn(bundle: item.bundleID, title: item.title, from: fresh)
            return img
        }
        if let img = remembered(bundle: item.bundleID, title: item.title) {
            log("프로필 사진: 기억해 둔 사진 사용")
            return img
        }
        log("프로필 사진 없음. 첨부 폴더: \(attachmentAges())")
        return nil
    }

    /// 배너가 뜬 뒤 조금 지나서 다시 찾는다(첨부 파일이나 기록이 늦게 생기는 경우).
    func lateAvatar(for item: NotiItem, within: TimeInterval) -> NSImage? {
        if let (fresh, img) = takeFresh(for: item, within: within) {
            log("프로필 사진: 늦게 생긴 첨부 사용 (\((fresh as NSString).lastPathComponent.prefix(8))…)")
            learn(bundle: item.bundleID, title: item.title, from: fresh)
            return img
        }
        if let img = remembered(bundle: item.bundleID, title: item.title) {
            log("프로필 사진: 그사이 배운 사진 사용")
            return img
        }
        return nil
    }
}

/// 배너 읽기 방식에서도 알림 기록을 2초마다 살펴, 대상 앱 알림의 첨부(프로필 사진)를 배워 둔다.
/// 디스코드 기록은 구조를 아직 몰라서 내용 없이 구조만 로그에 남긴다(진단).
final class AvatarLearner {
    private var db: OpaquePointer?
    private var lastID: Int64 = 0
    private var timer: Timer?

    func start() {
        var h: OpaquePointer?
        var ok = false
        if sqlite3_open_v2(usernotedDir + "/db2/db", &h, SQLITE_OPEN_READONLY, nil) == SQLITE_OK {
            query(h, "SELECT COUNT(*) FROM record") { _ in ok = true }
        }
        guard ok else {
            sqlite3_close(h)
            log("프로필 사진 학습: 알림 기록을 읽을 수 없습니다(전체 디스크 접근 권한 필요). 앱 아이콘만 씁니다.")
            return
        }
        db = h
        learn()   // 지금 알림 센터에 남아 있는 기록부터 배운다
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.learn() }
    }

    private func learn() {
        var m: Int64 = 0
        query(db, "SELECT IFNULL(MAX(rec_id), 0) FROM record") { st in m = sqlite3_column_int64(st, 0) }
        if m < lastID { lastID = m }
        guard m > lastID else { return }
        query(db, """
            SELECT r.rec_id, a.identifier, r.data FROM record r JOIN app a ON a.app_id = r.app_id
            WHERE r.rec_id > \(lastID) ORDER BY r.rec_id
            """) { st in
            let id = sqlite3_column_int64(st, 0)
            lastID = max(lastID, id)
            let ident = colText(st, 1)
            guard let target = targets.first(where: { $0.bundleID.lowercased() == ident.lowercased() }),
                  let data = colData(st, 2),
                  let p = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            else { return }
            if ident.lowercased().contains("discord") {
                log("디스코드 기록 구조(진단): \(detailShape(p))")
            }
            guard let req = p["req"] as? [String: Any],
                  let title = (req["titl"] as? String).map(clean),
                  let pat = (req["atta"] as? [[String: Any]])?.first?["pat"] as? String else { return }
            AvatarStore.shared.learn(bundle: target.bundleID, title: title, from: attachmentPath(pat))
        }
    }
}

// MARK: - 디스코드 본문 판별

/// 디스코드 사용자 지정 이모지는 알림에 ":이름:" 형태로 찍힌다(이름은 영문, 숫자, _, ~, -).
let discordEmojiPattern = try! NSRegularExpression(pattern: "^(\\s*:[A-Za-z0-9_~\\-]+:\\s*)+$")

/// 기본(유니코드) 이모지 한 글자인지
func isUnicodeEmoji(_ c: Character) -> Bool {
    c.unicodeScalars.contains { $0.properties.isEmojiPresentation }
        || (c.unicodeScalars.count > 1 && c.unicodeScalars.contains { $0.properties.isEmoji && $0.value > 0x238C })
}

/// 본문이 이모지로만 되어 있는지. ":test:" 같은 사용자 지정 이모지와 유니코드 이모지를 섞어도 된다.
func isEmojiOnly(_ body: String) -> Bool {
    // 유니코드 이모지를 지운 나머지가 비었거나 ":이름:"들로만 되어 있으면 이모지만 있는 본문이다.
    let rest = String(body.filter { !isUnicodeEmoji($0) }).trimmingCharacters(in: .whitespacesAndNewlines)
    if rest.isEmpty { return body.contains(where: isUnicodeEmoji) }
    return discordEmojiPattern.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)) != nil
}

// MARK: - 알림 기록 감시(기본 방식)

/// macOS 알림 센터 기록에 새로 들어오는 대상 앱의 알림을 0.25초마다 확인한다.
/// 두 앱의 배너를 꺼도 '알림 센터에 표시'가 켜져 있으면 기록은 남는다는 전제다.
final class RecordWatcher {
    var onItem: (NotiItem) -> Void = { _ in }
    private let dbPath = usernotedDir + "/db2/db"
    private var db: OpaquePointer?
    private var lastID: Int64 = 0
    private var timer: Timer?
    private var waitLogged = false
    /// 알림 기록을 읽을 수 있는지(전체 디스크 접근 권한)
    private(set) var connected = false

    func start() {
        guard open() else {
            if !waitLogged {
                log("알림 기록을 읽을 수 없습니다. 시스템 설정 > 개인정보 보호 및 보안 > 전체 디스크 접근에서 NotchNoti를 켜 주세요. 3초마다 다시 시도합니다.")
                waitLogged = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.start() }
            return
        }
        lastID = maxID()
        connected = true
        log("알림 기록 연결: \(dbPath) (지금까지의 마지막 기록 번호 \(lastID), 대상 \(targets.map { $0.bundleID }))")
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.poll() }
    }

    /// 읽기 전용으로 연다. 권한이 없으면 열기는 되어도 읽기에서 실패하므로 한 번 읽어 본다.
    private func open() -> Bool {
        var h: OpaquePointer?
        guard sqlite3_open_v2(dbPath, &h, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(h); return false
        }
        var ok = false
        query(h, "SELECT COUNT(*) FROM record") { _ in ok = true }
        guard ok else { sqlite3_close(h); return false }
        db = h
        return true
    }

    private func maxID() -> Int64 {
        var m: Int64 = 0
        query(db, "SELECT IFNULL(MAX(rec_id), 0) FROM record") { st in m = sqlite3_column_int64(st, 0) }
        return m
    }

    private var lastWal: (Int, Date)?

    private func poll() {
        if args.contains("--trace-db") {
            // 진단: 기록 파일(WAL)이 바뀐 시각을 남긴다
            let a = try? FileManager.default.attributesOfItem(atPath: dbPath + "-wal")
            let cur = ((a?[.size] as? Int) ?? 0, (a?[.modificationDate] as? Date) ?? .distantPast)
            if let prev = lastWal, prev.0 != cur.0 || prev.1 != cur.1 {
                log("추적: WAL 변경 크기 \(cur.0) 최대 기록 번호 \(maxID())")
            }
            lastWal = cur
        }
        let m = maxID()
        // 가장 최근 기록이 지워지면 그 번호가 다시 쓰일 수 있어서, 최대 번호가 줄면 기준을 낮춘다.
        if m < lastID { lastID = m }
        guard m > lastID else { return }
        var items: [NotiItem] = []
        let sql = """
            SELECT r.rec_id, a.identifier, r.data FROM record r JOIN app a ON a.app_id = r.app_id
            WHERE r.rec_id > \(lastID) ORDER BY r.rec_id
            """
        if let err = query(db, sql, { st in
            let id = sqlite3_column_int64(st, 0)
            lastID = max(lastID, id)
            let ident = colText(st, 1)
            guard let target = targets.first(where: { $0.bundleID.lowercased() == ident.lowercased() }) else { return }
            guard let data = colData(st, 2),
                  let p = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let req = p["req"] as? [String: Any] else {
                log("기록 \(id) (\(ident)): 제목과 본문을 읽지 못했습니다")
                return
            }
            let appName = target.names.first ?? ident
            let title = (req["titl"] as? String).map(clean) ?? appName
            let sub = (req["subt"] as? String).map(clean).flatMap { $0.isEmpty ? nil : $0 }
            let body = (req["body"] as? String).map(clean) ?? ""
            log("새 기록 \(id): 앱=\(appName) 제목 \(lenOnly(title)) 부제목 \(lenOnly(sub)) 본문 \(lenOnly(body))")
            // 이 방식에서는 기록에 첨부(프로필 사진) 경로가 함께 있다
            var avatar: NSImage?
            if let pat = (req["atta"] as? [[String: Any]])?.first?["pat"] as? String {
                let path = attachmentPath(pat)
                avatar = NSImage(contentsOfFile: path)
                AvatarStore.shared.learn(bundle: target.bundleID, title: title, from: path)
            }
            items.append(NotiItem(appName: appName, bundleID: target.bundleID, title: title,
                                  subtitle: sub, body: body, icon: appIcon(target.bundleID), avatar: avatar))
        }) {
            log("알림 기록 읽기 실패: \(err)")
        }
        // 한꺼번에 여러 개가 들어오면 가장 최근 것만 띄운다.
        if let last = items.last { onItem(last) }
    }
}

// MARK: - 알림 센터 목록(대시보드용)

/// 알림 센터에 지금 남아 있는 대상 앱 알림을 최신순으로 읽는다(전체 디스크 접근 권한 필요).
/// 사용자가 알림 센터에서 지우면 기록에서도 빠지므로 목록도 같이 줄어든다.
final class NotificationCenterList {
    private var db: OpaquePointer?
    private var unavailableLogged = false

    private func connect() -> Bool {
        if db != nil { return true }
        var h: OpaquePointer?
        var ok = false
        if sqlite3_open_v2(usernotedDir + "/db2/db", &h, SQLITE_OPEN_READONLY, nil) == SQLITE_OK {
            query(h, "SELECT COUNT(*) FROM record") { _ in ok = true }
        }
        guard ok else {
            sqlite3_close(h)
            if !unavailableLogged {
                log("알림 목록: 알림 기록을 읽을 수 없어 NotchNoti가 받은 알림만 보여 줍니다(전체 디스크 접근 권한 필요)")
                unavailableLogged = true
            }
            return false
        }
        db = h
        return true
    }

    func items(limit: Int = 30) -> [NotiItem]? {
        guard connect() else { return nil }
        let ids = targets.map { "'\($0.bundleID.lowercased())'" }.joined(separator: ",")
        var out: [NotiItem] = []
        query(db, """
            SELECT a.identifier, r.data, r.delivered_date, r.rec_id FROM record r JOIN app a ON a.app_id = r.app_id
            WHERE lower(a.identifier) IN (\(ids)) ORDER BY r.delivered_date DESC LIMIT \(limit)
            """) { st in
            let ident = colText(st, 0)
            guard let target = targets.first(where: { $0.bundleID.lowercased() == ident.lowercased() }),
                  let data = colData(st, 1),
                  let p = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let req = p["req"] as? [String: Any] else { return }
            let appName = target.names.first ?? ident
            let title = (req["titl"] as? String).map(clean) ?? appName
            let sub = (req["subt"] as? String).map(clean).flatMap { $0.isEmpty ? nil : $0 }
            let body = (req["body"] as? String).map(clean) ?? ""
            var avatar: NSImage?
            if let pat = (req["atta"] as? [[String: Any]])?.first?["pat"] as? String {
                avatar = NSImage(contentsOfFile: attachmentPath(pat))
            }
            avatar = avatar ?? AvatarStore.shared.remembered(bundle: target.bundleID, title: title)
            // delivered_date는 2001-01-01 기준 초
            let delivered = sqlite3_column_double(st, 2)
            out.append(NotiItem(id: "rec-\(sqlite3_column_int64(st, 3))",
                                appName: appName, bundleID: target.bundleID, title: title, subtitle: sub, body: body,
                                icon: appIcon(target.bundleID), avatar: avatar,
                                date: delivered > 0 ? Date(timeIntervalSinceReferenceDate: delivered) : Date()))
        }
        return out
    }
}

// MARK: - 실행

final class AppDelegate: NSObject, NSApplicationDelegate {
    let notch = NotchHub()   // 화면마다 노치를 두고 내용을 함께 보낸다(Screens.swift)
    let watcher = BannerWatcher()
    let records = RecordWatcher()
    let learner = AvatarLearner()
    let music = MusicMonitor()
    /// 웹 브라우저가 지금 재생 앱이 되어도 재생 중인 음악 앱(스포티파이, 음악)을 직접 읽어 우선해 보인다
    let scriptedMusic = ScriptedMusic()
    /// 노치에 보이는 음악이 직접 읽은 음악 앱이면 그 번들 ID(재생 조작을 그 앱으로 보낸다)
    private var scriptedShown: String?
    let keys = MediaKeyTap()
    let inputWatcher = InputSourceWatcher()
    let focusWatcher = FocusWatcher()
    let settingsController = SettingsController()
    let discordVoice = DiscordVoice()
    private var discordVoiceRunning = false
    let focusHUDHider = FocusHUDHider()
    private var termSource: DispatchSourceSignal?
    let centerList = NotificationCenterList()
    let levelTap = AudioLevelTap()
    private var tapStopWork: DispatchWorkItem?
    private var lastTapMusic = MusicState()
    private var lastTapAttempt = Date.distantPast
    /// 파형용 소리가 계속 0으로 오기 시작한 때(시스템 오디오 녹음 권한 판단용)
    private var silentSince: Date?
    /// 마지막으로 받은, 설정에서 고른 음악 앱의 재생 정보
    private var lastMusicAppState: MusicState?

    private func musicAppRunning(_ bundle: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty
    }

    /// 노치에 보낼 음악 정보를 고른다.
    /// 스포티파이면 그대로. 다른 앱이 "지금 재생 중"이 되면(예: 스포티파이 일시정지 중 Chrome 영상),
    /// 스포티파이가 켜져 있는 동안은 마지막 스포티파이 곡을 일시정지 상태로 계속 보인다. 스포티파이가 꺼지면 비운다.
    private func musicForNotch(_ m: MusicState) -> MusicState {
        if MusicSource.accepts(m.bundle) {
            lastMusicAppState = m
            return m
        }
        // 설정에서 그 앱을 끄면 일시정지 상태로 남겨 둔 표시도 바로 지운다
        guard var last = lastMusicAppState, MusicSource.accepts(last.bundle), musicAppRunning(last.bundle) else {
            lastMusicAppState = nil
            return MusicState()
        }
        if last.playing {
            last.elapsed = last.position(at: Date())
            last.timestamp = Date()
            last.playing = false
            last.rate = 0
            lastMusicAppState = last
        }
        return last
    }

    /// 스포티파이가 재생 중이고 파형이 보이면 소리 탭을 켜고(실패하면 5초에 한 번만 다시 시도), 재생이 멈추면 바로 끈다.
    /// 재생 중이지만 파형이 안 보이면(알림·대시보드·화면 잠금 등) 10초 뒤에 끈다. 잠깐 가려졌다 돌아올 때마다
    /// 탭을 끄고 켜지 않으려는 것이다.
    private func updateLevelTap(_ m: MusicState) {
        guard !args.contains("--no-wave") else { return }
        lastTapMusic = m
        // 설정에서 음악 연동 파형을 끄면 소리를 받지 않는다(파형은 일정한 움직임으로 보인다)
        guard AppSettings.isOn("music.liveWave") else {
            tapStopWork?.cancel(); tapStopWork = nil
            if levelTap.running { levelTap.stop() }
            return
        }
        let playing = MusicSource.accepts(m.bundle) && m.playing
        if playing && notch.waveformVisible {
            tapStopWork?.cancel(); tapStopWork = nil
            guard !levelTap.running, Date().timeIntervalSince(lastTapAttempt) > 5 else { return }
            lastTapAttempt = Date()
            silentSince = nil   // 멈췄던 동안은 0이 이어진 시간에 넣지 않는다
            levelTap.start(bundlePrefix: m.bundle)
        } else if !playing {
            tapStopWork?.cancel(); tapStopWork = nil
            if levelTap.running { levelTap.stop() }
        } else if levelTap.running && tapStopWork == nil {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.tapStopWork = nil
                if !self.notch.waveformVisible && self.levelTap.running {
                    log("파형: 10초 동안 안 보여 소리 탭을 끕니다")
                    self.levelTap.stop()
                }
            }
            tapStopWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
        }
    }

    /// 마지막으로 받은 음악 정보(설정에서 음악을 다시 켜면 바로 보이게)
    private var lastRawMusic = MusicState()

    private func musicChanged(_ m: MusicState) {
        lastRawMusic = m
        guard AppSettings.musicOn else {
            scriptedMusic.active = false
            scriptedShown = nil
            notch.updateMusic(MusicState())
            if levelTap.running { levelTap.stop() }
            return
        }
        // 지금 재생 앱이 웹 브라우저(또는 설정에서 뺀 앱)일 때만 음악 앱을 직접 물어본다(2026-12-08 상우님 요청:
        // 웹 유튜브와 음악 앱이 함께 재생되면 음악 앱을 우선). 아무것도 재생하지 않을 때는 묻지 않는다.
        let src = MusicSource.source(of: m.bundle)
        scriptedMusic.active = !m.bundle.isEmpty && (src == .web || !MusicSource.accepts(m.bundle))
        var shown = m
        if let pick = ScriptedMusic.prefer(nowPlaying: m, scripted: [scriptedMusic.playing].compactMap { $0 }) {
            if scriptedShown != pick.bundle { log("음악: 웹 브라우저보다 음악 앱(\(pick.bundle))을 우선해 보임") }
            scriptedShown = pick.bundle
            shown = pick
        } else {
            scriptedShown = nil
        }
        notch.updateMusic(musicForNotch(shown))
        updateLevelTap(shown)
    }

    /// 설정이 바뀌면 바로 반영해야 하는 것들(나머지 기능은 쓸 때마다 설정을 읽는다)
    /// 디스코드 보이스 감시를 설정에 맞게 켜고 끈다
    private func updateDiscordVoice() {
        let want = AppSettings.isOn("discord.voice") && !args.contains("--no-voice")
        guard want != discordVoiceRunning else { return }
        discordVoiceRunning = want
        if want { discordVoice.start() } else { discordVoice.stop() }
    }

    private func applySettings() {
        updateDiscordVoice()
        musicChanged(lastRawMusic)
        notch.refresh()     // 파형 모양 같은 화면 설정을 바로 다시 그린다
        notch.configure()   // 노치를 띄울 화면 설정
        notch.checkFullscreen()   // "전체 화면에서 숨기기"를 바꾸면 바로 반영
        if !AppSettings.emojiOn { notch.closeEmoji() }
    }

    /// 음악 표시, 볼륨·밝기 HUD, 대시보드 알림 목록을 연결한다.
    private func startExtras() {
        notch.listProvider = { [weak self] in self?.centerList.items() }
        // 노치에 직접 읽은 음악 앱을 보이는 중이면 조작도 그 앱으로 보낸다(지금 재생 앱인 웹 브라우저가 아니라)
        notch.onMusicCommand = { [weak self] c in
            guard let self else { return }
            if let b = self.scriptedShown { self.scriptedMusic.send(c, to: b) } else { self.music.send(c) }
        }
        notch.onMusicSeek = { [weak self] t in
            guard let self else { return }
            if let b = self.scriptedShown { self.scriptedMusic.seek(t, in: b) } else { self.music.seek(t) }
        }
        scriptedMusic.onChange = { [weak self] in
            guard let self else { return }
            self.musicChanged(self.lastRawMusic)
        }
        if !args.contains("--no-music") {
            // 커버가 없을 때 보일 앱 아이콘을 미리 불러 둔다(곡을 넘기는 순간 불러오면 화면이 잠깐 멈춘다)
            for src in MusicSource.allCases { for id in src.bundles { _ = appIcon(id) } }
            // 노치에는 설정에서 고른 음악 앱의 정보만 보낸다(musicForNotch 참고)
            music.onChange = { [weak self] m in self?.musicChanged(m) }
            // 스포티파이가 완전히 꺼지면 일시정지 중이던 인라인도 바로 없앤다
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard let self,
                      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      let id = app.bundleIdentifier, MusicSource.source(of: id) != nil,
                      id == self.lastMusicAppState?.bundle else { return }
                log("음악: \(id) 종료됨, 음악 표시를 지웁니다")
                self.lastMusicAppState = nil
                self.notch.updateMusic(MusicState())
                if self.levelTap.running { self.levelTap.stop() }
            }
            notch.onWaveformVisible = { [weak self] _ in
                guard let self else { return }
                self.updateLevelTap(self.lastTapMusic)
            }
            levelTap.onLevels = { [weak self] values in
                guard let levels = self?.notch.model.audioLevels else { return }
                // 시스템 오디오 녹음 권한 판단: 소리가 오면 허용됨. 권한이 꺼져 있으면 macOS가 0만 보내므로,
                // 재생 중(탭은 재생 중에만 켜진다)인데 30초 넘게 계속 0이면 기억해 둔 "허용됨"을 잊는다.
                let peak = values.max() ?? 0
                if peak > 0.02 {
                    self?.silentSince = nil
                    if !AppSettings.shared.heardAudio { AppSettings.shared.heardAudio = true }
                } else if peak <= 0.0001 {
                    let since = self?.silentSince ?? Date()
                    self?.silentSince = since
                    if AppSettings.shared.heardAudio, Date().timeIntervalSince(since) > 30 { AppSettings.shared.heardAudio = false }
                }
                // 처음 받을 때, 그리고 --trace-wave면 2초마다 값을 남긴다
                if !levels.live || (args.contains("--trace-wave") && Date().timeIntervalSince(levels.updated) < 0.1
                                    && Int(Date().timeIntervalSince1970 * 30) % 60 == 0) {
                    log("파형: 세기 " + values.map { String(format: "%.2f", $0) }.joined(separator: " "))
                }
                levels.updated = Date()
                levels.values = values
            }
            music.start()
        }
        if !args.contains("--no-hud") {
            keys.onHUD = { [weak self] in self?.notch.showHUD($0) }
            keys.volumeEnabled = { AppSettings.isOn("osd.volume") }
            keys.brightnessEnabled = { AppSettings.isOn("osd.brightness") }
            // fn(🌐) 키를 혼자 눌렀다 떼면 노치에 이모지 패널을 연다(--no-emoji로 끈다)
            if !args.contains("--no-emoji") {
                keys.onFnTap = { [weak self] in self?.notch.toggleEmoji() }
                keys.emojiEnabled = { AppSettings.emojiOn }
                keys.isEmojiOpen = { [weak self] in self?.notch.emojiOpen ?? false }
                keys.onEmojiEscape = { [weak self] in self?.notch.closeEmoji() }
            }
            keys.start()
        }
        if !args.contains("--no-input-hud") {
            inputWatcher.onChange = { [weak self] in if AppSettings.isOn("osd.input") { self?.notch.showHUD($0) } }
            inputWatcher.start()
            notch.setInitialInputGlyph(InputSourceWatcher.current()?.glyph ?? "")
        }
        if !args.contains("--no-focus-hud") {
            focusWatcher.onChange = { [weak self] in if AppSettings.isOn("osd.focus") { self?.notch.showHUD($0) } }
            if !args.contains("--keep-focus-hud") {
                focusWatcher.onToggle = { [weak self] in if AppSettings.isOn("osd.focus") { self?.focusHUDHider.toggled() } }
                // kill(SIGTERM)로 끝낼 때도 숨겨 둔 창을 돌려놓는다(이때는 applicationWillTerminate가 불리지 않는다)
                signal(SIGTERM, SIG_IGN)
                let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
                term.setEventHandler { [weak self] in
                    self?.focusHUDHider.restore()
                    exit(0)
                }
                term.resume()
                termSource = term
            }
            focusWatcher.start()
        }
    }

    /// 끝날 때 숨겨 둔 시스템 집중 모드 HUD 창을 원래 자리로 돌려놓는다
    func applicationWillTerminate(_ notification: Notification) {
        focusHUDHider.restore()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 응용 프로그램 폴더 밖에서 처음 켰으면 옮길지 먼저 묻는다(옮기면 옮긴 앱을 다시 켜고 이 앱은 끝난다)
        if !demoMode, AppMover.offerMoveIfNeeded() { return }
        _ = AvatarStore.shared   // 시작할 때 기억해 둔 프로필 사진 목록을 읽고 잘못된 것을 정리한다
        if !demoMode {
            settingsController.start()   // 메뉴 막대 아이콘(설정…, 업데이트 확인…, 종료)
            // 디스코드 보이스 채널: 상태를 노치에 보이고, 노치 버튼으로 디스코드를 제어한다
            discordVoice.onChange = { [weak self] in self?.notch.updateVoice($0) }
            notch.onVoiceAction = { [weak self] in self?.discordVoice.perform($0) }
            notch.onOpenSettings = { [weak self] in self?.settingsController.openSettings() }
            updateDiscordVoice()
            if args.contains("--voice-cycle") {
                // 확인용: 8초 뒤 디스코드 제어를 끄고 3초 뒤 다시 켠다(설정에서 껐다 켜기와 같은 길, 디스코드 버튼은 누르지 않는다)
                DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
                    log("확인: 디스코드 제어 끄기"); self?.discordVoice.stop()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        log("확인: 디스코드 제어 다시 켜기"); self?.discordVoice.start()
                    }
                }
            }
            UpdateChecker.shared.checkDailyInBackground()
            NotificationCenter.default.addObserver(forName: AppSettings.changed, object: nil, queue: .main) { [weak self] _ in
                self?.applySettings()
            }
            if args.contains("--open-settings") { settingsController.openSettings() }
            // 업데이트로 버전이 바뀐 뒤 처음 켜지면 설정 창(일반: 버전이 보이는 곳)을 연다(2026-12-07 상우님 요청).
            // 업데이트 기능이 다시 켤 때 따로 알리지 않고, 지난번 켠 버전과 비교한다. 그래서 이 기능이 없던 이전 버전의
            // 업데이트 기능으로 올라와도 열리고, 처음 설치해 켰을 때도 열린다(권한을 바로 볼 수 있다).
            // 개발용 빌드(NotchNoti(Dev))는 기록하지도 비교하지도 않는다(배포판과 설정을 같이 써서, 개발용이 버전을 먼저
            // 적어 두면 배포판 업데이트 뒤에 열리지 않게 된다).
            if Bundle.main.infoDictionary?["CFBundleName"] as? String == "NotchNoti" {
                let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
                let last = UserDefaults.standard.string(forKey: "app.lastVersion")
                if last != ver {
                    UserDefaults.standard.set(ver, forKey: "app.lastVersion")
                    log("버전 바뀜: \(last ?? "처음") → \(ver), 설정 창을 엶")
                    SettingsNav.shared.page = .general
                    settingsController.openSettings()
                }
            }
            // 확인용: --settings-snap <파일>이면 설정 창을 열어 찍고 끝낸다
            if let path = optionValues("--settings-snap").first {
                settingsController.openSettings()
                // --settings-tab <번호>: 찍을 탭(0부터)
                if let t = optionValues("--settings-tab").first.flatMap(Int.init) { settingsController.selectTab(t) }
                // --settings-frames <개수>: 움직이는 미리보기를 보려고 0.5초마다 여러 장(<경로>-0.png, -1.png …) 더 찍는다
                if let n = optionValues("--settings-frames").first.flatMap(Int.init) {
                    for i in 0..<n {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5 + 0.5 * Double(i)) {
                            self.settingsController.snapshot(to: path.replacingOccurrences(of: ".png", with: "-\(i).png"))
                        }
                    }
                }
                let wait = 1.5 + 0.5 * Double(optionValues("--settings-frames").first.flatMap(Int.init) ?? 0)
                DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                    self.settingsController.snapshot(to: path)
                    // 메뉴 막대 아이콘도 크게 그려 저장한다(확인용)
                    let icon = SettingsController.notchIcon()
                    let big = NSImage(size: NSSize(width: 200, height: 160), flipped: false) { r in
                        NSColor.white.setFill(); r.fill()
                        icon.draw(in: r); return true
                    }
                    if let t = big.tiffRepresentation, let rep = NSBitmapImageRep(data: t),
                       let png = rep.representation(using: .png, properties: [:]) {
                        try? png.write(to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: "-icon.png")))
                    }
                    NSApp.terminate(nil)
                }
            }
        }
        log("NotchNoti 시작 (방식=\(axMode ? "배너 읽기" : "알림 기록"), demo=\(demoMode)). 로그: \(Log.shared.path)")
        logEnvironment()
        if args.contains("--probe-discord-voice") {
            // 진단: 디스코드 창에서 보이스 관련 버튼(마이크, 헤드폰, 연결 끊기)을 찾는다.
            // 채널 이름, 사람 이름 같은 내용은 남기지 않고, 이름표에 보이스 관련 낱말이 든 버튼만 남긴다.
            axQueue.async {
                // 실행 중인 앱 목록이 아직 비어 있을 수 있어 실행 파일 경로로 찾는다
                var dpid: pid_t = 0
                let n = proc_listallpids(nil, 0)
                var all = [pid_t](repeating: 0, count: Int(n) + 32)
                let cnt = proc_listallpids(&all, Int32(all.count * MemoryLayout<pid_t>.size))
                var buf = [CChar](repeating: 0, count: 4096)
                for pid in all.prefix(Int(max(cnt, 0))) where pid > 0 {
                    if proc_pidpath(pid, &buf, UInt32(buf.count)) > 0, String(cString: buf).hasSuffix("/Discord.app/Contents/MacOS/Discord") { dpid = pid }
                }
                guard dpid > 0 else {
                    log("진단: 디스코드가 실행 중이 아님"); DispatchQueue.main.async { NSApp.terminate(nil) }; return
                }
                struct P { let processIdentifier: pid_t }
                let d = P(processIdentifier: dpid)
                let app = AXUIElementCreateApplication(d.processIdentifier)
                // Electron 앱은 이 값을 켜야 화면 구조(웹 내용)를 손쉬운 사용에 내놓는다
                let r = AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
                log("진단: 디스코드 pid \(d.processIdentifier), AXManualAccessibility 켜기 \(result(r)), 창 \(((attr(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []).count)개")
                // 웹 내용이 손쉬운 사용 구조로 나오기까지 시간이 걸린다
                Thread.sleep(forTimeInterval: 5)
                // 이름표가 정확히 이 낱말인 버튼만 남긴다(사람·채널 이름이 든 버튼은 남기지 않는다)
                let words = ["음소거", "헤드셋 음소거", "연결 끊기", "mute", "deafen", "disconnect"]
                var hits: [String] = []
                var visited = 0
                func walk(_ el: AXUIElement, _ depth: Int) {
                    guard depth < 60, visited < 60000 else { return }
                    visited += 1
                    let role = str(el, kAXRoleAttribute) ?? ""
                    if ["AXButton", "AXCheckBox", "AXToggle", "AXSwitch", "AXRadioButton", "AXMenuButton"].contains(role) {
                        let label = [str(el, kAXDescriptionAttribute), str(el, kAXTitleAttribute), str(el, kAXHelpAttribute)]
                            .compactMap { $0 }.joined(separator: " | ")
                        if words.contains(label.lowercased()) {   // 이름표가 정확히 그 낱말인 버튼만(채널, 사람 이름이 섞인 이름표는 남기지 않는다)
                            let value = attr(el, kAXValueAttribute).map { "\($0)" } ?? "-"
                            let f = frame(el).map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" } ?? "-"
                            hits.append("\(role)/\(str(el, kAXSubroleAttribute) ?? "-") 이름표=\"\(label.prefix(60))\" 값=\(value) 위치=\(f) 깊이=\(depth)")
                        }
                    }
                    for c in children(el) { walk(c, depth + 1) }
                }
                for w in (attr(app, kAXWindowsAttribute) as? [AXUIElement]) ?? [] { walk(w, 0) }
                log("진단: 요소 \(visited)개 살펴봄, 보이스 관련 버튼 \(hits.count)개\n" + hits.joined(separator: "\n"))
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
            return
        }
        if let path = optionValues("--menubar-icon-snap").first {
            // 확인용: 메뉴 막대 아이콘을 화면과 같은 2배 픽셀로 저장한다(다른 앱 아이콘과 크기를 견주려고)
            let icon = SettingsController.notchIcon()
            let s = icon.size
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(s.width * 2), pixelsHigh: Int(s.height * 2), bitsPerSample: 8,
                                       samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = s
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            icon.draw(in: NSRect(origin: .zero, size: s))
            NSGraphicsContext.restoreGraphicsState()
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            exit(0)
        }
        if args.contains("--selftest") {
            // 자체 점검의 논리 점검 단계(SelfTest.swift, tools/selfcheck.sh가 부른다). 화면을 그리지 않고 끝낸다.
            exit(SelfTest.run())
        }
        if args.contains("--probe-kakao-text") {
            // 진단: 카카오톡이 알림에 정해진 안내 문구를 넣어 보내는지 본다. 알려진 안내 문구만 글자로 남기고,
            // 나머지 본문과 제목(보낸 사람 이름)은 글자 수만 남긴다.
            var db: OpaquePointer?
            if sqlite3_open_v2(usernotedDir + "/db2/db", &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK {
                var bodies: [String: Int] = [:], titleCount: [String: Int] = [:], keys = Set<String>()
                _ = query(db, """
                    SELECT r.data FROM record r JOIN app a ON a.app_id = r.app_id
                    WHERE a.identifier = 'com.kakao.kakaotalkmac' ORDER BY r.rec_id DESC LIMIT 30
                    """) { st in
                    guard let d = colData(st, 0),
                          let p = (try? PropertyListSerialization.propertyList(from: d, format: nil)) as? [String: Any],
                          let req = p["req"] as? [String: Any] else { return }
                    bodies[(req["body"] as? String) ?? "", default: 0] += 1
                    titleCount[(req["titl"] as? String) ?? "", default: 0] += 1
                    keys.formUnion(req.keys)
                }
                sqlite3_close(db)
                log("진단: 카카오톡 기록 \(bodies.values.reduce(0, +))개, 서로 다른 본문 \(bodies.count)가지, 서로 다른 제목 \(titleCount.count)가지, req 항목 \(keys.sorted())")
                // 제목은 보낸 사람 이름이라 되풀이돼도 글자 수만 남긴다
                for (t, n) in titleCount.sorted(by: { $0.value > $1.value }) { log("  제목 \(n)번: \(t.count)자") }
                for (b, n) in bodies.sorted(by: { $0.value > $1.value }) {
                    // 사람이 자주 보내는 말(예: ㅋㅋ)도 되풀이되므로, 알려진 카카오톡 안내 문구일 때만 글자를 남긴다
                    let known = ["새로운 메시지가 있습니다."]
                    log("  본문 \(n)번: " + (known.contains(b) ? "\"\(b)\"(카카오톡 안내 문구: 카카오톡 설정에서 메시지 내용 표시가 꺼짐)" : "\(b.count)자(내용 생략)"))
                }
            } else { log("진단: 알림 기록을 열지 못함(전체 디스크 접근 권한)") }
            NSApp.terminate(nil)
            return
        }
        if args.contains("--probe-ncprefs") {
            // 진단: macOS 알림 설정이 어디에 어떤 모양으로 있는지 본다(카카오톡, 디스코드 항목의 키와 숫자·참거짓 값만, 글자는 길이만)
            let path = usernotedDir + "/Library/Preferences/group.com.apple.usernoted.plist"
            guard let data = FileManager.default.contents(atPath: path),
                  let root = try? PropertyListSerialization.propertyList(from: data, format: nil) else {
                log("알림 설정 진단: \(path)를 읽지 못함"); NSApp.terminate(nil); return
            }
            func brief(_ v: Any) -> String {
                switch v {
                case let n as NSNumber: return "\(n)"
                case let s as String: return s.lowercased().contains("kakao") || s.lowercased().contains("discord") ? s : "글자\(s.count)"
                case let d as Data: return "<\(d.count)B>"
                case let a as [Any]: return "배열\(a.count)"
                case let d as [String: Any]: return "사전{\(d.keys.sorted().joined(separator: ","))}"
                default: return "\(type(of: v))"
                }
            }
            if let r = root as? [String: Any] { log("알림 설정 진단: 맨 위 키 \(r.keys.sorted())") }
            func walk(_ v: Any, _ path: String, _ depth: Int) {
                guard depth < 8 else { return }
                if let d = v as? [String: Any] {
                    let hit = d.values.contains { ($0 as? String).map { $0.lowercased().contains("kakao") || $0.lowercased().contains("discord") } ?? false }
                        || d.keys.contains { $0.lowercased().contains("kakao") || $0.lowercased().contains("discord") }
                    if hit { log("  \(path): " + d.keys.sorted().map { "\($0)=\(brief(d[$0]!))" }.joined(separator: " ")) }
                    for (k, x) in d { walk(x, path + "/" + k, depth + 1) }
                } else if let a = v as? [Any] {
                    for (i, x) in a.enumerated() { walk(x, path + "[\(i)]", depth + 1) }
                }
            }
            walk(root, "", 0)
            NSApp.terminate(nil)
            return
        }
        if args.contains("--probe-db") {
            probeDB()
            NSApp.terminate(nil)
            return
        }
        if args.contains("--probe-discord") {
            probeDiscord()
            NSApp.terminate(nil)
            return
        }
        if args.contains("--probe-list") {
            // 진단: 알림 목록을 두 번 읽어 식별자가 같은지(같은 줄로 인식되는지) 본다
            let a = centerList.items() ?? [], b = centerList.items() ?? []
            log("목록 확인: 첫 번째 \(a.count)개, 두 번째 \(b.count)개, 식별자 같음=\(a.map(\.id) == b.map(\.id)) 예: \(a.prefix(3).map(\.id))")
            NSApp.terminate(nil)
            return
        }
        notch.start()
        if demoMode {
            runDemo()
            return
        }
        startExtras()
        if !axMode {
            records.onItem = { [weak self] item in self?.notch.show(item) }
            records.start()
            return
        }
        log("원래 배너 숨기기=\(dismissOriginal)")
        learner.start()
        watcher.onBanner = { [weak self] item, banner in
            // 확인용(--no-banner-read): 배너를 못 읽은 것처럼 해 예비 경로(알림 기록)를 시험한다
            if args.contains("--no-banner-read") { return }
            // 설정에서 이 앱의 알림을 끄면 원래 배너를 그대로 두고 노치에도 띄우지 않는다
            guard AppSettings.appEnabled(item.bundleID) else { return }
            // axQueue에서 불린다. 원래 배너는 여기서 바로 숨기고(접근성 작업), 노치 화면 갱신은 메인 스레드로 넘긴다.
            if let method = optionValues("--dismiss-method").first {
                DispatchQueue.main.async { trialDismiss(banner, method) }
            } else if dismissOriginal {
                dismissBanner(banner)
            }
            DispatchQueue.main.async { self?.noteBanner(item); self?.presentBanner(item) }
        }
        watcher.start()
        // 예비 경로: 배너를 못 읽은 알림도 알림 기록(전체 디스크 접근 필요)에서 받아 띄운다.
        // macOS 버전, 언어, 알림 스타일에 따라 배너 화면 구조가 달라 배너 읽기가 실패해도 알림이 빠지지 않게 한다.
        // 기록은 몇 초 늦게 들어오므로, 같은 알림을 배너로 이미 띄웠으면 건너뛴다.
        records.onItem = { [weak self] item in self?.recordArrived(item) }
        records.start()
        // 진단(--open-nc-test): 메뉴 막대 시계를 눌러 알림 센터 목록을 열고 창 구조를 남긴 뒤 닫는다
        if args.contains("--open-nc-test") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                // 시계 메뉴 막대 항목을 제어 센터, MenuBarAgent, SystemUIServer에서 찾는다(macOS 버전마다 다르다)
                var pids: [pid_t] = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").map(\.processIdentifier)
                pids += NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systemuiserver").map(\.processIdentifier)
                let n = proc_listallpids(nil, 0)
                var all = [pid_t](repeating: 0, count: Int(n) + 32)
                let cnt = proc_listallpids(&all, Int32(all.count * MemoryLayout<pid_t>.size))
                var buf = [CChar](repeating: 0, count: 4096)
                for pid in all.prefix(Int(max(cnt, 0))) where pid > 0 {
                    if proc_pidpath(pid, &buf, UInt32(buf.count)) > 0, String(cString: buf).hasSuffix("/MenuBarAgent") { pids.append(pid) }
                }
                func find(_ el: AXUIElement, _ d: Int, _ seen: inout [String]) -> AXUIElement? {
                    let ident = str(el, kAXIdentifierAttribute) ?? ""
                    if !ident.isEmpty, seen.count < 60 { seen.append(ident) }
                    if ident.lowercased().contains("clock") { return el }
                    guard d < 5 else { return nil }
                    for c in children(el) { if let f = find(c, d + 1, &seen) { return f } }
                    return nil
                }
                var clock: AXUIElement?
                for pid in pids {
                    let app = AXUIElementCreateApplication(pid)
                    var seen: [String] = []
                    let roots = [attr(app, "AXExtrasMenuBar").map { $0 as! AXUIElement }, Optional(app)].compactMap { $0 }
                    for r in roots { if clock == nil { clock = find(r, 0, &seen) } }
                    log("진단: pid \(pid) 식별자들 \(seen.prefix(30))")
                    if clock != nil { break }
                }
                guard let clock else { log("진단: 시계 메뉴 막대 항목을 찾지 못함"); return }
                log("진단: 시계를 눌러 알림 센터 목록 열기 \(result(AXUIElementPerformAction(clock, kAXPressAction as CFString)))")
                axQueue.asyncAfter(deadline: .now() + 2) {
                    self.watcher.debugListCheck()
                    if args.contains("--trace-nc") { self.watcher.dumpWindows("목록 열림") }
                    DispatchQueue.main.async {
                        log("진단: 시계를 다시 눌러 닫기 \(result(AXUIElementPerformAction(clock, kAXPressAction as CFString)))")
                    }
                }
            }
        }
    }

    /// 배너에서 읽은 알림을 노치에 띄운다(메인 스레드).
    // MARK: 알림 받은 기록(같은 알림 거르기)

    struct Delivery { let bundle: String; let title: String; let body: String; let at: Date }
    /// 배너로 띄운 최근 알림(기록 예비 경로에서 같은 알림을 거르는 데 쓴다. 메모리에만, 1분 지나면 버린다)
    private var recentBanners: [Delivery] = []

    private func noteBanner(_ item: NotiItem) {
        let now = Date()
        recentBanners.removeAll { now.timeIntervalSince($0.at) > 60 }
        recentBanners.append(Delivery(bundle: item.bundleID.lowercased(), title: item.title, body: item.body, at: now))
    }

    /// 알림 기록에 새 알림이 들어왔을 때(메인 스레드): 배너로 이미 띄운 알림이 아니면 띄운다
    private func recordArrived(_ item: NotiItem) {
        let key = item.bundleID.lowercased(), now = Date()
        recentBanners.removeAll { now.timeIntervalSince($0.at) > 60 }
        if recentBanners.contains(where: { $0.bundle == key && ($0.title == item.title || $0.body == item.body) }) { return }
        guard AppSettings.appEnabled(item.bundleID) else { return }
        // 집중 모드 중에는 시스템도 배너를 띄우지 않으므로 노치에도 띄우지 않는다
        if focusWatcher.isOn { log("기록 예비 경로: 집중 모드라 띄우지 않음"); return }
        log("기록 예비 경로: 배너로 받지 못한 알림을 기록에서 띄움(\(item.appName))")
        presentBanner(item)
    }

    private func presentBanner(_ item: NotiItem) {
        var item = item
        item.avatar = AvatarStore.shared.avatar(for: item)
        notch.show(item)
        // 사진을 못 찾았으면 0.5, 1.5, 3초 뒤에 다시 찾아 떠 있는 노치에 넣는다.
        guard item.avatar == nil else { return }
        for delay in [0.5, 1.5, 3.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard let img = AvatarStore.shared.lateAvatar(for: item, within: delay + 3) else { return }
                self.notch.setAvatar(img, itemID: item.id)   // 그 알림이 아직 떠 있는 노치에만 들어간다
            }
        }
    }

    private func runDemo() {
        // 데모용 프로필 사진: 색 원에 이름 첫 글자
        func fakeAvatar(_ ch: String, _ color: NSColor) -> NSImage {
            NSImage(size: NSSize(width: 64, height: 64), flipped: false) { r in
                color.setFill(); r.fill()
                let s = NSAttributedString(string: ch, attributes: [
                    .font: NSFont.systemFont(ofSize: 34, weight: .bold), .foregroundColor: NSColor.white])
                let sz = s.size()
                s.draw(at: NSPoint(x: (r.width - sz.width) / 2, y: (r.height - sz.height) / 2))
                return true
            }
        }
        let samples = [
            NotiItem(appName: "카카오톡", bundleID: "com.kakao.KakaoTalkMac", title: "홍길동",
                     subtitle: nil, body: "내일 회의 3시로 옮겨도 될까요?", icon: appIcon("com.kakao.KakaoTalkMac"),
                     avatar: fakeAvatar("홍", .systemTeal)),
            NotiItem(appName: "Discord", bundleID: "com.hnc.Discord", title: "디스코드 친구 (#일반, 채팅)",
                     subtitle: nil, body: "노치 알림 테스트 메시지입니다. 두 줄까지 보이는지 확인하려고 조금 길게 씁니다.",
                     icon: appIcon("com.hnc.Discord")),
            NotiItem(appName: "Discord", bundleID: "com.hnc.Discord", title: "디스코드 친구 (#일반, 채팅)",
                     subtitle: nil, body: ":test: :wave~1:", icon: appIcon("com.hnc.Discord")),
            NotiItem(appName: "카카오톡", bundleID: "com.kakao.KakaoTalkMac", title: "개발팀 프로젝트 공지방",
                     subtitle: nil, body: "오늘 배포는 6시에 진행합니다", icon: appIcon("com.kakao.KakaoTalkMac")),
        ]
        // 디스코드 이모지 판별 확인
        for b in [":test:", ":test: :wave~1:", "😀", "😀 :test:", "안녕 :test:", "ok", "시간 10:30:00"] {
            log("이모지만 있는 본문인가: \"\(b)\" → \(isEmojiOnly(b))")
        }
        // 데모 순서: 음악 → 알림 두 개(이어서) → 볼륨 HUD → 밝기 HUD → 마우스 오버 대시보드 → 음악으로 복귀
        let snapDir = args.firstIndex(of: "--snap").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
        func at(_ t: Double, _ name: String? = nil, _ action: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { action() }
            if let name, let dir = snapDir {
                DispatchQueue.main.asyncAfter(deadline: .now() + t + 1) { self.notch.snapshot(to: "\(dir)/\(name).png") }
            }
        }
        var music = MusicState()
        music.title = "밤편지"; music.artist = "데모 가수"; music.album = "데모 앨범"
        music.playing = true; music.duration = 253; music.elapsed = 61; music.rate = 1; music.timestamp = Date()
        music.bundle = "com.apple.Music"; music.artwork = fakeAvatar("♪", .systemPink)
        // --demo-art <이미지 경로>: 실제 앨범 커버로 확인할 때
        if let path = optionValues("--demo-art").first, let img = NSImage(contentsOfFile: path) { music.artwork = img }
        let demoList = [samples[0], samples[1], samples[3]].enumerated().map { i, s -> NotiItem in
            var s = s
            s.date = Date().addingTimeInterval(-Double(i + 1) * 240)
            return s
        }
        // --demo-empty-list: 대시보드 알림 목록을 비운다("알림 없음" 확인용)
        notch.listProvider = { args.contains("--demo-empty-list") ? [] : demoList }
        // --demo-levels "a,b,c,d,e": 파형에 고정 대역 세기(0~1, 낮은음→높은음 5개)를 계속 넣는다(파형 확인용)
        if let spec = optionValues("--demo-levels").first {
            let values = spec.split(separator: ",").compactMap { Float($0) }
            if values.count == 5 {
                Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                    guard let levels = self?.notch.model.audioLevels else { return }
                    levels.updated = Date()
                    levels.values = values
                }
            }
        }
        if args.contains("--frames-track-select"), let dir = snapDir {
            // 음악 앱에서 다른 곡을 고를 때(크롬 확인, 2026-12-06): 새 제목이 커버 없이 "멈춤"으로 먼저 오고, 0.1초 뒤 커버와 함께 "재생"이 온다
            var picked = music
            picked.title = "고른 곡 제목"; picked.artist = "다른 가수"; picked.artwork = nil; picked.playing = false
            var playing = picked
            playing.playing = true; playing.artwork = fakeAvatar("♫", .systemBlue); playing.timestamp = Date().addingTimeInterval(2.1)
            at(0.5) { self.notch.updateMusic(music) }
            at(1.9) { self.notch.snapshot(to: "\(dir)/before.png") }
            at(2.0) { self.notch.updateMusic(picked) }
            at(2.1) { self.notch.updateMusic(playing) }
            for k in 0..<12 { at(2.0 + 0.07 * Double(k)) { self.notch.snapshot(to: "\(dir)/sel\(k).png") } }
            at(3.5) { self.notch.snapshot(to: "\(dir)/after.png") }
            at(5.5) { self.notch.snapshot(to: "\(dir)/later.png") }
            at(5.8) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-track"), let dir = snapDir {
            // 곡이 바뀌어 곡 정보가 넓어지는 중간 장면을 찍는다(--slow와 함께 쓴다)
            var next = music
            next.title = "다음 곡 제목"; next.artist = "다른 가수"
            // --frames-track-art: 실제처럼 다음 곡은 커버 이미지도 바뀐다
            if args.contains("--frames-track-art") { next.artwork = fakeAvatar("♫", .systemBlue) }
            // --frames-track-noart: 실제처럼 다음 곡 정보가 커버 없이 먼저 들어온다
            if args.contains("--frames-track-noart") { next.artwork = nil }
            // --frames-track-voice: 디스코드 통화에 연결된 채로 곡을 넘긴다(곡 정보가 끝나고 돌아오는 장면까지 찍는다)
            let withVoice = args.contains("--frames-track-voice")
            if withVoice { at(0.3) { self.notch.updateVoice(VoiceState(connected: true, since: Date())) } }
            at(0.5) { self.notch.updateMusic(music) }
            at(1.9) { self.notch.snapshot(to: "\(dir)/before.png") }
            at(2.0) { self.notch.updateMusic(next) }
            let span = 0.4 * animScale
            let count = Int(optionValues("--frame-count").first ?? "") ?? 8
            for k in 0..<count {
                at(2.0 + span * Double(k) / Double(count - 1)) { self.notch.snapshot(to: "\(dir)/track\(k).png") }
            }
            if withVoice {
                // 곡 정보(3초)가 끝나고 음악과 디스코드를 함께 보이는 표시로 돌아오는 장면
                for k in 0..<count {
                    at(5.0 + span * Double(k) / Double(count - 1)) { self.notch.snapshot(to: "\(dir)/back\(k).png") }
                }
                at(6.5) { self.notch.snapshot(to: "\(dir)/after.png") }
                at(7.0) { NSApp.terminate(nil) }
            } else {
                at(2.0 + span + 1.0) { NSApp.terminate(nil) }
            }
            return
        }
        if args.contains("--frames-voice"), let dir = snapDir {
            // 디스코드 보이스: 연결(인라인), 마이크 음소거(잠깐 먼저 보임), 헤드셋 음소거, 대시보드 카드를 찍는다
            let since = Date().addingTimeInterval(-(12 * 60 + 34))   // 통화 시간 표시 확인용: 12분 34초 전에 연결
            at(0.5) { self.notch.updateVoice(VoiceState(connected: true, since: since)) }
            at(1.5) { self.notch.snapshot(to: "\(dir)/v1-connected.png") }
            at(1.8) { self.notch.updateVoice(VoiceState(connected: true, muted: true, since: since)) }
            at(2.6) { self.notch.snapshot(to: "\(dir)/v2-muted.png") }
            at(2.8) { self.notch.updateVoice(VoiceState(connected: true, muted: true, deafened: true, since: since)) }
            at(3.6) { self.notch.snapshot(to: "\(dir)/v3-deafened.png") }
            at(4.0) { self.notch.updateMusic(music) }
            for k in 0..<6 { at(4.0 + 0.06 * Double(k)) { self.notch.snapshot(to: "\(dir)/mv\(k).png") } }
            at(4.9) { self.notch.snapshot(to: "\(dir)/v4-music-voice.png") }
            at(5.0) { self.notch.updateVoice(VoiceState(connected: true, muted: false, since: since)) }
            at(5.6) { self.notch.snapshot(to: "\(dir)/v5-music-voice-unmuted.png") }
            at(5.8) { self.notch.simulateHover(true) }
            at(7.0) { self.notch.snapshot(to: "\(dir)/v6-dashboard.png") }
            at(7.3) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-emoji"), let dir = snapDir {
            // fn 이모지 패널이 열리는 장면과 열린 모습을 찍는다
            at(0.5) { self.notch.updateMusic(music) }
            at(1.0) { self.notch.toggleEmoji() }
            for k in 0..<6 { at(1.0 + 0.08 * Double(k)) { self.notch.snapshot(to: "\(dir)/e\(k).png") } }
            at(2.0) { self.notch.snapshot(to: "\(dir)/open.png") }
            at(2.2) { self.notch.model.emojiQuery = "하트" }
            at(2.8) { self.notch.snapshot(to: "\(dir)/search.png") }
            at(3.0) { self.notch.model.emojiQuery = "" }
            at(3.6) { self.notch.toggleEmoji() }
            at(4.4) { self.notch.snapshot(to: "\(dir)/closed.png") }
            at(4.6) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-focus"), let dir = snapDir {
            // 방해금지가 켜지고(빈 노치에서 펼쳐짐) 떠 있는 동안 꺼지는 장면, 대시보드에서 켜지는 장면을 찍는다
            at(1.0) { self.notch.showHUD(HUDState(kind: .focus, level: 0, focusOn: true, symbol: "moon.fill")) }
            at(1.6) { self.notch.snapshot(to: "\(dir)/f1-on.png") }
            at(1.8) { self.notch.showHUD(HUDState(kind: .focus, level: 0, focusOn: false, symbol: "moon.fill")) }
            at(2.4) { self.notch.snapshot(to: "\(dir)/f2-off.png") }
            at(4.0) { self.notch.updateMusic(music); self.notch.simulateHover(true) }
            at(5.0) { self.notch.showHUD(HUDState(kind: .focus, level: 0, focusOn: true, symbol: "bed.double.fill")) }
            at(5.6) { self.notch.snapshot(to: "\(dir)/f3-dash-on.png") }
            at(6.0) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-vol-symbol"), let dir = snapDir {
            // 볼륨이 작은 단계에서 큰 단계로 넘어갈 때 스피커 아이콘이 바뀌는 중간 장면을 찍는다
            at(1.0) { self.notch.showHUD(HUDState(kind: .volume, level: 0.3)) }
            at(1.8) { self.notch.showHUD(HUDState(kind: .volume, level: 0.7)) }
            for k in 0..<8 {
                at(1.8 + 0.05 * Double(k)) { self.notch.snapshot(to: "\(dir)/v\(k).png") }
            }
            at(2.4) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-level-ends"), let dir = snapDir {
            // 볼륨 최대·밝기 최소·볼륨 중간에서 막대 캡슐을 찍는다(최대·최소면 캡슐 하나만 남아야 한다)
            at(1.0) { self.notch.showHUD(HUDState(kind: .volume, level: 1)) }
            at(1.6) { self.notch.snapshot(to: "\(dir)/e1-volume-max.png") }
            at(2.0) { self.notch.showHUD(HUDState(kind: .brightness, level: 0)) }
            at(2.6) { self.notch.snapshot(to: "\(dir)/e2-brightness-min.png") }
            at(3.0) { self.notch.showHUD(HUDState(kind: .volume, level: 0.5)) }
            at(3.6) { self.notch.snapshot(to: "\(dir)/e3-volume-mid.png") }
            at(4.0) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-stress"), let dir = snapDir {
            // 자체 점검(겹친 동작): 전환이 끝나기 전에 다음 일이 잇달아 오는 장면. 0.04초마다 찍어 모양이 깨지는지 본다.
            var b = music; b.title = "다음 곡 제목"; b.artist = "다른 가수"
            var c = music; c.title = "세 번째 곡"; c.artist = "또 다른 가수"
            let since = Date()
            at(0.5) { self.notch.updateMusic(music) }
            at(0.8) { self.notch.show(samples[3]) }
            at(0.9) { self.notch.showHUD(HUDState(kind: .volume, level: 0.5)) }
            at(1.0) { self.notch.updateMusic(b) }
            at(1.1) { self.notch.showHUD(HUDState(kind: .brightness, level: 0.3)) }
            at(1.2) { self.notch.show(samples[2]) }
            at(1.3) { self.notch.updateVoice(VoiceState(connected: true, since: since)) }
            at(1.45) { self.notch.showHUD(HUDState(kind: .input, level: 0, glyph: "A")) }
            at(1.6) { self.notch.updateMusic(c) }
            at(1.7) { self.notch.updateVoice(VoiceState(connected: true, muted: true, since: since)) }
            at(1.8) { self.notch.show(samples[3]) }
            at(2.0) { self.notch.updateVoice(VoiceState()) }
            at(2.1) { self.notch.showHUD(HUDState(kind: .focus, level: 0, focusOn: true, symbol: "moon.fill")) }
            for k in 0..<70 { at(0.8 + 0.04 * Double(k)) { self.notch.snapshot(to: String(format: "\(dir)/s%03d.png", k)) } }
            at(3.8) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-stress-dash"), let dir = snapDir {
            // 자체 점검(겹친 동작): 대시보드가 열리는 동안과 열린 동안 알림, 볼륨, 곡 바뀜, 통화가 오고, 닫히는 중에 또 알림이 오는 장면
            var b = music; b.title = "다음 곡 제목"; b.artist = "다른 가수"
            at(0.5) { self.notch.updateMusic(music) }
            at(1.0) { self.notch.simulateHover(true) }
            at(1.05) { self.notch.show(samples[3]) }
            at(1.1) { self.notch.showHUD(HUDState(kind: .volume, level: 0.6)) }
            at(1.2) { self.notch.updateMusic(b) }
            at(1.3) { self.notch.updateVoice(VoiceState(connected: true, since: Date())) }
            for k in 0..<6 { at(1.75 + 0.04 * Double(k)) { self.notch.snapshot(to: "\(dir)/open\(k).png") } }
            at(2.0) { self.notch.simulateHover(false) }
            at(2.4) { self.notch.show(samples[2]) }   // 닫히는 중(마우스가 벗어나고 0.3초 뒤부터 닫힘)
            for k in 0..<25 { at(2.9 + 0.04 * Double(k)) { self.notch.snapshot(to: String(format: "\(dir)/after%02d.png", k)) } }
            at(4.0) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-dash-noti"), let dir = snapDir {
            // 대시보드가 열린 채 긴 알림(카카오톡)이 오는 장면: 대시보드 폭이 그대로인지 본다
            at(0.5) { self.notch.updateMusic(music) }
            at(1.0) { self.notch.simulateHover(true) }
            at(2.0) { self.notch.snapshot(to: "\(dir)/a-before.png") }
            at(2.2) { self.notch.show(samples[3]) }
            at(3.0) { self.notch.snapshot(to: "\(dir)/b-noti.png") }
            at(3.2) { self.notch.simulateHover(false) }
            at(4.2) { self.notch.snapshot(to: "\(dir)/c-closed.png") }
            at(4.4) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-dash-hud"), let dir = snapDir {
            // 대시보드가 열린 채 볼륨 HUD(또는 --frames-dash-input이면 한/A)가 떴다가 사라지는 장면을 찍는다
            let input = args.contains("--frames-dash-input")
            at(0.5) { self.notch.updateMusic(music) }
            at(1.0) { self.notch.simulateHover(true) }
            at(2.0) { self.notch.snapshot(to: "\(dir)/a-before.png") }
            at(2.2) { self.notch.showHUD(input ? HUDState(kind: .input, level: 0, glyph: "A")
                                                : HUDState(kind: .volume, level: 0.5)) }
            for k in 0..<8 { at(2.2 + 0.05 * Double(k)) { self.notch.snapshot(to: "\(dir)/h\(k).png") } }
            at(3.0) { self.notch.snapshot(to: "\(dir)/b-shown.png") }   // 다 나타난 모습
            at(4.4) { self.notch.snapshot(to: "\(dir)/c-after.png") }
            at(4.6) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-hover"), let dir = snapDir {
            // 마우스를 올렸을 때 움찔하며 커지는 장면(알림 센터는 열지 않고 반응만): 빈 모양, 음악이 뜬 모양
            func hover(_ t: Double, _ tag: String) {
                at(t) { self.notch.simulateHoverOnly(true) }
                for (i, dt) in [0.0, 0.05, 0.1, 0.2, 0.4].enumerated() { at(t + dt) { self.notch.snapshot(to: "\(dir)/\(tag)\(i).png") } }
                at(t + 0.6) { self.notch.simulateHoverOnly(false) }
                at(t + 1.0) { self.notch.snapshot(to: "\(dir)/\(tag)-out.png") }
            }
            hover(1.0, "idle")
            at(2.5) { self.notch.updateMusic(music) }
            hover(3.5, "music")
            at(5.0) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-noti-sizes"), let dir = snapDir {
            // 알림 크기 규격(작음, 보통)과 넘쳐서 줄인 알림을 한 장씩 찍는다(규격 설명용, 2026-12-07)
            let items = [("com.kakao.KakaoTalkMac", "카카오톡", "홍길동", "내일 봐요"),
                         ("com.hnc.Discord", "Discord", "친구 (#일반)", "안녕"),
                         ("com.hnc.Discord", "Discord", "디스코드 친구 (#일반, 채팅)", "노치 알림 테스트 메시지입니다"),
                         ("com.hnc.Discord", "Discord", "디스코드 친구 (#일반, 채팅)", "노치 알림 테스트 메시지입니다. 조금 길게 씁니다")]
            for (i, s) in items.enumerated() {
                let t = 1.0 + Double(i) * 2.0
                at(t) { self.notch.show(NotiItem(appName: s.1, bundleID: s.0, title: s.2, subtitle: nil, body: s.3, icon: appIcon(s.0))) }
                at(t + 1.2) { self.notch.snapshot(to: "\(dir)/size\(i).png") }
            }
            at(9.5) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-inline"), let dir = snapDir {
            // 빈 노치에서 음악 인라인이 펼쳐지는 장면과, 음악이 사라져 다시 접히는 장면을 찍는다(--slow와 함께 쓴다)
            let span = 0.36 * animScale
            at(2.0) { self.notch.updateMusic(music) }
            at(2.0 + span + 1.0) { self.notch.updateMusic(MusicState()) }
            for k in 0..<8 {
                let dt = span * Double(k) / 7
                at(2.0 + dt) { self.notch.snapshot(to: "\(dir)/in\(k).png") }
                at(2.0 + span + 1.0 + dt) { self.notch.snapshot(to: "\(dir)/sw\(k).png") }
            }
            at(2.0 + 2 * span + 2.0) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-hud"), let dir = snapDir {
            // 볼륨 HUD가 펼쳐지는 장면과, 떠 있는 동안 밝기 HUD로 바뀌는 장면을 찍는다(--slow 2와 함께 쓴다).
            // --frames-hud-music이면 음악 인라인이 떠 있는 상태에서 시작한다.
            if args.contains("--frames-hud-music") { at(0.5) { self.notch.updateMusic(music) } }
            let span = 0.4 * animScale
            at(2.0) { self.notch.showHUD(HUDState(kind: .volume, level: 0.62)) }
            at(2.0 + span + 0.3) { self.notch.showHUD(HUDState(kind: .brightness, level: 0.35)) }
            for k in 0..<8 {
                let dt = span * Double(k) / 7
                at(2.0 + dt) { self.notch.snapshot(to: "\(dir)/in\(k).png") }
                at(2.0 + span + 0.3 + dt) { self.notch.snapshot(to: "\(dir)/sw\(k).png") }
            }
            at(2.0 + 2 * span + 1.0) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-input"), let dir = snapDir {
            // 한/A 표시가 빈 노치에서 펼쳐지는 장면과, 떠 있는 동안 한→A로 바뀌는 장면을 찍는다(--slow와 함께 쓴다).
            // --frames-input-music이면 음악 인라인이 떠 있는 상태에서 시작한다.
            if args.contains("--frames-input-music") { at(0.5) { self.notch.updateMusic(music) } }
            let span = 0.4 * animScale
            at(0.3) { self.notch.setInitialInputGlyph("A") }
            at(2.0) { self.notch.showHUD(HUDState(kind: .input, level: 0, glyph: "한")) }
            at(2.0 + span + 0.3) { self.notch.showHUD(HUDState(kind: .input, level: 0, glyph: "A")) }  // --slow 4 이하에서는 떠 있는 동안 바뀐다
            for k in 0..<8 {
                let dt = span * Double(k) / 7
                at(2.0 + dt) { self.notch.snapshot(to: "\(dir)/in\(k).png") }
                at(2.0 + span + 0.3 + dt) { self.notch.snapshot(to: "\(dir)/sw\(k).png") }
            }
            // 마지막 입력 뒤 1.5초에 사라진다: 사라지는 장면도 찍는다
            let outAt = 2.0 + span + 0.3 + 1.5
            for k in 0..<8 {
                at(outAt + span * Double(k) / 7) { self.notch.snapshot(to: "\(dir)/out\(k).png") }
            }
            at(outAt + span + 1.0) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames"), let dir = snapDir {
            // 대시보드가 열리고 닫히는 중간 장면을 찍는다(--slow와 함께 쓴다).
            // --frames-idle이면 음악 없이 빈 노치에서 연다.
            if !args.contains("--frames-idle") { at(0.5) { self.notch.updateMusic(music) } }
            let span = 0.8 * animScale
            at(2.0) { self.notch.simulateHover(true) }
            at(2.0 + span + 1.5) { self.notch.simulateHover(false) }
            for k in 0..<10 {
                let dt = span * Double(k) / 9
                at(2.0 + dt) { self.notch.snapshot(to: "\(dir)/open\(k).png") }
                // 닫힘은 마우스가 벗어나고 0.3초 뒤에 시작한다
                at(2.0 + span + 1.5 + 0.3 + dt) { self.notch.snapshot(to: "\(dir)/close\(k).png") }
            }
            at(2.0 + 2 * span + 3.5) { NSApp.terminate(nil) }
            return
        }
        at(0.5, "d1-music") { self.notch.updateMusic(music) }
        // 곡 넘김: 잠깐 넓어지며 제목·가수를 보인다
        var next = music
        next.title = "아주 긴 노래 제목이 들어가면 어떻게 될까"; next.artist = "꽤 긴 가수 이름 테스트"
        next.elapsed = 0; next.timestamp = Date()
        at(1.3, "d1b-track") { self.notch.updateMusic(next) }
        at(2.5, "d2-kakao") { self.notch.show(samples[3]) }
        at(4.5, "d3-discord") { self.notch.show(samples[2]) }
        at(6.5, "d4-volume") { self.notch.showHUD(HUDState(kind: .volume, level: 0.62)) }
        at(7.0) { self.notch.showHUD(HUDState(kind: .volume, level: 0.69)) }
        at(7.6, "d4b-muted") { self.notch.showHUD(HUDState(kind: .volume, level: 0.69, muted: true)) }
        at(9.0, "d5-brightness") { self.notch.showHUD(HUDState(kind: .brightness, level: 0.35)) }
        at(10.1, "d5b-input-ko") { self.notch.showHUD(HUDState(kind: .input, level: 0, glyph: "한")) }
        at(11.3, "d5c-input-en") { self.notch.showHUD(HUDState(kind: .input, level: 0, glyph: "A")) }
        at(13.0, "d6-dashboard") { self.notch.simulateHover(true) }
        at(14.5) { self.notch.simulateHover(false) }
        at(16.5, "d7-back-to-music") {}
        at(19.0) { NSApp.terminate(nil) }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
