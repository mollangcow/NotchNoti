// CenterList.swift: 알림 센터 목록(대시보드용)

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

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
