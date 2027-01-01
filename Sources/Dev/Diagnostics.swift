// Diagnostics.swift: 확인용, 진단용 실행 옵션(--probe-*, --settings-snap, --open-nc-test 등).
// 앱의 평소 동작에는 쓰이지 않는다. 알림 내용, 이름은 남기지 않고 글자 수나 구조만 남긴다.

import Cocoa
import ApplicationServices
import SQLite3
import ScriptingBridge
import SwiftUI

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

extension AppDelegate {
    /// 진단 옵션 하나를 처리했으면(앱이 평소대로 시작하지 않고 끝나야 하면) true
    func runDiagnosticOption() -> Bool {
        if let path = LaunchOptions.calcSnap.first { calcSnap(path); return true }
        if let what = LaunchOptions.captureSnap.first { captureSnap(what); return true }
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
            return true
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
            return true
        }
        if args.contains("--probe-ncprefs") {
            // 진단: macOS 알림 설정이 어디에 어떤 모양으로 있는지 본다(카카오톡, 디스코드 항목의 키와 숫자·참거짓 값만, 글자는 길이만)
            let path = usernotedDir + "/Library/Preferences/group.com.apple.usernoted.plist"
            guard let data = FileManager.default.contents(atPath: path),
                  let root = try? PropertyListSerialization.propertyList(from: data, format: nil) else {
                log("알림 설정 진단: \(path)를 읽지 못함"); NSApp.terminate(nil); return true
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
            return true
        }
        if args.contains("--probe-db") {
            probeDB()
            NSApp.terminate(nil)
            return true
        }
        if args.contains("--probe-discord") {
            probeDiscord()
            NSApp.terminate(nil)
            return true
        }
        if let secs = optionValues("--probe-spotify-repeat").first.flatMap(Double.init) {
            // 진단: 스포티파이의 셔플, 반복 상태를 secs초 동안 0.5초마다 본다. "재생하기" 메뉴의 셔플(⌘S), 반복(⌘R) 항목
            // (제목, 체크 표시, 켜짐)과 AppleScript 값(shuffling, repeating)을 바뀔 때만 적는다. 다른 메뉴와 곡 정보는 적지 않는다.
            guard let sp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").first else {
                log("진단: 스포티파이가 실행 중이 아님"); NSApp.terminate(nil); return true
            }
            let ax = AXUIElementCreateApplication(sp.processIdentifier)
            let sb = SBApplication(bundleIdentifier: "com.spotify.client")
            var last = ""
            let end = Date().addingTimeInterval(secs)
            Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { t in
                var parts: [String] = []
                if let bar = attr(ax, kAXMenuBarAttribute).map({ $0 as! AXUIElement }) {
                    for top in children(bar) { for menu in children(top) { for item in children(menu) {
                        let key = str(item, "AXMenuItemCmdChar") ?? ""
                        let mods = (attr(item, "AXMenuItemCmdModifiers") as? NSNumber)?.intValue ?? -1
                        guard mods == 0, key == "S" || key == "R" else { continue }
                        let mark = str(item, "AXMenuItemMarkChar") ?? ""
                        let on = (attr(item, kAXEnabledAttribute) as? Bool) ?? false
                        parts.append("메뉴 ⌘\(key) \(str(item, kAXTitleAttribute) ?? "-") 표시=\(mark.isEmpty ? "없음" : mark) 켜짐=\(on)")
                    } } }
                }
                let rep = (sb?.value(forKey: "repeating") as? NSNumber).map { $0.boolValue ? "켬" : "끔" } ?? "못 읽음"
                let shu = (sb?.value(forKey: "shuffling") as? NSNumber).map { $0.boolValue ? "켬" : "끔" } ?? "못 읽음"
                parts.append("AppleScript 반복=\(rep) 셔플=\(shu)")
                let line = parts.joined(separator: " | ")
                if line != last { log("스포티파이 상태: " + line); last = line }
                if Date() > end { t.invalidate(); NSApp.terminate(nil) }
            }
            return true   // 노치는 띄우지 않고 타이머가 끝나면 끝낸다
        }
        if args.contains("--probe-list") {
            // 진단: 알림 목록을 두 번 읽어 식별자가 같은지(같은 줄로 인식되는지) 본다
            let a = notifications.centerList.items() ?? [], b = notifications.centerList.items() ?? []
            log("목록 확인: 첫 번째 \(a.count)개, 두 번째 \(b.count)개, 식별자 같음=\(a.map(\.id) == b.map(\.id)) 예: \(a.prefix(3).map(\.id))")
            NSApp.terminate(nil)
            return true
        }
        return false
    }

    /// 확인용(--voice-cycle): 8초 뒤 디스코드 제어를 끄고 3초 뒤 다시 켠다(설정에서 껐다 켜기와 같은 길, 디스코드 버튼은 누르지 않는다)
    func voiceCycleCheck() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            log("확인: 디스코드 제어 끄기"); self?.voice.discordVoice.stop()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                log("확인: 디스코드 제어 다시 켜기"); self?.voice.discordVoice.start()
            }
        }
    }

    /// 확인용(--settings-snap <파일>): 설정 창을 열어 찍고 끝낸다
    func snapSettings(to path: String) {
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

    /// 진단(--open-nc-test): 메뉴 막대 시계를 눌러 알림 센터 목록을 열고 창 구조를 남긴 뒤 닫는다
    func openNCTest() {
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
                self.notifications.watcher.debugListCheck()
                if args.contains("--trace-nc") { self.notifications.watcher.dumpWindows("목록 열림") }
                DispatchQueue.main.async {
                    log("진단: 시계를 다시 눌러 닫기 \(result(AXUIElementPerformAction(clock, kAXPressAction as CFString)))")
                }
            }
        }
    }
}

extension AppDelegate {
    /// 확인용 --calc-snap <화면 그림> --snap <폴더> [--calc-pick 0,1]: 그림의 숫자를 읽고, 고른 두 숫자를 더하는 단계를 찍는다
    fileprivate func calcSnap(_ path: String) {
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(src, 0, nil),
              let dir = optionValues("--snap").first else { NSApp.terminate(nil); return }
        let size = CGSize(width: 1512, height: CGFloat(image.height) * 1512 / CGFloat(image.width))
        let island = LaunchOptions.fakeNoNotch
        let place = CalcPlace(screenID: "", size: size, notch: island ? CGSize(width: 90, height: 24) : CGSize(width: 186, height: 38), hasNotch: !island, topGap: island ? 3 : 0)
        let s = CalcSession(image: image, place: place), p = CalcPanel(session: s, frame: CGRect(origin: CGPoint(x: 40, y: 40), size: size))
        p.level = .normal
        p.orderBack(nil)
        func snap(_ name: String) {
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            guard let v = p.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
        }
        snap("0-reading")
        let t = Date(), list = NumberReader.read(image)
        log("계산기 확인: 숫자 \(list.count)개, \(String(format: "%.2f", Date().timeIntervalSince(t)))초")
        s.found(list.sorted { ($0.box.minY, $0.box.minX) < ($1.box.minY, $1.box.minX) })
        snap("1-numbers")
        let pick = (optionValues("--calc-pick").first ?? "0,1").split(separator: ",").compactMap { Int($0) }
        for (k, i) in pick.enumerated() {
            s.pick(i)
            snap("\(2 + k * 2)-pick")
            if k < pick.count - 1 { s.press(.add); snap("\(3 + k * 2)-op") }
        }
        NSApp.terminate(nil)
    }
}

extension AppDelegate {
    /// 확인용 --capture-snap: 다른 프로그램이 띄운 창 안에서 범위를 고르고, 스크롤이 멈추면 완료, 다듬기, 저장(목록에 copy나 delete가 있으면 복사나 삭제)까지 한다.
    /// 그림은 --snap 폴더에만 쓰고 클립보드는 건드리지 않는다. fail이 있으면 파일을 쓰지 못한 때를 흉내 낸다
    fileprivate func captureSnap(_ what: String) {
        let v = what.split(separator: ",").map(String.init), stop = { NSApp.terminate(nil) }
        guard v.count >= 2, let mode = CaptureMode(rawValue: v[0]), let id = CGWindowID(v[1]), let dir = optionValues("--snap").first,
              let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]])?.first,
              let d = info[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d),
              let screen = NSScreen.screens.first(where: { s in
                  let n = (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
                  return CGDisplayBounds(n).contains(CGPoint(x: r.midX, y: r.midY))
              }) else { log("스크롤 캡처 확인: 창이 없음"); stop(); return }
        let n = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        let local = r.offsetBy(dx: -CGDisplayBounds(n).minX, dy: -CGDisplayBounds(n).minY)
        let from = v.contains("other") ? NSScreen.screens.first { $0 != screen } ?? screen : screen
        let place = CalcPlace(screenID: ScreenInfo.id(from), size: from.frame.size, notch: .zero, hasNotch: false, topGap: 3)
        let f = CaptureFeature(notch: notch, output: CaptureOutput(copy: { png, w, h in
            try? png.write(to: URL(fileURLWithPath: "\(dir)/result.png"))
            log("스크롤 캡처 확인: 클립보드 \(w)×\(h)")
        }, write: { png in
            if v.contains("fail") { return false }
            log("스크롤 캡처 확인: 파일")
            return (try? png.write(to: URL(fileURLWithPath: "\(dir)/file.png"))) != nil
        }, ask: { _ in log("스크롤 캡처 확인: 저장할 곳을 물음, 덮개와 카드 \(NSApp.windows.filter { $0.isVisible && ($0 is CapturePanel || $0 is CaptureCardPanel) }.count)개") }), openSettings: { log("스크롤 캡처 확인: 화면 녹화 권한이 없음") })
        func snap(_ name: String) {
            for (k, p) in NSApp.windows.enumerated() where p.isVisible && (p is CapturePanel || p is CaptureCardPanel) {
                guard let v = p.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name)-\(p is CapturePanel ? "덮개" : "카드")\(k).png"))   // 번역 안 함: 확인용 파일 이름
            }
        }
        _ = f.handle(.capture(place))
        guard let s = f.session(on: ScreenInfo.id(screen)), let first = f.session else { stop(); return }
        func wait(_ t: Double) { RunLoop.main.run(until: Date().addingTimeInterval(t)) }
        let before = s.mode
        first.mode = mode
        log("스크롤 캡처 확인: 시작 \(ScreenInfo.name(first.place.screenID)), 고르는 화면 \(ScreenInfo.name(s.place.screenID)), 방식이 함께 바뀜 \(s.mode == mode)")
        s.hover = s.window(at: CGPoint(x: local.midX, y: local.midY))
        if animScale > 1, mode == .window, let w = s.hover {   // 느리게 볼 때: 범위 버튼과 창 표시가 옮겨 가는 모습
            wait(1)
            withAnimation(quickAnim) { s.mode = .screen }; wait(0.3 * animScale + 0.5)
            withAnimation(quickAnim) { s.mode = .window }; s.hover = CaptureSession.Window(id: 0, frame: w.frame.offsetBy(dx: 900, dy: -300)); wait(0.3 * animScale + 0.5)
            s.hover = w; wait(0.12 * animScale + 0.5)
        }
        wait(0.4); snap("1-pick")
        if mode == .area { s.dragged(from: CGPoint(x: local.minX + 180, y: local.minY + 60), to: CGPoint(x: local.maxX - 60, y: local.maxY - 60)) }
        s.released(at: CGPoint(x: local.midX, y: local.midY))
        log("스크롤 캡처 확인: 고른 뒤 남은 덮개 \(NSApp.windows.filter { $0.isVisible && $0 is CapturePanel }.count)개")
        var last = 0, since = Date(), shot = false
        let limit = Date().addingTimeInterval(20)
        while f.session === s, Date() < limit {
            wait(0.1)
            if s.length != last { last = s.length; since = Date() }
            if s.scrolled, !shot { wait(1); snap("2-record"); shot = true; since = Date() }
            if s.scrolled, Date().timeIntervalSince(since) > 0.8 { break }
        }
        log("스크롤 캡처 확인: 단계 \(s.phase), 길이 \(s.length)")
        s.finish(); wait(2); snap("3-trim")
        s.cut.move(top: s.upward, to: s.upward ? s.cut.top + 900 : s.cut.bottom - 900, height: s.image?.height ?? 0)
        wait(0.3); snap("4-cut")
        if v.contains("delete") { _ = s.key(53) } else if v.contains("copy") { s.save(file: false) } else { _ = s.key(36) }
        wait(0.9); snap("5-saved"); wait(1.5)
        log("스크롤 캡처 확인: 닫힘 \(f.session == nil)")
        AppSettings.captureMode = before
        stop()
    }
}
