// NotificationFeature.swift: 알림 기능. 설정에서 받는 앱의 배너(기본) 또는 알림 기록을 감시해 노치에 띄우고, 대시보드 알림 목록을 준다.

import Cocoa

final class NotificationFeature: Feature {
    private let notch: NotchHub
    let watcher = BannerWatcher()
    let records = RecordWatcher()
    let learner = AvatarLearner()
    let centerList = NotificationCenterList()
    /// 알림을 켠 뒤 알림 센터의 앱들을 목록에 더했는지(설정이 바뀔 때마다 다시 훑지 않게)
    private var notedApps = NotiSources.notiOn
    /// 집중 모드가 켜져 있는지(OSDFeature의 집중 모드 감시가 알려 준다)
    var focusOn: () -> Bool = { false }

    init(notch: NotchHub) { self.notch = notch }

    func start() {
        notch.listProvider = { [weak self] in self?.centerList.items() }
        centerList.noteApps()
        NotificationCenter.default.addObserver(forName: AppSettings.changed, object: nil, queue: .main) { [weak self] _ in
            guard NotiSources.notiOn, self?.notedApps == false else { return }
            self?.notedApps = true
            self?.centerList.noteApps()
        }
        if !axMode {
            records.onItem = { [weak self] item in self?.notch.show(item) }
            records.start()
            return
        }
        log("원래 배너 숨기기=\(dismissOriginal), 노치에 알림 표시=\(NotiSources.notiOn)")
        if NotiSources.notiOn { AppNameIndex.shared.warm() }
        learner.start()
        watcher.onBanner = { [weak self] item, banner in
            // 확인용(--no-banner-read): 배너를 못 읽은 것처럼 해 예비 경로(알림 기록)를 시험한다
            if LaunchOptions.noBannerRead { return }
            let rule = NotiSources.rule(item.bundleID)
            // axQueue에서 불린다. 원래 배너는 여기서 바로 숨기고(접근성 작업), 노치 화면 갱신은 메인 스레드로 넘긴다.
            if let method = LaunchOptions.dismissMethod.first {
                DispatchQueue.main.async { trialDismiss(banner, method) }
            } else if dismissOriginal {
                dismissBanner(banner)
            }
            DispatchQueue.main.async { self?.noteBanner(item); self?.presentBanner(item, rule) }
        }
        watcher.start()
        // 예비 경로: 배너를 못 읽은 알림도 알림 기록(전체 디스크 접근 필요)에서 받아 띄운다.
        // macOS 버전, 언어, 알림 스타일에 따라 배너 화면 구조가 달라 배너 읽기가 실패해도 알림이 빠지지 않게 한다.
        // 기록은 몇 초 늦게 들어오므로, 같은 알림을 배너로 이미 띄웠으면 건너뛴다.
        records.onItem = { [weak self] item in self?.recordArrived(item) }
        records.start()
    }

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
        let rule = NotiSources.rule(item.bundleID)
        guard rule.preview else { return }   // 알림 센터 목록은 기록에서 바로 읽으므로 따로 할 일이 없다
        // 집중 모드 중에는 시스템도 배너를 띄우지 않으므로 노치에도 띄우지 않는다
        if focusOn() { log("기록 예비 경로: 집중 모드라 띄우지 않음"); return }
        log("기록 예비 경로: 배너로 받지 못한 알림을 기록에서 띄움(\(item.appName))")
        presentBanner(item, rule)
    }

    /// 배너에서 읽은 알림을 노치에 띄운다(메인 스레드).
    private func presentBanner(_ item: NotiItem, _ rule: NotiRule) {
        guard !rule.blocked else { log("아예 안 받는 앱의 알림: \(item.bundleID)"); return }
        var item = item
        item.avatar = AvatarStore.shared.avatar(for: item)
        guard rule.preview else { notch.addToList(item); return }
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
}
