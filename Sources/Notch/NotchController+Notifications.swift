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

    /// peek: 한 줄 대신 살짝 펼쳐 보인다(화면별 설정)
    func show(_ item: NotiItem, peek: Bool = LaunchOptions.notiPeek) {
        remember(item)
        // 볼륨, 밝기, 한/A 표시가 떠 있으면 그것이 먼저다(우선순위: HUD > 알림 > 음악). 알림은 내용만 넣어 두고
        // HUD가 끝나면 뜬다. 2026-12-07 자체 점검(겹친 동작)에서 찾음: 예전엔 알림이 HUD를 바로 밀어냈다.
        let hudFirst = hudUntil > Date()
        notiUntil = Date().addingTimeInterval(NotiSize.medium.seconds)   // 전환 판단용(크기를 잰 뒤 바로 고친다)
        if hudFirst {
            model.item = item
            model.notiPeek = peek
            measure(item)
        } else {
            transition(to: .notification, anim: peek ? model.style.inlineAnim : nil) {
                self.model.item = item
                self.model.notiPeek = peek
                self.measure(item)
            }
        }
        // 떠 있는 시간은 설정(NotiStay)에 따라. 자동이면 크기 규격대로(작음 6초, 보통 7초). HUD 뒤에 뜨면 실제로 보이는 때부터 센다.
        let start = max(Date(), hudFirst ? hudUntil : Date())
        let stay = NotiStay.current.seconds(model.notiSize)
        notiHeld = nil
        notiUntil = start.addingTimeInterval(stay)
        notiShownAt = start
        scheduleRefresh()
        log("\(peek ? "살짝 펼친" : "인라인") 알림: 크기 \(model.notiSize.label)(양쪽 칸 \(model.notiWing)), \(Int(stay))초, 보낸 사람 표시 \(lenOnly(model.displayTitle))")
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
        let p = NotiPrivacy.apply(item, inline: true, peek: model.notiPeek)
        model.displayBody = p.body
        model.displayTitle = p.title
        model.measureNoti()
    }

    /// 미리보기 위에서 마우스가 움직이면 벗어날 때까지 닫지 않는다. 가만히 있는 마우스 아래로 펼쳐진 것은
    /// 붙잡지 않는다(자리를 비운 사이 계속 떠 있지 않게).
    func holdPreview() {
        guard notiHeld == nil, model.inline == .notification, !model.dashboard, notiUntil > Date() else { return }
        notiHeld = notiUntil.timeIntervalSinceNow
        notiUntil = .distantFuture
        scheduleRefresh()
    }
    /// 마우스가 벗어나면 남은 시간만큼(적어도 1초) 더 보인다
    func releasePreview() {
        guard let left = notiHeld else { return }
        notiHeld = nil
        guard notiUntil == .distantFuture else { return }
        notiUntil = Date().addingTimeInterval(max(1, left))
        scheduleRefresh()
    }
    /// 미리보기의 ×: 미리보기만 닫는다(알림 센터 목록에는 남는다)
    func closePreview() {
        notiHeld = nil
        notiUntil = .distantPast
        refresh()
    }

    /// 노치 줄을 눌렀을 때: 떠 있는 알림이면 그 앱을 열고, 아니면 (클릭으로 여는 설정일 때) 대시보드를 열고 닫는다
    func tappedInline() {
        if model.inline == .notification, let item = model.item {
            open(item)
            notiUntil = .distantPast
            refresh()
            return
        }
        if model.inline == .timerDone, !model.dashboard { return }   // 카드의 버튼으로만 닫는다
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
