// SelfTest+Notifications.swift: 논리 점검 중 알림 받기, 가리기, 목록

import Cocoa
import SwiftUI
import CoreAudio

extension SelfTest {
    // MARK: 알림 센터에서 알림 누르기

    /// 알림을 누르면 알림 센터가 닫히고, 그 앱의 알림 묶음만 지워지고, 그 앱이 열린다(2026-12-07 사용자 요청).
    /// 마우스가 아직 노치 위에 있어도 닫히고 다시 열리지 않는다. 실제 앱은 열지 않고(appOpener), 지운 알림 기록은 되돌린다.
    static func openFromList() {
        let key = "dismissedNotifications"
        let saved = UserDefaults.standard.object(forKey: key)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
        let noti = { (bundle: String, t: String) in
            NotiItem(appName: "앱", bundleID: bundle, title: t, subtitle: nil, body: "본문", icon: NSImage())
        }
        // 목록 끝 흐림: 가려진 내용이 있는 쪽만(열릴 때 2pt쯤 밀리는 것은 무시)
        let f = { ScrollEdgeFade.amount(hiddenAbove: $0, hiddenBelow: $1) }
        check(f(0, 0) == .init() && f(2, 0) == .init() && f(-20, -5) == .init(), "목록 끝 흐림: 가려진 내용이 없으면 흐리지 않음")
        check(f(0, 200) == .init(top: 0, bottom: 1) && f(200, 0) == .init(top: 1, bottom: 0), "목록 끝 흐림: 가려진 쪽만 흐림")

        for island in [false, true] {
            let form = island ? "아일랜드" : "노치"
            let c = freshController(island: island)
            var opened: [String] = []
            c.appOpener = { opened.append($0.bundleID) }
            c.simulateHover(true)
            let k1 = noti("com.kakao.KakaoTalkMac", "가"), d1 = noti("com.hnc.Discord", "나"), k2 = noti("com.kakao.KakaoTalkMac", "다")
            c.model.notifications = [k1, d1, k2]
            c.openFromList(k2)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            let left = c.model.notifications.map(\.bundleID)
            check(!c.model.dashboard && left == ["com.hnc.Discord"] && opened == ["com.kakao.KakaoTalkMac"],
                  "알림 센터 누르기(\(form)): 닫히고 그 앱 묶음만 지우고 그 앱을 엶",
                  "열림 \(c.model.dashboard), 남은 \(left.count)개, 연 앱 \(opened.count)개")

            // 묶음 지우기: 그 앱만 지우고 펼침을 풀고 대시보드는 열어 둔다. 다시 읽어도 지운 것은 나오지 않는다.
            c.model.notifications = [k1, d1, k2]
            c.listProvider = { [k1, d1, k2] }
            c.model.dashboard = true
            c.handle(.toggleGroup("com.kakao.kakaotalkmac"))
            let wasExpanded = c.model.expandedGroups.contains("com.kakao.kakaotalkmac")
            c.handle(.clearGroup("com.kakao.kakaotalkmac"))
            let after = c.model.notifications.map(\.id), reread = c.mergedList().map(\.id)
            check(wasExpanded && after == [d1.id] && reread == [d1.id] && c.model.expandedGroups.isEmpty && c.model.dashboard,
                  "묶음 지우기(\(form)): 그 앱의 알림만 지우고 펼침을 풂", "남은 \(after.count)개, 다시 읽은 \(reread.count)개")
            c.model.dashboard = false
        }
    }

    /// 접기 화살표: 조용한 묶음은 알림이 하나여도 펼치고 접을 수 있다
    static func groupCollapsible() {
        typealias G = NotificationGroupCard
        check(G.collapsible(count: 1, quiet: true) && G.collapsible(count: 3, quiet: true)
                  && !G.collapsible(count: 1, quiet: false) && G.collapsible(count: 2, quiet: false),
              "묶음 접기: 조용한 묶음은 하나여도 접을 수 있고, 보통 묶음은 둘부터")
    }

    static func maskScope() {
        let item = NotiItem(appName: "카카오톡", bundleID: "com.kakao.KakaoTalkMac", title: "홍길동", subtitle: nil,
                            body: "내일 봐요", icon: NSImage())
        withSettings(["noti.defaultRule": [String: String](), "noti.appRules": ["com.kakao.kakaotalkmac": ["sender": "hidden", "message": "hide", "scope": "inline"]]]) {
            let i = NotiPrivacy.apply(item, inline: true), l = NotiPrivacy.apply(item, inline: false)
            check(i.title.isEmpty && i.body == "새로운 메시지", "가릴 곳(인라인만): 인라인은 가림")
            check(l.title == item.title && l.body == item.body, "가릴 곳(인라인만): 대시보드 목록은 그대로")
        }
        withSettings(["noti.defaultRule": [String: String](), "noti.appRules": ["com.kakao.kakaotalkmac": ["sender": "hidden", "message": "hide", "scope": "all"]]]) {
            let l = NotiPrivacy.apply(item, inline: false)
            check(l.title == item.appName && l.body == "새로운 메시지", "가릴 곳(인라인과 대시보드): 대시보드 목록도 가림")
        }
        check(NotiRule(["sender": "first"]) == NotiRule(), "보낸 사람: 예전 \"첫 글자\" 설정은 그대로로 읽음")
        check(SenderMode.allCases == [.full, .hidden], "보낸 사람: 고를 수 있는 것은 그대로, 숨김")
    }

    // MARK: 받을 앱(모든 앱 알림, 2026-12-21)

    static func notiSources() {
        let apps: [(bundle: String, names: [String])] = [
            ("com.apple.mail", ["Mail", "메일"]), ("com.mailspring", ["Mailspring"]),
            ("com.microsoft.VSCode", ["Visual Studio Code", "Code"]),
        ]
        let mail = AppNameIndex.longestMatch("메일 홍길동, 내일 봐요", in: apps)
        let spring = AppNameIndex.longestMatch("Mailspring 새 메일", in: apps)
        let code = AppNameIndex.longestMatch("Visual Studio Code 빌드 끝", in: apps)
        let none = AppNameIndex.longestMatch("배터리 부족", in: apps)
        check(mail?.bundleID == "com.apple.mail" && spring?.bundleID == "com.mailspring"
              && code?.name == "Visual Studio Code" && none == nil,
              "앱 이름 맞추기: 이름 뒤가 글자면 더 긴 이름, 맞는 것 가운데 가장 긴 이름, 모르는 이름은 nil")
        check(AppNameIndex.isStandaloneApp(URL(fileURLWithPath: "/System/Applications/Messages.app"))
              && !AppNameIndex.isStandaloneApp(URL(fileURLWithPath: "/System/Applications/Messages.app/Contents/PlugIns/Messages Assistant Extension.appex"))
              && !AppNameIndex.isStandaloneApp(URL(fileURLWithPath: "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Helper.app")),
              "앱 이름 목록: 앱 안의 확장 프로그램, 도우미 앱은 넣지 않음(메시지 배너를 확장 프로그램으로 알아본 일)")
        check(NotiSources.outermostApp(URL(fileURLWithPath: "/Applications/Google Chrome.app/Contents/Frameworks/F.framework/Helpers/Alerts.app")).path
              == "/Applications/Google Chrome.app" && NotiSources.outermostApp(URL(fileURLWithPath: "/Applications/Slack.app")).path == "/Applications/Slack.app",
              "알림 기록의 도우미 앱(Chrome 웹 알림)은 바깥 앱으로 봄")
        check(NotiSources.isSystem("com.apple.iCal") && !NotiSources.isSystem("com.apple.MobileSMS") && !NotiSources.isSystem("com.slack.Slack"),
              "시스템 알림: Apple 앱은 시스템(메시지, Mail, FaceTime 빼고)")
        let slack = "com.tinyspeck.slackmacgap", kakao = "com.kakao.KakaoTalkMac", discord = "com.hnc.Discord", sms = "com.apple.MobileSMS"
        // 새 규칙: 따로 설정한 앱만 자기 값, 나머지와 새 앱은 기본값
        let rules: [String: Any] = ["noti.on": true, "noti.defaultRule": ["mode": "quiet", "sender": "hidden"],
                                    "noti.appRules": [slack: ["mode": "on"], "com.spam.app": ["mode": "off"], sms.lowercased(): ["banner": "on", "mode": "quiet"]]]
        withSettings(rules) {
            let own = NotiSources.rule("com.tinyspeck.SlackMacGap"), new = NotiSources.rule("com.new.app"), spam = NotiSources.rule("com.spam.app")
            check(own.preview && own.inCenter && !own.isQuiet && !own.masks && !new.preview && new.inCenter && new.isQuiet && new.sender == .hidden,
                  "알림 규칙: 따로 설정한 앱은 자기 값(대소문자 상관없음), 새 앱은 전체 기본값")
            let mac = NotiSources.rule(sms)
            check(spam.blocked && !spam.preview && !spam.inCenter && !new.blocked, "알림 규칙: 끔은 아예 안 받음")
            check(mac.banner && !mac.preview && !mac.inCenter && !mac.isQuiet && !mac.blocked && mac.mode == .quiet,
                  "알림 규칙: 원래 배너면 노치에는 아무것도 없고, 전에 고른 방식은 기억함")
            check(NotiSources.rule("com.apple.iCal") == .bannerOnly, "알림 규칙: 시스템 알림은 늘 원래 배너")
            let c = freshController(island: false)
            let mk = { (b: String) in NotiItem(appName: b, bundleID: b, title: "가", subtitle: nil, body: "나", icon: NSImage()) }
            c.listProvider = { [mk(slack), mk("com.spam.app"), mk("com.new.app")] }
            c.addToList(mk("com.new.app"))
            check(c.model.inline == .none && c.recent.count == 1 && !c.mergedList().contains { $0.bundleID == "com.spam.app" }
                  && c.mergedList().contains { $0.bundleID == slack }, "조용히: 미리보기로 뜨지 않고 알림 센터에만, 끈 앱은 목록에 없음")
        }
        withSettings(rules.merging(["noti.on": false]) { _, n in n }) {
            check([kakao, discord, slack, "com.new.app"].allSatisfy { NotiSources.rule($0) == .bannerOnly },
                  "노치에 알림 표시 끔: 카카오톡과 디스코드까지 모든 앱이 원래 배너로")
        }
        // v1.30까지의 설정 옮기기: 끔은 원래 배너로, 조용히는 알림 센터에만, 가린 것은 그대로
        func moved(_ old: [String: Any]) -> (String) -> NotiRule {
            let r = AppSettings.rules { old[$0] }
            return { r.apps[$0.lowercased()] ?? r.base }
        }
        let fresh = moved([:])
        check(fresh(kakao) == NotiRule() && fresh(discord) == NotiRule(["message": "hide"]) && fresh("com.new.app") == .bannerOnly,
              "규칙 옮기기(새로 설치, 모든 앱 알림 끔): 카카오톡과 디스코드만 노치에, 나머지는 원래 배너")
        let a = moved(["noti.allApps": true, "noti.seenApps": [sms, slack], "noti.disabledApps": [slack], "noti.quietApps": ["com.google.chrome"],
                       "discord.on": false, "kakao.sender": "hidden", "kakao.scope": "inline", "other.message": "hide"])
        check(a(sms) == NotiRule(["message": "hide"]) && a("com.new.app") == a(sms)
              && a(slack).banner && a("com.google.Chrome").isQuiet && !a("com.google.Chrome").preview
              && a(discord).banner && a(kakao) == NotiRule(["sender": "hidden", "scope": "inline"]),
              "규칙 옮기기(모든 앱 알림 켬, v1.29): 끔은 원래 배너, 조용히와 가리기는 그대로")
        let b = moved(["noti.allApps": true, "kakao.message": "hide", "noti.appPrivacy": [discord.lowercased(): ["sender": "hidden", "message": "hide", "scope": "all"]]])
        check(b(discord) == NotiRule(["sender": "hidden", "message": "hide"]) && b(kakao) == NotiRule(),
              "규칙 옮기기(v1.30): 앱별 가리기를 그대로, 더 예전 값은 읽지 않음")
        let item = NotiItem(appName: "Slack", bundleID: slack, title: "홍길동", subtitle: nil, body: "회의 10분 뒤", icon: NSImage())
        withSettings(["noti.defaultRule": ["sender": "hidden", "message": "hide"], "noti.appRules": [String: Any]()]) {
            let i = NotiPrivacy.apply(item, inline: true), l = NotiPrivacy.apply(item, inline: false)
            check(i.title.isEmpty && i.body == "새로운 메시지" && l.title == "Slack", "전체 기본값 가리기: 인라인과 알림 센터 모두 가림")
        }
    }

    /// 알림을 띄울 화면(2026-12-29): 노치를 띄운 화면 가운데 끄지 않은 화면, 하나도 없으면 첫 화면
    static func notiScreens() {
        typealias D = DisplayChoice
        check(D.notiTargets(["M", "D", "S"], off: []) == ["M", "D", "S"] && D.notiTargets(["M", "D", "S"], off: ["M", "S"]) == ["D"],
              "알림 화면: 기본은 모든 화면, 끈 화면은 뺌")
        check(D.notiTargets(["M"], off: ["M", "S"]) == ["M"], "알림 화면: 고른 화면이 없어지면 첫 화면에 띄움")
        let off = D.notiOff(["M", "D"], off: ["S"], setting: "M", on: false)
        check(off == ["M", "S"] && D.notiOff(["M", "D"], off: off, setting: "M", on: true) == ["S"],
              "알림 화면: 하나를 바꿔도 지금 없는 화면의 선택은 그대로")
        // D와 S를 골랐다가 디스플레이 설정에서 끄고 M, N만 남음: M이 대신 켜진 상태에서 N을 켜면 둘 다 켜진다
        check(D.notiOff(["M", "N"], off: ["M", "N"], setting: "N", on: true) == [], "알림 화면: 대신 띄우던 화면은 다른 화면을 켜도 켜진 채")
    }

    /// 지금 재생 중을 끈 화면(2027-01-02): 음악, 곡 정보, 통화는 숨기고 알림, OSD, 타이머는 그대로, 다시 켜면 돌아온다
    static func playingScreens() {
        for island in [false, true] {
            let form = island ? "아일랜드" : "노치", c = freshController(island: island)
            c.updateMusic(song("A", playing: true))
            c.updateVoice(VoiceState(connected: true))
            let before = c.desiredInline()
            c.setPlayingHidden(true)
            let hidden = c.desiredInline(), card = c.model.music.hasTrack && c.model.voice.connected
            c.updateMusic(song("B", playing: true))   // 곡이 바뀌어도 곡 정보를 펼치지 않는다
            let next = c.desiredInline()
            var t = TimerState(); t.endsAt = Date().addingTimeInterval(60); t.total = 60
            let timer = c.desiredInline(timer: t)
            c.showHUD(HUDState(kind: .volume, level: 0.5))
            let hud = c.desiredInline()
            c.endHUD()
            c.show(NotiItem(appName: "카카오톡", bundleID: "com.kakao.KakaoTalkMac", title: "가", subtitle: nil, body: "나", icon: NSImage()))
            let noti = c.desiredInline()
            c.notiUntil = .distantPast
            c.setPlayingHidden(false)
            let back = c.desiredInline()
            check(before == .musicVoice && hidden == .none && card && next == .none && timer == .timer && hud == .hud && noti == .notification
                  && (back == .musicVoice || back == .trackInfo),
                  "지금 재생 중을 끈 화면(\(form)): 음악, 곡 정보, 통화만 숨기고 알림, OSD, 타이머는 표시, 켜면 돌아옴",
                  "전 \(before), 끔 \(hidden), 카드 \(card), 다음 곡 \(next), 타이머 \(timer), OSD \(hud), 알림 \(noti), 다시 \(back)")
        }
    }

    /// 알림 센터 버튼 이름: macOS 문구 표에서 여러 언어의 이름을 읽음(한국어, 영어, 일본어, 중국어)
    static func systemLabels() {
        let close = ["닫기", "Close", "閉じる", "关闭"], clear = ["지우기", "Clear", "消去", "清除"]
        check(close.allSatisfy(SystemLabels.close.contains) && clear.allSatisfy(SystemLabels.clear.contains),
              "알림 센터 버튼 이름: macOS 언어별 닫기, 지우기를 모두 앎", "닫기 \(SystemLabels.close.count)개, 지우기 \(SystemLabels.clear.count)개")
    }

    /// 살짝 펼침 알림(2026-12-29): 펼친 모양의 폭과 높이, 알림 센터가 열리거나 끝나면 원래대로, 인라인 화면에는 영향 없음
    static func notiPeek() {
        func item(_ body: String) -> NotiItem {
            NotiItem(appName: "카카오톡", bundleID: "com.example.peek", title: "홍길동", subtitle: nil, body: body, icon: NSImage())
        }
        for island in [false, true] {
            let form = island ? "아일랜드" : "노치", c = freshController(island: island), m = c.model
            let long = item(String(repeating: "내일 회의 3시로 옮겨도 될까요? ", count: 5))
            withSettings(["noti.defaultRule": [String: String](), "noti.appRules": [String: Any]()]) { c.show(item("네"), peek: true) }
            let one = m.peekHeight, gap = m.shapeTopGap - m.style.topGap
            check(m.peekShown && abs(m.shapeWidth - m.peek.width) < 0.5 && gap == (island ? 11 : 0) && m.shapeFillOpacity == 1 && c.model.notiSize == .small,
                  "살짝 펼침(\(form)): 폭과 내려오는 거리가 디자인 값", "폭 \(m.shapeWidth), 거리 \(gap)")
            withSettings(["noti.defaultRule": [String: String](), "noti.appRules": [String: Any]()]) { c.show(long, peek: true) }
            check(m.peekHeight > one + 10 && m.notiSize == .medium, "살짝 펼침(\(form)): 긴 본문은 두 줄로 높아지고 더 오래 뜸", "\(one) → \(m.peekHeight)")
            withSettings(["noti.defaultRule": ["sender": "hidden", "message": "hide"], "noti.appRules": [String: Any]()]) {
                c.show(long, peek: true)
                check(m.displayTitle == "카카오톡" && !m.displayBody.contains("회의"), "살짝 펼침(\(form)): 모두 비공개면 앱 이름만 보이고 본문은 가림")
            }
            c.simulateHover(true)
            check(!m.peekShown && m.shapeTopGap == m.style.topGap && m.shapeWidth == m.dashboardWidth, "살짝 펼침(\(form)): 알림 센터를 열면 원래 자리로")
            c.simulateHover(false)
            c.show(long, peek: false)
            check(!m.peekShown && m.shapeTopGap == m.style.topGap, "살짝 펼침(\(form)): 인라인으로 고른 화면은 예전 그대로")
        }
    }

    /// 미리보기에 마우스를 올리면 알림 센터 대신 ×(2026-12-29)
    static func previewClose() {
        withSettings(["noti.stay": "1", "dashboard.open": "hover"]) {
            for peek in [false, true] {
                let form = peek ? "살짝 펼침" : "인라인", c = freshController(island: true), m = c.model
                func wait(_ s: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
                func show() { c.show(NotiItem(appName: "앱", bundleID: "com.example.x", title: "홍길동", subtitle: nil, body: "응", icon: NSImage()), peek: peek) }
                show()
                check(!m.previewCloseShown, "미리보기 ×(\(form)): 마우스를 올리기 전에는 없음")
                c.hovered(true); c.holdPreview()
                wait(1.7)   // 고른 시간(1초)과 알림 센터가 열리는 시간(0.2초)이 모두 지남
                check(m.previewCloseShown && !m.dashboard && m.inline == .notification, "미리보기 ×(\(form)): 올리면 ×만 나오고, 올려 둔 동안 닫히지 않음")
                c.hovered(false)
                let left = c.notiUntil.timeIntervalSinceNow
                check(!m.previewCloseShown && left > 0.8 && left < 2, "미리보기 ×(\(form)): 벗어나면 남은 시간 뒤 닫힘", "\(left)초")
                show(); c.hovered(true); c.holdPreview(); c.closePreview()
                check(m.inline != .notification && c.recent.count == 2, "미리보기 ×(\(form)): 누르면 바로 닫히고 목록에는 남음")
                c.hovered(false); c.hovered(true); wait(0.35)
                check(m.dashboard, "미리보기 ×(\(form)): 닫은 뒤 다시 올리면 알림 센터가 열림")
            }
        }
    }

    /// ×와 나머지 자리를 실제 마우스 누름 이벤트로 눌러 본다: ×는 닫기만, 나머지는 앱 열기
    static func previewClicks() {
        for island in [false, true] {
            for peek in [false, true] {
                let form = (island ? "아일랜드 " : "노치 ") + (peek ? "살짝 펼침" : "인라인"), c = freshController(island: island), m = c.model
                var opened = 0
                c.appOpener = { _ in opened += 1 }
                c.onEvent = { if case .previewClosed = $0 { c.closePreview() } }
                let size = c.fixedPanelSize()
                c.panel.alphaValue = 0
                c.panel.setFrame(NSRect(origin: CGPoint(x: 100, y: 100), size: size), display: true)
                c.panel.orderFrontRegardless()
                func wait(_ s: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
                func click(_ x: CGFloat, _ y: CGFloat) {   // 모양 오른쪽 끝에서 x, 모양 윗변에서 y
                    let at = NSPoint(x: size.width / 2 + m.shapeWidth / 2 - x, y: size.height - m.shapeTopGap - y)
                    for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        if let e = NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: c.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                            c.panel.sendEvent(e)
                        }
                        wait(0.05)
                    }
                }
                func show() {
                    c.show(NotiItem(appName: "앱", bundleID: "com.example.click", title: "홍길동", subtitle: nil, body: "내일 회의 3시로 옮겨도 될까요?", icon: NSImage()), peek: peek)
                    m.hovering = true
                    wait(0.6)
                }
                show()
                if peek { click(m.peek.trailing + 9, island ? 21 : m.notch.height + 9) }
                else if island { click(m.notch.height / 2, m.notch.height / 2) }
                else { click(m.inlineArtMargin + 9, m.inlineTop + m.inlineArtSize / 2) }
                check(m.inline != .notification && opened == 0, "미리보기 × 누르기(\(form)): 앱을 열지 않고 닫힘", "표시 \(m.inline), 연 횟수 \(opened)")
                show()
                click(m.shapeWidth / 2, peek ? m.peekHeight - 8 : m.notch.height / 2)
                check(m.inline != .notification && opened == 1, "미리보기 누르기(\(form)): × 밖을 누르면 앱이 열림", "표시 \(m.inline), 연 횟수 \(opened)")
                c.panel.orderOut(nil)
            }
        }
    }
}
