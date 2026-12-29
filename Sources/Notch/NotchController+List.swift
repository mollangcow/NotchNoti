// NotchController+List.swift: 노치 제어 중 알림 센터의 알림 목록(모으기, 지우기, 묶음, 눌러서 앱 열기)

import Cocoa
import SwiftUI

extension NotchController {
    // MARK: 알림 목록

    /// "모두 지우기"를 누른 시각. 이 시각 이전에 온 알림은 대시보드 목록에 보이지 않는다(앱을 다시 켜도 유지).
    /// macOS 알림 센터의 알림 자체를 지우지는 않는다(다른 앱이 지울 공식 방법이 없다).
    var clearedBefore: Date {
        // 데모는 실제 앱에서 지운 기록을 읽지도 남기지도 않는다(2026-12-29: 점검 중에 모두 지우기를 누르자 데모 목록도 비었다)
        get { demoMode ? .distantPast : UserDefaults.standard.object(forKey: SettingKey.clearedBefore.rawValue) as? Date ?? .distantPast }
        set { if !demoMode { UserDefaults.standard.set(newValue, forKey: SettingKey.clearedBefore.rawValue) } }
    }

    func clearAll() {
        clearedBefore = Date()
        log("알림 목록: 모두 지우기(\(model.notifications.count)개)")
        withAnimation(.easeInOut(duration: 0.25)) { model.notifications = [] }
    }

    /// 하나씩 지운 알림(앱|보낸 사람|본문, 받은 시각). 같은 내용이라도 받은 시각이 30초 넘게 다르면 다른 알림으로 본다.
    /// 앱을 다시 켜도 유지하고, 이틀 지난 기록은 버린다.
    var dismissed: [(sig: String, date: Date)] {
        get {
            guard !demoMode else { return [] }
            let raw = UserDefaults.standard.array(forKey: SettingKey.dismissedNotifications.rawValue) as? [[String: Any]] ?? []
            return raw.compactMap { d in
                guard let s = d["sig"] as? String, let t = d["date"] as? Date else { return nil }
                return (s, t)
            }
        }
        set {
            guard !demoMode else { return }   // 데모의 가짜 알림이 실제 기록에 남지 않게
            let cutoff = Date().addingTimeInterval(-2 * 86400)
            let raw = newValue.filter { $0.date > cutoff }.map { ["sig": $0.sig, "date": $0.date] as [String: Any] }
            UserDefaults.standard.set(raw, forKey: SettingKey.dismissedNotifications.rawValue)
        }
    }

    func signature(_ item: NotiItem) -> String {
        item.bundleID.lowercased() + "|" + item.title + "|" + item.body
    }

    /// 알림 센터에서 알림을 눌렀을 때: 대시보드를 닫고, 그 앱의 알림 묶음을 목록에서 지우고, 그 앱을 연다(2026-12-07 사용자 요청).
    /// 마우스가 아직 노치 위에 있어도 닫는다(hovering은 그대로 두어, 벗어났다가 다시 올려야 열린다).
    /// 같은 앱 알림이 인라인에 떠 있으면 그것도 내린다.
    func openFromList(_ item: NotiItem) {
        let key = item.bundleID.lowercased()
        let group = model.notifications.filter { $0.bundleID.lowercased() == key }
        dismissed.append(contentsOf: group.map { (signature($0), $0.date) })
        log("알림 목록: 눌러서 앱 열기, 그 앱 묶음 \(group.count)개 지우고 알림 센터 닫음")
        closeWork?.cancel()
        openWork?.cancel()
        listTimer?.invalidate()
        if model.inline == .notification, model.item?.bundleID.lowercased() == key { notiUntil = .distantPast }
        withAnimation(model.style.dashCloseAnim) {
            model.dashboard = false
            model.notifications.removeAll { $0.bundleID.lowercased() == key }
        }
        open(item)
        refresh()
    }

    func dismiss(_ item: NotiItem) {
        dismissed.append((signature(item), item.date))
        log("알림 목록: 하나 지우기")
        withAnimation(groupAnim) { model.notifications.removeAll { $0.id == item.id } }
    }

    /// 묶음(앱) 하나의 알림만 지운다. 다음에 그 앱의 알림이 오면 접힌 채로 보이게 펼침도 푼다.
    func clearGroup(_ bundle: String) {
        let key = bundle.lowercased()
        let group = model.notifications.filter { $0.bundleID.lowercased() == key }
        guard !group.isEmpty else { return }
        dismissed.append(contentsOf: group.map { (signature($0), $0.date) })
        log("알림 목록: 묶음 지우기(\(group.count)개)")
        withAnimation(groupAnim) {
            model.notifications.removeAll { $0.bundleID.lowercased() == key }
            model.expandedGroups.remove(key)
        }
    }

    func toggleGroup(_ bundle: String) {
        withAnimation(groupAnim) {
            if model.expandedGroups.remove(bundle) == nil { model.expandedGroups.insert(bundle) }
        }
    }

    /// 다시 읽은 목록이 지금과 같으면(같은 알림, 같은 순서) 화면 상태를 건드리지 않는다.
    /// 바뀌었으면(새 알림 도착 등) 부드럽게 바꾼다.
    func updateList(animated: Bool = true) {
        let list = mergedList()
        guard list.map(\.id) != model.notifications.map(\.id) else { return }
        log("알림 목록 바뀜: \(model.notifications.count)개 → \(list.count)개")
        if animated { withAnimation(groupAnim) { model.notifications = list } } else { model.notifications = list }
    }

    func mergedList() -> [NotiItem] {
        let cut = clearedBefore
        let gone = dismissed
        return unfilteredList().filter { item in
            // 알림 센터에 보이지 않게 한 앱의 알림은 넣지 않는다
            guard item.date > cut, NotiSources.rule(item.bundleID).inCenter else { return false }
            let sig = signature(item)
            return !gone.contains { $0.sig == sig && abs($0.date.timeIntervalSince(item.date)) < 30 }
        }
    }

    /// 알림 센터의 알림 목록에, 아직 기록에 반영되지 않은 방금 받은 알림을 더한다.
    func unfilteredList() -> [NotiItem] {
        guard var list = listProvider() else { return recent }
        let cutoff = Date().addingTimeInterval(-20)
        for r in recent where r.date > cutoff {
            let dup = list.contains {
                $0.bundleID.lowercased() == r.bundleID.lowercased() && $0.title == r.title && $0.body == r.body
            }
            if !dup { list.append(r) }
        }
        return list.sorted { $0.date > $1.date }
    }
}
