// Avatars.swift: 보낸 사람 프로필 사진 찾기와 배우기

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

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
        guard let names = try? fm.contentsOfDirectory(atPath: folder) else { return "읽을 수 없음" }   // 번역 안 함: 진단 로그
        let now = Date()
        return names.map { n in
            let a = try? fm.attributesOfItem(atPath: folder + "/" + n)
            let c = (a?[.creationDate] as? Date) ?? .distantPast
            return "\(n.prefix(8))… \(Int(now.timeIntervalSince(c)))초 전"   // 번역 안 함: 진단 로그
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
