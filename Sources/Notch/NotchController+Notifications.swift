// NotchController+Notifications.swift: 노치 제어 중 알림 띄우기와 순서, 목록

import Cocoa
import SwiftUI
import Combine
import CoreAudio

extension NotchController {
    // MARK: 알림

    func addToList(_ item: NotiItem) {
        remember(item)
        if model.dashboard { updateList() }
    }

    private func remember(_ item: NotiItem) {
        recent.insert(item, at: 0)
        if recent.count > 30 { recent.removeLast(recent.count - 30) }
    }

    func show(_ item: NotiItem) {
        remember(item)
        // 볼륨, 밝기, 한/A 표시가 떠 있으면 그것이 먼저다(우선순위: HUD > 알림 > 음악). 알림은 내용만 넣어 두고
        // HUD가 끝나면 뜬다. 2026-12-07 자체 점검(겹친 동작)에서 찾음: 예전엔 알림이 HUD를 바로 밀어냈다.
        let hudFirst = hudUntil > Date()
        notiUntil = Date().addingTimeInterval(NotiSize.medium.seconds)   // 전환 판단용(크기를 잰 뒤 바로 고친다)
        if hudFirst {
            model.item = item
            measure(item)
        } else {
            transition(to: .notification) {
                self.model.item = item
                self.measure(item)
            }
        }
        // 떠 있는 시간은 크기 규격에 따라(작음 6초, 보통 7초). HUD 뒤에 뜨면 실제로 보이는 때부터 센다.
        let start = max(Date(), hudFirst ? hudUntil : Date())
        notiUntil = start.addingTimeInterval(notiSize.seconds)
        notiShownAt = start
        scheduleRefresh()
        log("인라인 알림: 크기 \(notiSize.label)(양쪽 칸 \(notiWing)), \(Int(notiSize.seconds))초, 보낸 사람 표시 \(lenOnly(model.displayTitle))")
        if model.dashboard { updateList() }
    }

    /// 지금 떠 있는 내용의 번호(늦게 찾은 프로필 사진을 넣을 때 쓴다)
    var currentSeq: Int { model.seq }

    /// 늦게 찾은 프로필 사진을 지금 떠 있는 그 알림에 넣는다
    func setAvatar(_ image: NSImage, itemID: String) {
        guard model.inline == .notification, var item = model.item, item.id == itemID, item.avatar == nil else { return }
        item.avatar = image
        withAnimation(easeOutAnim(0.2)) { model.item = item }
        if let i = recent.firstIndex(where: { $0.id == item.id }) { recent[i].avatar = image }
    }

    /// 보낸 사람과 본문 표시 문구를 정하고, 글자 폭을 재서 양쪽 칸 폭을 정한다.
    func measure(_ item: NotiItem) {
        // 보낸 사람과 메시지는 설정(카카오톡, 디스코드별)에 따라 바꿔 보인다(NotiPrivacy)
        let p = NotiPrivacy.apply(item, inline: true)
        let shown = p.title
        model.displayBody = p.body
        model.displayTitle = shown
        // 왼쪽 칸: 바깥 여백 + 아이콘 + 간격 8 + 보낸 사람 + 노치 쪽 간격. 오른쪽 칸: 노치 쪽 간격 + 본문 + 바깥 여백.
        // 글자 폭은 반올림 오차로 "…"가 붙지 않게 1pt만 더한다. 좌우 칸은 더 긴 쪽에 맞춘 같은 폭이다.
        // 글자 시작과 끝 자리(notiTextLeading, notiTextTrailing)는 화면(NotchView.inlineRow)과 같은 값이다.
        let lead = model.metrics.notiTextLeading, trail = model.metrics.notiTextTrailing, gap = model.musicInnerGap
        let leftNeed = lead + textWidth(shown, .systemFont(ofSize: model.inlineTextSize, weight: model.metrics.textNSWeight)) + gap
        let rightNeed = gap + textWidth(model.displayBody, .systemFont(ofSize: model.inlineTextSize)) + trail
        // 크기는 두 가지 규격(NotiSize) 중 내용이 들어가는 작은 것으로 고정한다(글자 폭에 따라 제각각이지 않게, 넘치면 "…")
        notiSize = NotiSize.fit(max(leftNeed, rightNeed), by: { $0.notchWing })
        notiWing = notiSize.notchWing
        if model.form == .island {
            // 아일랜드: 가운데 자리 없이 아이콘 + 보낸 사람 + 간격 + 본문 + 끝 여백이 들어가는 규격
            let total = lead
                + textWidth(shown, .systemFont(ofSize: model.inlineTextSize, weight: model.metrics.textNSWeight)) + Island.textGap
                + textWidth(model.displayBody, .systemFont(ofSize: model.inlineTextSize)) + trail
            notiSize = NotiSize.fit(total, by: { $0.islandWidth })
            notiWing = islandWing(notiSize.islandWidth)
        }
    }

    /// 아일랜드 인라인 전체 폭을 양쪽 칸 폭으로 바꾼다(빈 알약보다 좁아지지 않고, 대시보드 폭을 넘지 않는다)
    func islandWing(_ total: CGFloat) -> CGFloat {
        // 빈 알약에 날짜·시간을 보이면 그 폭보다도 좁아지지 않게 한다(한/A 표시 등이 떴을 때 줄어들지 않게)
        (min(max(total, model.idleWidth), Island.maxWidth) - model.notch.width) / 2
    }

    /// 노치 줄을 눌렀을 때: 떠 있는 알림이면 그 앱을 열고, 아니면 (클릭으로 여는 설정일 때) 대시보드를 열고 닫는다
    func tappedInline() {
        if model.inline == .notification, let item = model.item {
            open(item)
            notiUntil = .distantPast
            refresh()
            return
        }
        guard AppSettings.string(.dashboardOpen, "hover") == "click", !model.emojiMode else { return }
        if model.dashboard {
            closeWork?.cancel()
            withAnimation(model.style.dashCloseAnim) { model.dashboard = false }
            listTimer?.invalidate()
            refresh()
        } else {
            openDashboard()
        }
    }


    /// 알림을 보낸 앱을 앞으로 가져온다.
    func open(_ item: NotiItem) {
        if let appOpener { appOpener(item); return }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
