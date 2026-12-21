// CenterList.swift: 알림 센터 목록(대시보드용)

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

// MARK: - 알림 센터 목록(대시보드용)

/// 알림 센터에 지금 남아 있는 받는 앱(카카오톡, 디스코드, 모든 앱 알림을 켜면 그 밖의 앱) 알림을 최신순으로 읽는다(전체 디스크 접근 권한 필요).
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

    /// 알림 센터에 알림이 남아 있는 그 밖의 앱을 설정의 앱 목록에 더한다(앱을 켤 때, 모든 앱 알림을 켤 때).
    /// macOS에서 배너를 끈 앱은 배너 감시로는 목록에 오르지 않아서다(2026-12-21 시놀로지).
    func noteApps() {
        guard NotiSources.allAppsOn, connect() else { return }
        var idents: [String] = []
        query(db, "SELECT DISTINCT a.identifier FROM record r JOIN app a ON a.app_id = r.app_id") { st in idents.append(colText(st, 0)) }
        for ident in idents { NotiSources.noteSeen(NotiSources.canonicalID(ident)) }
    }

    func items(limit: Int = 30) -> [NotiItem]? {
        guard connect() else { return nil }
        // 모든 앱 알림을 켜면 받는 앱(NotiSources.accepts)을 모두 읽는다. 시스템 알림, 끈 앱의 기록이 앞을 차지할 수 있어
        // 넉넉히 읽고 걸러서 limit개를 채운다.
        let all = NotiSources.allAppsOn
        let ids = targets.map { "'\($0.bundleID.lowercased())'" }.joined(separator: ",")
        let filter = all ? "" : "WHERE lower(a.identifier) IN (\(ids))"
        var out: [NotiItem] = []
        query(db, """
            SELECT a.identifier, r.data, r.delivered_date, r.rec_id FROM record r JOIN app a ON a.app_id = r.app_id
            \(filter) ORDER BY r.delivered_date DESC LIMIT \(all ? limit * 8 : limit)
            """) { st in
            guard out.count < limit else { return }
            let ident = colText(st, 0)
            let target = targets.first(where: { $0.bundleID.lowercased() == ident.lowercased() })
            // 알림 기록의 식별자는 소문자라 실제 번들 ID로 바꿔 둔다(배너로 받은 알림과 같은 묶음이 되게, 도우미는 바깥 앱으로)
            let bundle = target?.bundleID ?? NotiSources.canonicalID(ident)
            guard target != nil || (all && NotiSources.accepts(bundle)),
                  let data = colData(st, 1),
                  let p = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let req = p["req"] as? [String: Any] else { return }
            let appName = target?.names.first ?? NotiSources.displayName(bundle)
            if target == nil { NotiSources.noteSeen(bundle) }   // 알림 센터에 남아 있는 앱도 설정의 앱 목록에 더한다
            let title = (req["titl"] as? String).map(clean) ?? appName
            let sub = (req["subt"] as? String).map(clean).flatMap { $0.isEmpty ? nil : $0 }
            let body = (req["body"] as? String).map(clean) ?? ""
            var avatar: NSImage?
            if let pat = (req["atta"] as? [[String: Any]])?.first?["pat"] as? String {
                avatar = NSImage(contentsOfFile: attachmentPath(pat))
            }
            avatar = avatar ?? AvatarStore.shared.remembered(bundle: bundle, title: title)
            // delivered_date는 2001-01-01 기준 초
            let delivered = sqlite3_column_double(st, 2)
            out.append(NotiItem(id: "rec-\(sqlite3_column_int64(st, 3))",
                                appName: appName, bundleID: bundle, title: title, subtitle: sub, body: body,
                                icon: appIcon(bundle), avatar: avatar,
                                date: delivered > 0 ? Date(timeIntervalSinceReferenceDate: delivered) : Date()))
        }
        return out
    }
}
