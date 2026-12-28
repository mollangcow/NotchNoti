// RecordWatcher.swift: 알림 기록 감시

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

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
        if LaunchOptions.traceDb {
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
            guard let target = targets.first(where: { $0.bundleID.lowercased() == ident.lowercased() }) else {
                // 그 밖의 앱: 노치에 띄우지는 않지만(배너 예비 경로는 고정 대상에만) 설정의 앱 목록에는 더한다.
                // macOS에서 배너를 끈 앱(알림 센터에만 남김)은 배너가 없어 배너 감시로는 목록에 오르지 않는다(2026-12-21 시놀로지).
                if NotiSources.notiOn {
                    log("새 기록 \(id): 그 밖의 앱 \(ident) (알림 센터 \(NotiSources.rule(NotiSources.canonicalID(ident)).inCenter))")
                    NotiSources.noteSeen(NotiSources.canonicalID(ident))
                }
                return
            }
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
