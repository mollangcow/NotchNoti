// SelfTest.swift: 자체 점검의 "논리 점검" 단계(--selftest). 화면을 그리지 않고 계산과 판정 규칙만 확인한다.
// tools/selfcheck.sh가 부른다. 결과는 한 줄씩 "[점검] 통과|실패 이름: 설명"으로 로그에 남기고, 실패가 있으면 1로 끝난다.
//
// 점검하는 것(지금까지 실제로 났던 버그를 다시 막는 것 위주):
//   1. 아일랜드 치수: 메뉴 막대 높이마다 아이콘 여백이 정수(1배 해상도에서 흐려지지 않게), 크기 순서가 맞는지
//   2. 화면 배치: 외장 모니터가 위·왼쪽·오른쪽·아래에 있어도 화면 밖 판단과 숨길 자리가 맞는지
//      (2026-12-06: 외장 모니터가 위에 있으면 집중 모드 창을 숨기지 못했다)
//   3. 홈(><): 다 펼친 대시보드의 홈이 모두 같은 깊이로 파이는지(2026-12-07: 아래 홈이 얕았다)
//   4. 곡 바뀜: 넘기기, 곡 고르기(멈춤→재생), 일시정지 후 다시 재생, 처음 켤 때의 곡 정보 판정
//      (2026-12-06: 곡을 고르면 곡 정보가 뜨지 않고 제목이 겹쳤다)
//   5. 폭 규칙: 대시보드가 열려 있으면 알림이 와도 대시보드 폭 그대로(2026-12-07: 늘어났다),
//      아일랜드 음악 캡슐 고정 폭, 곡 정보 최소·최대 폭, 빈 알약 폭
//   6. 노치 치수: 아일랜드 값이 노치에 새지 않는지(2026-12-07: 노치 커버가 10pt 내려갔다)

import Cocoa
import SwiftUI
import CoreAudio

enum SelfTest {
    private static var failures = 0
    private static var passes = 0

    private static func check(_ ok: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
        if ok { passes += 1 } else { failures += 1 }
        let d = detail()
        log("[점검] \(ok ? "통과" : "실패") \(name)\(d.isEmpty ? "" : ": \(d)")")
    }

    static func run() -> Int32 {
        log("[점검] 논리 점검 시작")
        islandTokens()
        screenLayouts()
        pinches()
        trackChanges()
        widthRules()
        dateLink()
        notiSizes()
        maskScope()
        notiSources()
        minimumOS()
        overlapping()
        audioOutputs()
        concentric()
        notchUntouched()
        inlineMetricsTable()
        repeatCycle()
        voiceHide()
        actionRouting()
        sharedStateReplay()
        settingKeys()
        displayChoice()
        barRoom()
        notiScreens()
        settingsCloseKeys()
        systemLabels()
        fullscreenIdle()
        islandSystemMatch()
        musicHide()
        scriptedAsk()
        inputGlyphs()
        inputLayouts()
        pausedPositionRule()
        groupCollapsible()
        openFromList()
        fullscreenRules()
        staleMusicPosition()
        pauseKeep()
        musicAppFirst()
        volumeZeroMute()
        refitAfterRelayout()
        log("[점검] 논리 점검 끝: 통과 \(passes)개, 실패 \(failures)개")
        return failures == 0 ? 0 : 1
    }

    // MARK: 1. 아일랜드 치수

    private static func islandTokens() {
        var badInset: [Int] = [], badOrder: [Int] = [], badText: [Int] = []
        for bar in 18...44 {
            let h = Island.height(menuBar: CGFloat(bar))
            let icon = Island.iconSize(height: h)
            let inset = (h - icon) / 2
            if inset != inset.rounded() { badInset.append(bar) }
            let art = max(12, h - Island.pad * 2)
            if !(icon <= art && icon > 0 && Island.idleWidth(height: h) > h && Island.musicWidth(height: h) > Island.idleWidth(height: h)) {
                badOrder.append(bar)
            }
            let t = Island.textSize(height: h)
            if !(10...13).contains(t) { badText.append(bar) }
        }
        check(badInset.isEmpty, "아일랜드 아이콘 여백 정수", badInset.isEmpty ? "메뉴 막대 18~44pt" : "0.5pt 여백: \(badInset)")
        check(badOrder.isEmpty, "아일랜드 크기 순서(아이콘 ≤ 커버, 빈 알약 < 음악 캡슐)", badOrder.isEmpty ? "" : "어긋남: \(badOrder)")
        check(badText.isEmpty, "아일랜드 글자 크기 10~13pt", badText.isEmpty ? "" : "벗어남: \(badText)")
        let h: CGFloat = 26
        check(Island.sideWidth(height: h) == (h - Island.iconSize(height: h)) + Island.sideExtra * 2 + Island.iconSize(height: h) * 2 + Island.iconGap,
              "사이드 캡슐 폭 = 양 끝 여백 + 마이크 + 간격 + 헤드셋")
        // 알약 끝이 반원이라 좌우 여백은 위아래보다 2pt 넓다(알약 26pt에서 7pt)
        let c = freshController(island: true)
        check(c.model.islandSideInset == 7 && c.model.islandIconInset == 5,
              "아일랜드 알약: 좌우 여백 7pt, 위아래 5pt", "좌우 \(c.model.islandSideInset), 위아래 \(c.model.islandIconInset)")
    }

    // MARK: 2. 화면 배치(손쉬운 사용 좌표: 주 화면 왼쪽 위 기준, 아래로 +)

    private static func screenLayouts() {
        let builtin = CGRect(x: 0, y: 0, width: 1800, height: 1169)
        let layouts: [(String, CGRect)] = [
            ("위", CGRect(x: -574, y: -1440, width: 2560, height: 1440)),
            ("왼쪽", CGRect(x: -2560, y: -200, width: 2560, height: 1440)),
            ("오른쪽", CGRect(x: 1800, y: 300, width: 1920, height: 1080)),
            ("아래", CGRect(x: 0, y: 1169, width: 1920, height: 1080)),
        ]
        for (name, ext) in layouts {
            let screens = [builtin, ext]
            // 시스템 집중 모드 창 크기(352×158)를 외장 모니터 오른쪽 위에 띄운 경우
            let hud = CGRect(x: ext.maxX - 400, y: ext.minY + 30, width: 352, height: 158)
            let hidden = CGRect(origin: offscreenOrigin(hud, screens: screens), size: hud.size)
            check(!isOffscreen(hud, screens: screens), "화면 배치(외장 \(name)): 외장 모니터에 뜬 창을 숨긴 창으로 보지 않음")
            check(offsetBelowScreenTop(hud, screens: screens) == 30, "화면 배치(외장 \(name)): 화면 윗변에서의 거리",
                  "\(offsetBelowScreenTop(hud, screens: screens).map { "\($0)" } ?? "없음")")
            check(isOffscreen(hidden, screens: screens), "화면 배치(외장 \(name)): 옮긴 자리는 어느 화면에도 안 걸림", "y \(hidden.minY)")
            // 내장 화면의 창도 같은 배치에서 제대로 숨겨지는지
            let hud2 = CGRect(x: 1400, y: 45, width: 352, height: 158)
            check(isOffscreen(CGRect(origin: offscreenOrigin(hud2, screens: screens), size: hud2.size), screens: screens),
                  "화면 배치(외장 \(name)): 내장 화면 창도 화면 밖으로")
        }
    }

    // MARK: 3. 홈(><)

    /// 왼쪽 옆선에서 홈이 실제로 파인 깊이를 잰다(그 높이에서 모양 안쪽이 시작되는 x)
    private static func carvedDepth(_ path: Path, y: CGFloat, minX: CGFloat) -> CGFloat {
        var x = minX
        while x < minX + 20 {
            if path.contains(CGPoint(x: x + 0.05, y: y)) { return x - minX }
            x += 0.1
        }
        return 20
    }

    private static func pinches() {
        // 아일랜드(네 모서리 26)와 노치(아래 24) 대시보드에서, 알림이 없어 마지막 홈이 아래 모서리와 가까운 경우
        for (name, island, radius) in [("아일랜드", true, CGFloat(26)), ("노치", false, CGFloat(24))] {
            let rect = CGRect(x: 0, y: 0, width: 480, height: 300)
            let y1: CGFloat = 180, y2: CGFloat = 245   // 두 번째 홈: 아래 끝(300)에서 55pt(알림 없음 정도)
            let shape = NotchShape(top: 0, bottom: radius, pinchY: y1, pinchDepth: 5, pinchY2: y2, island: island)
            let path = shape.path(in: rect)
            let d1 = carvedDepth(path, y: y1, minX: rect.minX), d2 = carvedDepth(path, y: y2, minX: rect.minX)
            check(abs(d1 - 5) < 0.3 && abs(d2 - 5) < 0.3, "홈 깊이 같음(\(name))", String(format: "위 %.1fpt, 아래 %.1fpt (5pt여야 함)", d1, d2))
        }
    }

    // MARK: 4. 곡 바뀜 판정

    private static func song(_ title: String, playing: Bool, bundle: String = "com.spotify.client") -> MusicState {
        var m = MusicState()
        m.title = title; m.artist = "가수"; m.playing = playing; m.bundle = bundle; m.duration = 200; m.rate = playing ? 1 : 0
        return m
    }

    private static func freshController(island: Bool) -> NotchController {
        let c = NotchController()
        c.model.hasNotch = !island
        c.model.notch = island ? CGSize(width: Island.idleWidth(height: 26), height: 26) : CGSize(width: 220, height: 38)
        return c
    }

    private static func trackChanges() {
        for island in [false, true] {
            let form = island ? "아일랜드" : "노치"
            var c = freshController(island: island)
            c.updateMusic(song("A", playing: true))
            check(c.model.inline == .music, "곡 바뀜(\(form)): 처음 켤 때는 곡 정보 없이 음악", "\(c.model.inline)")
            c.updateMusic(song("B", playing: true))
            check(c.model.inline == .trackInfo, "곡 바뀜(\(form)): 다음 곡 넘기기 → 곡 정보", "\(c.model.inline)")

            c = freshController(island: island)
            c.updateMusic(song("A", playing: true))
            c.updateMusic(song("B", playing: false))   // 음악 앱에서 곡을 고르면 새 제목이 멈춤으로 먼저 온다
            c.updateMusic(song("B", playing: true))
            check(c.model.inline == .trackInfo, "곡 바뀜(\(form)): 곡 고르기(멈춤 → 재생) → 곡 정보", "\(c.model.inline)")

            c = freshController(island: island)
            c.updateMusic(song("A", playing: true))
            c.updateMusic(song("A", playing: false))
            c.updateMusic(song("A", playing: true))
            check(c.model.inline == .music, "곡 바뀜(\(form)): 일시정지 후 같은 곡 다시 재생 → 곡 정보 없음", "\(c.model.inline)")

            // 웹 재생(유튜브 영상 등)은 영상이 바뀌어도 곡 정보를 펼치지 않는다(2026-12-10)
            c = freshController(island: island)
            c.updateMusic(song("영상 A", playing: true, bundle: "com.google.Chrome"))
            c.updateMusic(song("영상 B", playing: true, bundle: "com.google.Chrome"))
            check(c.model.inline == .music && c.model.music.title == "영상 B", "곡 바뀜(\(form)): 웹 재생은 영상이 바뀌어도 곡 정보 없음",
                  "\(c.model.inline)")
        }
        webPreviewMask()
    }

    /// 웹 재생의 미리보기 가림: 이름을 가리면 가운데 제목 폭이 0, 커버를 가리면 커버 대신 앱 아이콘.
    /// 음악 앱(스포티파이)에는 걸리지 않는다. 웹 재생 표시는 음악 표시와 따로 켜고 끈다.
    private static func webPreviewMask() {
        let c = freshController(island: true)
        var web = song("아주 긴 웹 영상 제목", playing: true, bundle: "com.google.Chrome")
        web.artwork = NSImage(size: NSSize(width: 4, height: 4))
        c.updateMusic(web)
        let shown = c.centerTitleWidth(.music)
        c.setWebMask(WebPreviewMask(hideTitle: true, hideArt: true))
        check(shown > 0 && c.centerTitleWidth(.music) == 0 && c.model.inlineTitleHidden && c.model.inlineArtHidden
              && c.model.music.withoutArtwork.artwork == nil && c.model.music.artwork != nil,
              "웹 미리보기 가림: 이름을 가리면 가운데 제목이 빠지고, 커버는 미리보기에서만 빠짐", "제목 폭 \(shown)")
        c.updateMusic(song("스포티파이 곡", playing: true))
        check(!c.model.inlineTitleHidden && !c.model.inlineArtHidden && c.centerTitleWidth(.music) > 0,
              "웹 미리보기 가림: 음악 앱 재생에는 걸리지 않음")

        // 웹은 음악 표시와 따로: 음악 표시를 꺼도 웹 재생 표시가 켜져 있으면 웹은 보인다
        let d = UserDefaults.standard
        let keys = [SettingKey.featureMusic, .musicSourceWeb, .musicSourceSpotify].map(\.rawValue)
        let saved = keys.map { d.object(forKey: $0) }
        d.set(false, forKey: keys[0]); d.set(true, forKey: keys[1]); d.set(true, forKey: keys[2])
        let webAlone = MusicSource.accepts("com.google.Chrome") && !MusicSource.accepts("com.spotify.client")
        d.set(true, forKey: keys[0]); d.set(false, forKey: keys[1])
        let musicAlone = !MusicSource.accepts("com.google.Chrome") && MusicSource.accepts("com.spotify.client")
        for (k, v) in zip(keys, saved) { if let v { d.set(v, forKey: k) } else { d.removeObject(forKey: k) } }
        check(webAlone && musicAlone, "웹 재생 표시: 음악 표시와 따로 켜고 끔")
    }

    // MARK: 5. 폭 규칙

    private static func widthRules() {
        for island in [false, true] {
            let form = island ? "아일랜드" : "노치"
            let c = freshController(island: island)
            c.model.dashboard = true
            let item = NotiItem(appName: "카카오톡", bundleID: "com.kakao.KakaoTalkMac", title: "아주 긴 보낸 사람 이름이 들어간 단체방",
                                subtitle: nil, body: String(repeating: "아주 긴 메시지 본문 ", count: 8), icon: NSImage())
            c.show(item)
            check(c.model.shapeWidth == c.model.dashboardWidth, "폭(\(form)): 대시보드가 열린 채 긴 알림이 와도 대시보드 폭 그대로",
                  "\(c.model.shapeWidth)")
            c.model.dashboard = false
            check(c.model.shapeWidth <= (island ? Island.maxWidth : c.model.notch.width + c.model.maxWing * 2) + 0.5,
                  "폭(\(form)): 긴 알림 인라인 최대 폭 안", "\(c.model.shapeWidth)")
        }
        // 아일랜드 음악 캡슐은 제목 길이와 상관없이 고정 폭, 곡 정보는 그보다 좁지 않고 최대 폭 안
        let h: CGFloat = 26
        var widths: [CGFloat] = []
        for t in ["가", "아주 긴 노래 제목이 들어가면 어떻게 될까 정말 아주 긴 제목"] {
            let c = freshController(island: true)
            c.updateMusic(song(t, playing: true))
            widths.append(c.model.shapeWidth)
        }
        check(widths.allSatisfy { abs($0 - Island.musicWidth(height: h)) < 0.5 }, "폭(아일랜드): 음악 캡슐 고정 폭", "\(widths)")
        for (t, label) in [("가", "짧은"), (String(repeating: "아주 긴 제목 ", count: 12), "아주 긴")] {
            let c = freshController(island: true)
            c.updateMusic(song("이전 곡", playing: true))
            c.updateMusic(song(t, playing: true))
            let w = c.model.shapeWidth
            check(c.model.inline == .trackInfo && w >= Island.musicWidth(height: h) - 0.5 && w <= Island.maxWidth + 0.5,
                  "폭(아일랜드): \(label) 제목 곡 정보가 음악 캡슐 이상, 최대 폭 이하", "\(w)")
        }
        let c = freshController(island: true)
        check(abs(c.model.shapeWidth - c.model.idleWidth) < 0.5 && c.model.idleWidth >= c.model.notch.width,
              "폭(아일랜드): 빈 알약", "\(c.model.shapeWidth)")
    }

    // MARK: 날짜 잇기(아일랜드 빈 알약 날짜 → 대시보드 날짜)

    private static func dateLink() {
        // 빈 상태에서 열면 빈 알약의 날짜를 대시보드 날짜로 이어 쓰고(따로 그리는 대시보드 날짜는 숨김),
        // 음악이 떠 있다가 열면 알약에 날짜가 없었으므로 잇지 않는다
        var c = freshController(island: true)
        c.simulateHover(true)
        let date = c.model.islandIdle == .date
        check(c.model.dashboard && c.model.dashFromIdle && c.model.islandDateLinked == date,
              "날짜 잇기: 빈 상태에서 대시보드를 열면 알약 날짜를 이어 씀", "빈 표시 \(c.model.islandIdle.rawValue), 잇기 \(c.model.islandDateLinked)")
        c = freshController(island: true)
        c.updateMusic(song("A", playing: true))
        c.simulateHover(true)
        check(c.model.dashboard && !c.model.dashFromIdle && !c.model.islandDateLinked,
              "날짜 잇기: 음악이 떠 있다가 열면 잇지 않음")
        c = freshController(island: false)
        c.simulateHover(true)
        check(!c.model.islandDateLinked, "날짜 잇기: 노치는 잇지 않음")

        // 아일랜드 대기 표시 "숨김": 비어 있으면 알약이 안 보이고, 음악이 오면 보이고, 알림 센터를 열면 보인다
        withSettings(["island.idle": "hidden"]) {
            let h = freshController(island: true)
            let idleHidden = !h.model.shapeVisible
            h.updateMusic(song("A", playing: true))
            let musicShown = h.model.shapeVisible
            let n = freshController(island: true)
            n.simulateHover(true)
            check(idleHidden && musicShown && n.model.shapeVisible, "대기 표시 숨김: 비면 숨기고, 음악과 알림 센터에서는 보임")
        }
        check(freshController(island: false).model.shapeVisible, "대기 표시 숨김: 노치는 늘 보임")
        // 마우스를 올리면(알림 센터를 열기 전 반응만) 모양이 커지고, 숨김이어도 알약이 뜬다. 벗어나면 돌아온다(2026-12-07)
        withSettings(["island.idle": "hidden"]) {
            let c = freshController(island: true)
            c.hoverFeedback(true)
            let shown = c.model.shapeVisible && c.model.hoverScale > 1
            c.hoverFeedback(false)
            check(shown && !c.model.shapeVisible && c.model.hoverScale == 1, "마우스 올림: 커지고 숨김 아일랜드도 뜸, 벗어나면 돌아옴")
        }
    }

    // MARK: 알림 크기 규격(작음, 보통, 큼)

    private static func notiSizes() {
        let cases: [(String, String, String)] = [
            ("짧음", "홍길동", "응"),
            ("중간", "개발팀 프로젝트 공지방", "오늘 배포는 6시에 진행합니다"),
            ("긺", "아주 긴 보낸 사람 이름이 들어간 단체방", String(repeating: "아주 긴 메시지 본문 ", count: 8)),
        ]
        // 사용자 설정(비공개 등)에 따라 보이는 글자가 짧아지므로, 보낸 사람과 메시지를 표시하는 임시 설정에서 잰다
        withSettings(["noti.defaultRule": [String: String](), "noti.appRules": ["com.kakao.kakaotalkmac": ["sender": "full", "message": "show", "scope": "all"]]]) { notiSizeCases(cases) }
        check(NotiSize.allCases.map(\.seconds) == [6, 7], "알림 규격: 작음과 보통 두 가지, 떠 있는 시간 6, 7초")
    }

    private static func notiSizeCases(_ cases: [(String, String, String)]) {
        for island in [false, true] {
            let form = island ? "아일랜드" : "노치"
            var sizes: [NotiSize] = []
            for (label, title, body) in cases {
                let c = freshController(island: island)
                c.show(NotiItem(appName: "카카오톡", bundleID: "com.kakao.KakaoTalkMac", title: title, subtitle: nil, body: body, icon: NSImage()))
                let w = c.model.shapeWidth
                let allowed = NotiSize.allCases.map { island ? $0.islandWidth : c.model.notch.width + $0.notchWing * 2 }
                check(allowed.contains { abs($0 - w) < 0.5 }, "알림 규격(\(form)): \(label) 알림 폭이 두 규격 중 하나",
                      "\(w)pt, \(c.notiSize.label)")
                sizes.append(c.notiSize)
            }
            check(sizes == sizes.sorted { $0.rawValue < $1.rawValue } && sizes.first == .small && sizes.last == .medium,
                  "알림 규격(\(form)): 짧을수록 작은 규격, 긴 알림은 보통에서 줄임", sizes.map(\.label).joined(separator: ", "))
        }
    }

    // MARK: 배치가 바뀐 뒤 인라인 폭(2026-12-08)

    /// 디스코드 통화 표시가 떠 있는 동안 알약 높이가 바뀌면(메뉴 막대를 다시 잼) 폭도 새 높이에 맞춰 다시 잰다
    private static func refitAfterRelayout() {
        let c = freshController(island: true)
        c.updateVoice(VoiceState(connected: true))
        c.model.notch = CGSize(width: Island.idleWidth(height: 33), height: 33)   // 메뉴 막대 37pt 화면으로 바뀐 셈
        c.refitInline()
        // 새 높이로 처음부터 띄운 것과 같은 폭이어야 한다
        let fresh = freshController(island: true)
        fresh.model.notch = c.model.notch
        fresh.updateVoice(VoiceState(connected: true))
        let need = c.model.islandSideInset + c.model.islandIcon * 2 + Island.iconGap
        check(c.model.inline == .voice && abs(c.model.shapeWidth - fresh.model.shapeWidth) < 0.5 && c.model.shapeWidth / 2 >= need,
              "배치가 바뀌면 떠 있는 통화 표시 폭을 다시 잼", "다시 잰 폭 \(Int(c.model.shapeWidth)), 새로 띄운 폭 \(Int(fresh.model.shapeWidth))")
    }

    // MARK: 볼륨 0 음소거(2026-12-08)

    /// 볼륨 키로 0까지 내리면 음소거를 켜고(블루투스 스피커가 0에서도 소리를 내던 문제), 음소거 중에 올리면 끈다
    private static func volumeZeroMute() {
        let toZero = MediaKeyTap.muteAfterVolumeKey(newLevel: 0, up: false, muted: false)
        let stayZero = MediaKeyTap.muteAfterVolumeKey(newLevel: 0, up: false, muted: true)
        let upFromMute = MediaKeyTap.muteAfterVolumeKey(newLevel: 1.0 / 16, up: true, muted: true)
        let normal = MediaKeyTap.muteAfterVolumeKey(newLevel: 0.5, up: false, muted: false)
        check(toZero == true && stayZero == nil && upFromMute == false && normal == nil,
              "볼륨 키: 0이 되면 음소거, 음소거 중에 올리면 해제, 그 밖에는 그대로")
    }

    // MARK: 음악 앱 우선(2026-12-08)

    /// 지금 재생 앱이 웹 브라우저여도 직접 읽은 음악 앱이 재생 중이면 음악 앱을 보이고, 지금 재생 앱이 켜 둔 음악 앱이거나
    /// 음악 앱이 멈춰 있으면 지금 재생 정보 그대로 둔다
    private static func musicAppFirst() {
        withSettings(["music.source.spotify": true, "music.source.web": true]) {
            let web = song("영상", playing: true, bundle: "com.google.Chrome")
            let spotify = song("노래", playing: true, bundle: "com.spotify.client")
            let paused = song("노래", playing: false, bundle: "com.spotify.client")
            let pick = ScriptedMusic.prefer(nowPlaying: web, scripted: [spotify])?.bundle
            let keepSpotify = ScriptedMusic.prefer(nowPlaying: spotify, scripted: [spotify]) == nil
            let pausedApp = ScriptedMusic.prefer(nowPlaying: web, scripted: [paused]) == nil
            check(pick == "com.spotify.client" && keepSpotify && pausedApp,
                  "음악 앱 우선: 웹과 함께 재생되면 음악 앱, 음악 앱이 멈춰 있으면 웹 그대로",
                  "고른 앱 \(pick ?? "없음"), 스포티파이 그대로 \(keepSpotify), 멈춘 앱 무시 \(pausedApp)")
        }
    }

    // MARK: 일시정지 후 표시(2026-12-08)

    /// 일시정지한 음악을 인라인에 남겨 두는 설정: 안 함이면 바로 내리고, 5분·계속이면 남기고, 웹 브라우저는 늘 바로 내린다
    private static func pauseKeep() {
        func shows(_ keep: String, bundle: String, front: String = "com.apple.finder") -> Bool {
            var shown = false
            withSettings(["music.pauseKeep": keep]) {
                let c = freshController(island: false)
                c.frontBundle = { front }
                c.updateMusic(song("A", playing: true, bundle: bundle))
                c.updateMusic(song("A", playing: false, bundle: bundle))
                shown = c.desiredInline() == .music
            }
            return shown
        }
        let off = shows("off", bundle: "com.spotify.client"), five = shows("m5", bundle: "com.spotify.client")
        let forever = shows("forever", bundle: "com.spotify.client")
        check(!off && five && forever, "일시정지 후 표시: 안 함은 바로 내리고 5분과 계속은 남김",
              "안 함 \(off), 5분 \(five), 계속 \(forever)")
        // 웹 브라우저: 브라우저가 맨 앞이면(재생바로 위치를 옮기는 중 등) 남기고, 다른 앱이 앞이면 내린다(설정과 상관없이)
        let webFront = shows("off", bundle: "com.google.Chrome", front: "com.google.Chrome")
        let webSafari = shows("off", bundle: "com.apple.WebKit.GPU", front: "com.apple.Safari")
        let webOther = shows("forever", bundle: "com.google.Chrome", front: "com.apple.finder")
        check(webFront && webSafari && !webOther, "일시정지 후 표시(웹): 브라우저가 앞이면 남기고 다른 앱이 앞이면 내림",
              "크롬 앞 \(webFront), 사파리 앞 \(webSafari), 다른 앱 앞 \(webOther)")
        // 멈춘 채 다른 앱으로 넘어갔다 브라우저로 돌아와도 다시 재생할 때까지 내린 채 둔다
        var front = "com.apple.finder"
        let c = freshController(island: false)
        c.frontBundle = { front }
        c.updateMusic(song("A", playing: true, bundle: "com.google.Chrome"))
        c.updateMusic(song("A", playing: false, bundle: "com.google.Chrome"))   // 다른 앱에서 멈춤(키보드 재생 키 등)
        front = "com.google.Chrome"
        let back = c.desiredInline() == .music
        c.updateMusic(song("A", playing: true, bundle: "com.google.Chrome"))
        let replay = c.desiredInline() == .music
        check(!back && replay, "일시정지 후 표시(웹): 내린 뒤 브라우저로 돌아와도 다시 재생할 때까지 내린 채", "돌아옴 \(back), 다시 재생 \(replay)")
    }

    // MARK: 재생 위치 되돌아감(2026-12-08)

    /// 재생 중에 위치는 그대로이고 기준 시각만 늦게 온 정보는 무시하고, 사용자가 옮긴 위치(다른 값)와
    /// 일시정지 뒤 다시 재생(위치 그대로가 맞음), 곡이 바뀐 경우는 받아들인다.
    private static func staleMusicPosition() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        // 곡 처음(0.5초)에 받고, 20초에 일시정지했다 다시 재생한 기록
        let h = [(elapsed: 0.5, timestamp: t0), (elapsed: 20.0, timestamp: t0 + 20)]
        let stale = MusicMonitor.isStaleRepublish(sameTrack: true, wasPlaying: true, playing: true, history: h, elapsed: 0.5, timestamp: t0 + 42)
        let seek = MusicMonitor.isStaleRepublish(sameTrack: true, wasPlaying: true, playing: true, history: h, elapsed: 30, timestamp: t0 + 42)
        let resume = MusicMonitor.isStaleRepublish(sameTrack: true, wasPlaying: false, playing: true, history: h, elapsed: 20, timestamp: t0 + 42)
        let newTrack = MusicMonitor.isStaleRepublish(sameTrack: false, wasPlaying: true, playing: true, history: h, elapsed: 0.5, timestamp: t0 + 42)
        check(stale && !seek && !resume && !newTrack, "재생 위치: 예전 위치를 다시 보낸 정보만 무시",
              "다시 보냄 \(stale), 옮김 \(seek), 다시 재생 \(resume), 곡 바뀜 \(newTrack)")
    }

    // MARK: 전체 화면(2026-12-07)

    /// 전체 화면 판정(다른 앱 창이 화면을 바닥까지 덮고 맨 위나 노치 바로 아래에서 시작)과, 전체 화면일 때 보일 것:
    /// 음악과 통화, 빈 모양은 숨기고 알림과 OSD는 띄운다.
    private static func fullscreenRules() {
        func win(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, pid: Int32 = 42, layer: Int = 0) -> [String: Any] {
            [kCGWindowLayer as String: layer, kCGWindowOwnerPID as String: pid,
             kCGWindowBounds as String: ["X": x, "Y": y, "Width": w, "Height": h] as [String: CGFloat]]
        }
        // 외장 모니터(주 화면 1440 높이, 그 오른쪽 2560×1440)
        let ext = CGRect(x: 1512, y: 0, width: 2560, height: 1440)
        let full = ScreenInfo.coversScreen([win(1512, 0, 2560, 1440)], frame: ext, primaryHeight: 1440, notchTop: 0, me: 1)
        let maximized = ScreenInfo.coversScreen([win(1512, 30, 2560, 1410)], frame: ext, primaryHeight: 1440, notchTop: 0, me: 1)
        let mine = ScreenInfo.coversScreen([win(1512, 0, 2560, 1440, pid: 1)], frame: ext, primaryHeight: 1440, notchTop: 0, me: 1)
        // 노치 화면(1512×982, 노치 38pt): 전체 화면 앱은 노치 아래에서 시작한다
        let mac = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let notchFull = ScreenInfo.coversScreen([win(0, 38, 1512, 944)], frame: mac, primaryHeight: 982, notchTop: 38, me: 1)
        check(full && !maximized && !mine && notchFull, "전체 화면 판정: 화면을 덮는 다른 앱 창(노치 아래 포함)만, 최대화한 창과 내 창은 아님",
              "전체 \(full), 최대화 \(maximized), 내 창 \(mine), 노치 \(notchFull)")
        let c = freshController(island: true)
        c.updateMusic(song("A", playing: true))
        c.setFullscreen(true)
        let hidMusic = c.desiredInline() == .none && !c.model.shapeVisible
        c.show(NotiItem(appName: "카카오톡", bundleID: "com.kakao.KakaoTalkMac", title: "가", subtitle: nil, body: "나", icon: NSImage()))
        let showsNoti = c.desiredInline() == .notification && c.model.shapeVisible
        c.setFullscreen(false)
        check(hidMusic && showsNoti, "전체 화면: 음악과 빈 모양은 숨기고 알림은 띄움")
    }

    // MARK: 알림 센터에서 알림 누르기

    /// 알림을 누르면 알림 센터가 닫히고, 그 앱의 알림 묶음만 지워지고, 그 앱이 열린다(2026-12-07 사용자 요청).
    /// 마우스가 아직 노치 위에 있어도 닫히고 다시 열리지 않는다. 실제 앱은 열지 않고(appOpener), 지운 알림 기록은 되돌린다.
    private static func openFromList() {
        let key = "dismissedNotifications"
        let saved = UserDefaults.standard.object(forKey: key)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
        let noti = { (bundle: String, t: String) in
            NotiItem(appName: "앱", bundleID: bundle, title: t, subtitle: nil, body: "본문", icon: NSImage())
        }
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
    private static func groupCollapsible() {
        typealias G = NotificationGroupCard
        check(G.collapsible(count: 1, quiet: true) && G.collapsible(count: 3, quiet: true)
                  && !G.collapsible(count: 1, quiet: false) && G.collapsible(count: 2, quiet: false),
              "묶음 접기: 조용한 묶음은 하나여도 접을 수 있고, 보통 묶음은 둘부터")
    }

    // MARK: 가릴 곳(인라인만, 인라인과 대시보드)

    /// 설정을 잠깐 바꿔 본다. 저장되지 않는 인자 영역(NSArgumentDomain)에 넣어 사용자의 실제 설정은 건드리지 않는다.
    private static func withSettings(_ values: [String: Any], _ body: () -> Void) {
        let old = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        UserDefaults.standard.setVolatileDomain(old.merging(values) { _, new in new }, forName: UserDefaults.argumentDomain)
        body()
        UserDefaults.standard.setVolatileDomain(old, forName: UserDefaults.argumentDomain)
    }

    private static func maskScope() {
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

    private static func notiSources() {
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

    // MARK: 겹친 동작(전환 중에 또 다른 일이 일어날 때)

    /// 한 단계가 끝날 때마다 화면 상태가 서로 맞는지 본다. 애니메이션은 상태를 바꾼 뒤 따로 움직이므로,
    /// 일을 잇달아 일으키는 것은 "전환이 끝나기 전에 다음 일이 오는 것"과 같다.
    private static func consistent(_ c: NotchController, _ form: String, _ step: String, _ bad: inout [String]) {
        let m = c.model
        var p: [String] = []
        if m.inline != c.desiredInline() { p.append("표시 \(m.inline), 기대 \(c.desiredInline())") }
        if m.dashboard {
            if m.shapeWidth != m.dashboardWidth { p.append("대시보드 폭 \(m.shapeWidth)") }
        } else if m.inline == .none {
            if abs(m.shapeWidth - m.idleWidth) > 0.5 { p.append("빈 모양 폭 \(m.shapeWidth)") }
        } else {
            let maxW = m.hasNotch ? m.notch.width + m.maxWing * 2 : Island.maxWidth
            if m.shapeWidth > maxW + 0.5 || m.shapeWidth < m.notch.width - 0.5 { p.append("인라인 폭 \(m.shapeWidth)") }
        }
        if m.sideCapsuleShown && (m.hasNotch || !m.voiceShown || m.dashboard) { p.append("사이드 캡슐이 떠서는 안 됨") }
        if m.voiceLayout && !m.hasNotch { p.append("아일랜드에서 노치용 통화 배치") }
        if m.inline == .notification && m.item == nil { p.append("알림 표시인데 알림 없음") }
        if !p.isEmpty { bad.append("\(step): " + p.joined(separator: ", ")) }
    }

    private static func overlapping() {
        let noti = { (t: String) in NotiItem(appName: "카카오톡", bundleID: "com.kakao.KakaoTalkMac", title: t, subtitle: nil,
                                              body: "메시지 \(t)", icon: NSImage()) }
        for island in [false, true] {
            let form = island ? "아일랜드" : "노치"
            // 1) 음악 → 알림 → 볼륨 → 곡 바뀜 → 밝기 → 알림 → 한/A, 쉬지 않고 잇달아
            var bad: [String] = []
            var c = freshController(island: island)
            let steps1: [(String, () -> Void)] = [
                ("음악 재생", { c.updateMusic(song("A", playing: true)) }),
                ("알림", { c.show(noti("가")) }),
                ("볼륨", { c.showHUD(HUDState(kind: .volume, level: 0.5)) }),
                ("곡 바뀜", { c.updateMusic(song("B", playing: true)) }),
                ("밝기", { c.showHUD(HUDState(kind: .brightness, level: 0.3)) }),
                ("두 번째 알림", { c.show(noti("나")) }),
                ("한/A", { c.showHUD(HUDState(kind: .input, level: 0, glyph: "A")) }),
            ]
            for (name, act) in steps1 { act(); consistent(c, form, name, &bad) }
            check(bad.isEmpty, "겹친 동작(\(form)): 음악, 알림, 볼륨, 곡 바뀜이 잇달아", bad.isEmpty ? "\(steps1.count)단계" : bad.joined(separator: " / "))

            // 2) 통화 연결 → 음악 → 곡 바뀜 → 대시보드 열기 → 알림 → 볼륨 → 대시보드 닫기 → 마이크 끔 → 통화 끊김
            bad = []
            c = freshController(island: island)
            let steps2: [(String, () -> Void)] = [
                ("통화 연결", { c.updateVoice(VoiceState(connected: true)) }),
                ("음악 재생", { c.updateMusic(song("A", playing: true)) }),
                ("곡 바뀜", { c.updateMusic(song("B", playing: true)) }),
                ("대시보드 열기", { c.simulateHover(true) }),
                ("대시보드 중 알림", { c.show(noti("다")) }),
                ("대시보드 중 볼륨", { c.showHUD(HUDState(kind: .volume, level: 0.7)) }),
                ("대시보드 닫기", { c.simulateHover(false); RunLoop.main.run(until: Date().addingTimeInterval(0.35)) }),
                ("마이크 끔", { c.updateVoice(VoiceState(connected: true, muted: true)) }),
                ("통화 끊김", { c.updateVoice(VoiceState()) }),
            ]
            for (name, act) in steps2 { act(); consistent(c, form, name, &bad) }
            check(bad.isEmpty, "겹친 동작(\(form)): 통화, 음악, 대시보드, 알림, 볼륨이 잇달아", bad.isEmpty ? "\(steps2.count)단계" : bad.joined(separator: " / "))

            // 3) 대시보드를 빠르게 열고 닫는 사이에 알림과 곡 고르기(멈춤 → 재생)
            bad = []
            c = freshController(island: island)
            let steps3: [(String, () -> Void)] = [
                ("음악 재생", { c.updateMusic(song("A", playing: true)) }),
                ("열기", { c.simulateHover(true) }),
                ("닫기 시작", { c.simulateHover(false) }),
                ("다시 열기(닫히기 전)", { c.simulateHover(true) }),
                ("알림", { c.show(noti("라")) }),
                ("곡 고르기: 멈춤", { c.updateMusic(song("C", playing: false)) }),
                ("곡 고르기: 재생", { c.updateMusic(song("C", playing: true)) }),
                ("닫기", { c.simulateHover(false); RunLoop.main.run(until: Date().addingTimeInterval(0.35)) }),
            ]
            for (name, act) in steps3 { act(); consistent(c, form, name, &bad) }
            check(bad.isEmpty && !c.model.dashboard, "겹친 동작(\(form)): 대시보드를 빠르게 여닫는 사이 알림과 곡 고르기",
                  bad.isEmpty ? (c.model.dashboard ? "닫혀야 하는데 열려 있음" : "\(steps3.count)단계") : bad.joined(separator: " / "))
        }
    }

    // MARK: 소리 출력 기기(읽기만, 바꾸지 않음)

    private static func audioOutputs() {
        let list = AudioOutput.devices(), cur = AudioOutput.current()
        check(!list.isEmpty, "소리 출력: 출력 기기 목록을 읽음", "\(list.count)개(" + list.map(\.kind).joined(separator: ", ") + ")")
        check(list.contains { $0.id == cur }, "소리 출력: 지금 기본 출력 기기가 목록에 있음")
        // 파형용 장치와 같은 비공개 묶음 장치를 잠깐 만들어(지금 출력 기기를 바탕으로) 목록에서 빠지는지 보고 바로 지운다
        var uidRef: Unmanaged<CFString>?
        var usize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var ua = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID, mScope: kAudioObjectPropertyScopeGlobal,
                                            mElement: kAudioObjectPropertyElementMain)
        if AudioObjectGetPropertyData(cur, &ua, 0, nil, &usize, &uidRef) == noErr, let uid = uidRef?.takeRetainedValue() as String? {
            let dict: [String: Any] = [kAudioAggregateDeviceNameKey: "NotchNoti 점검", kAudioAggregateDeviceUIDKey: UUID().uuidString,
                                       kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceMainSubDeviceKey: uid,
                                       kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]]]
            var agg: AudioObjectID = 0
            if AudioHardwareCreateAggregateDevice(dict as CFDictionary, &agg) == noErr {
                let after = AudioOutput.devices()
                check(AudioOutput.isPrivateAggregate(agg) && !after.contains { $0.id == agg },
                      "소리 출력: 앱 내부 장치(파형용 같은 비공개 묶음 장치)는 목록에 없음")
                AudioHardwareDestroyAggregateDevice(agg)
            } else {
                check(false, "소리 출력: 점검용 비공개 묶음 장치를 만들지 못함")
            }
        }
        check(!list.contains { AudioOutput.isPrivateAggregate($0.id) }, "소리 출력: 지금 목록에 비공개 묶음 장치 없음")
        check(list.allSatisfy { NSImage(systemSymbolName: $0.symbol, accessibilityDescription: nil) != nil },
              "소리 출력: 기기마다 기호가 있음", list.map(\.symbol).joined(separator: ", "))
    }

    // MARK: 최소 macOS(업데이트 전 확인)

    private static func minimumOS() {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let box = CGRect(x: 0, y: 0, width: 300, height: 12)
        check([8, 10, 12].allSatisfy { (h: CGFloat) in
                  [0, 0.005, 0.02, 0.5, 0.98, 0.995, 1].allSatisfy { f in
                      let p = ScrubPart(played: true, frac: f, barH: h).path(in: box), r = ScrubPart(played: false, frac: f, barH: h).path(in: box)
                      let inside = [p, r].allSatisfy { $0.isEmpty || box.insetBy(dx: -0.01, dy: -0.01).contains($0.boundingRect) }
                      return inside && !(p.isEmpty && r.isEmpty) && (f < 0.02 || !p.isEmpty) && (f > 0.98 || !r.isEmpty)
                  }
              }, "재생 막대: 두께와 위치가 바뀌어도 막대 안에 그려지고 사라지지 않음")
        seekGuard()
        check([0, 3, 14, 150, 286, 297, 300].allSatisfy { x in
                  let e = ScrubBar.edges(frac: ScrubBar.fraction(x: x, width: 300), width: 300)
                  return abs((e.played + e.rest) / 2 - x) < 0.01
              } && ScrubBar.fraction(x: -9, width: 300) == 0 && ScrubBar.fraction(x: 400, width: 300) == 1,
              "재생 막대: 나뉘는 지점이 처음부터 끝까지 마우스 위치와 같음")
        check(UpdateChecker.changes(in: "개선사항 전체: #1\r\n\r\n## 수정 사항\r\n- **가**를 `나`로\r\n- 다\r\n\r\n## 바뀐 점\r\n- 라") == ["가를 나로", "다"]
              && UpdateChecker.changes(in: "- 가").isEmpty,
              "업데이트 창: 릴리스 노트에서 짧은 수정 사항만 뽑음")
        let hist = UpdateHistoryEntry.all
        check(hist.first?.version == UpdateChecker.shared.currentVersion && hist.allSatisfy { !$0.notes.isEmpty && $0.day != nil }
              && zip(hist, hist.dropFirst()).allSatisfy { UpdateChecker.isNewer($0.version, than: $1.version) },
              "업데이트 내역: 지금 버전이 맨 위, 최신순, 빈 항목 없음", "맨 위 \(hist.first?.version ?? "없음"), \(hist.count)개")
        check(UpdateChecker.osSatisfies("\(os.majorVersion).\(os.minorVersion)") && UpdateChecker.osSatisfies("26.0"),
              "최소 macOS: 지금 macOS와 낮은 버전은 설치 가능")
        check(!UpdateChecker.osSatisfies("\(os.majorVersion + 1).0") && !UpdateChecker.osSatisfies("99"),
              "최소 macOS: 더 높은 버전을 요구하면 설치하지 않음")
        let need = Bundle.main.infoDictionary?["LSMinimumSystemVersion"] as? String ?? "?"
        check(need == "27.0", "최소 macOS: 이 앱의 최소 버전 27.0", need)
    }

    // MARK: 동심원(카드 모서리 = 대시보드 모서리 − 여백)

    private static func concentric() {
        for island in [false, true] {
            let m = freshController(island: island).model
            let st = m.style
            check(abs(st.cardRadius + m.dashPadH - st.dashboardRadius) < 0.01,
                  "동심원(\(island ? "아일랜드" : "노치")): 카드 \(st.cardRadius) + 여백 \(m.dashPadH) = 대시보드 \(st.dashboardRadius)")
        }
        let isl = freshController(island: true).model
        check(isl.dashHeaderInset > isl.dashPadH, "동심원(아일랜드): 위쪽 줄 항목은 큰 모서리를 피해 카드 선보다 안쪽",
              "\(isl.dashHeaderInset) > \(isl.dashPadH)")
    }

    // MARK: 6. 노치 치수(아일랜드 값이 새지 않는지)

    private static func notchUntouched() {
        let m = freshController(island: false).model
        check(m.inlineArtSize == 28 && m.inlineSlotSize == 28 && m.inlineSlotInset == m.inlineArtMargin && m.inlineSlotTop == 0,
              "노치 치수: 커버 28pt, 위 여백 0", "커버 \(m.inlineSlotSize), 위 \(m.inlineSlotTop)")
        check(!m.voiceLayout || m.hasNotch, "노치 치수: 음악+통화 한 모양 배치는 노치에서만")
        check(m.dashHeaderExtra == 0 && m.musicCardInset == 0 && m.style.pinches && m.style.topGap == 0,
              "노치 치수: 대시보드 위쪽 줄, 카드, 위 여백이 노치 값")
        check(m.islandIdle == .empty, "노치 치수: 빈 노치에는 날짜나 시간을 보이지 않음")
    }

    // MARK: 인라인 치수 표(InlineMetrics)

    /// 2026-12-08 정리: 노치·아일랜드 치수를 NotchModel의 3항식에서 DesignSystem의 표로 옮겼다. 표 값이 예전 계산과 같은지,
    /// 폭 계산과 배치가 함께 읽는 글자 자리(알림, 곡 정보)가 칸 위치에서 나온 값인지 본다.
    private static func inlineMetricsTable() {
        var bad: [String] = []
        for island in [false, true] {
            for bar in 18...44 {
                let h = island ? Island.height(menuBar: CGFloat(bar)) : CGFloat(bar)
                let c = NotchController()
                c.model.hasNotch = !island
                c.model.notch = CGSize(width: island ? Island.idleWidth(height: h) : 200, height: h)
                let m = c.model
                // 예전 NotchModel 계산(hasNotch ? 노치 : 아일랜드)
                let art: CGFloat = island ? max(12, h - Island.pad * 2) : 28
                let top: CGFloat = island ? (h - art) / 2 : 0
                let margin = island ? top : max(0, h - art)
                let icon = Island.iconSize(height: h), iconInset = (h - icon) / 2, side = iconInset + Island.sideExtra
                let gap: CGFloat = island ? 6 : 8
                let slotSize = island ? icon : art, slotInset = island ? side : margin
                let expect: [(String, CGFloat, CGFloat)] = [
                    ("칸", m.inlineArtSize, art), ("위", m.inlineTop, top), ("여백", m.inlineArtMargin, margin),
                    ("글자", m.inlineTextSize, island ? Island.textSize(height: h) : 12),
                    ("아이콘", m.inlineIconSize, island ? max(9, (art * 0.62).rounded()) : 13),
                    ("반지름", m.inlineRadius, island ? h / 2 : 14), ("간격", m.musicInnerGap, gap),
                    ("커버 파형 간격", m.coverWaveGap, island ? 4 : 6),
                    ("칸 크기", m.inlineSlotSize, slotSize), ("칸 여백", m.inlineSlotInset, slotInset),
                    ("칸 내림", m.inlineSlotTop, island ? iconInset - top : 0),
                    ("커버 모서리", m.inlineArtCorner, island ? icon / 2 : max(14 - margin, 2)),
                    ("마이크 묶음", m.voiceRightBlock, island ? side + icon * 2 + Island.iconGap : margin + art * 2),
                    ("막대 끝", m.levelBarTrailing, island ? margin + 8 : 20),
                    ("제목 최대", m.centerTitleLimit, island ? max(0, Island.musicWidth(height: h) - (slotInset + slotSize + gap) * 2 - 4) : 150),
                    ("알림 글자 시작", m.metrics.notiTextLeading, slotInset + slotSize + gap),
                    ("알림 글자 끝", m.metrics.notiTextTrailing, island ? Island.textEdge(height: h) : margin),
                    ("곡 정보 시작", m.trackTextLeading, slotInset + slotSize + 8),
                ]
                for (name, got, want) in expect where got != want {
                    bad.append("\(island ? "아일랜드" : "노치") \(bar)pt \(name) \(got)≠\(want)")
                }
            }
        }
        check(bad.isEmpty, "인라인 치수 표가 예전 계산과 같음(노치, 아일랜드 18~44pt)", bad.prefix(4).joined(separator: ", "))
    }


    // MARK: 셔플, 반복

    /// 반복 버튼: 음악 앱은 끔 → 전체 → 한 곡 → 끔, 스포티파이는 끔 ↔ 켬
    private static func repeatCycle() {
        let music = "com.apple.Music", spotify = "com.spotify.client"
        let m1 = PlaybackModes.nextRepeat(.off, bundle: music), m2 = PlaybackModes.nextRepeat(m1, bundle: music)
        let m3 = PlaybackModes.nextRepeat(m2, bundle: music)
        check(m1 == .all && m2 == .one && m3 == .off, "반복(음악 앱): 끔 → 전체 → 한 곡 → 끔")
        check(PlaybackModes.nextRepeat(.off, bundle: spotify) == .all && PlaybackModes.nextRepeat(.all, bundle: spotify) == .off
              && PlaybackModes.nextRepeat(.one, bundle: spotify) == .off, "반복(스포티파이): 끔 ↔ 켬")
        check(!PlaybackModes().known && !PlaybackModes(bundle: spotify).known
              && PlaybackModes(bundle: spotify, shuffle: false).known, "셔플, 반복 상태를 모르면 버튼을 숨김")
    }


    /// 통화 카드의 눈 버튼: 노치와 아일랜드에서 통화 표시만 숨기고, 통화 카드는 그대로, 마이크나 헤드셋이 바뀌면 잠깐 보임, 연결이 끊기면 풀림
    private static func voiceHide() {
        for island in [false, true] {
            let form = island ? "아일랜드" : "노치"
            let c = freshController(island: island)
            c.updateVoice(VoiceState(connected: true))
            c.setVoiceHidden(true)
            check(c.model.inline == .none && c.model.voice.connected, "통화 숨김(\(form)): 통화만 있으면 아무것도 안 보이고 통화 카드는 남음", "\(c.model.inline)")
            c.updateMusic(song("A", playing: true))
            check(c.model.inline == .music && !c.model.voiceLayout && !c.model.sideCapsuleShown,
                  "통화 숨김(\(form)): 음악이 있으면 음악만(마이크, 헤드셋 칸 없음)", "\(c.model.inline)")
            let musicOnly = freshController(island: island)
            musicOnly.updateMusic(song("A", playing: true))
            check(abs(c.model.shapeWidth - musicOnly.model.shapeWidth) < 0.5, "통화 숨김(\(form)): 폭이 음악만 있을 때와 같음",
                  "\(c.model.shapeWidth) / \(musicOnly.model.shapeWidth)")
            c.updateVoice(VoiceState(connected: true))
            check(c.model.inline == .music && !c.model.voicePeek, "통화 숨김(\(form)): 상태가 그대로면 계속 숨김", "\(c.model.inline)")
            c.updateVoice(VoiceState(connected: true, muted: true))
            let peeked = c.model.inline == .musicVoice && c.model.voicePeek
            c.endVoicePeek()
            check(peeked && c.model.inline == .music, "통화 숨김(\(form)): 마이크를 끄면 잠깐 보였다가 다시 숨김", "\(c.model.inline)")
            c.updateVoice(VoiceState(connected: true, muted: true, deafened: true))
            let peekedDeafen = c.model.inline == .musicVoice
            c.updateVoice(VoiceState())
            check(peekedDeafen && c.model.inline == .music && !c.model.voicePeek,
                  "통화 숨김(\(form)): 헤드셋도 잠깐 보임, 보이는 중 연결이 끊기면 바로 사라짐", "\(c.model.inline)")
            c.updateVoice(VoiceState(connected: true))
            c.setVoiceHidden(true)
            c.model.dashboard = true
            c.updateVoice(VoiceState(connected: true, muted: true))
            let noPeek = !c.model.voicePeek
            c.model.dashboard = false
            check(noPeek, "통화 숨김(\(form)): 대시보드가 열려 있으면(통화 카드에 보임) 잠깐 보이지 않음")
            c.setVoiceHidden(false)
            check(c.model.inline == .musicVoice, "통화 숨김(\(form)): 다시 보이면 음악과 통화 함께", "\(c.model.inline)")
        }
        let hub = NotchHub()
        hub.updateVoice(VoiceState(connected: true))
        hub.setVoiceHidden(true)
        hub.updateVoice(VoiceState(connected: true, muted: true))
        let kept = hub.controllers.allSatisfy { $0.model.voiceHidden }
        hub.updateVoice(VoiceState())
        let reset = hub.controllers.allSatisfy { !$0.model.voiceHidden }
        check(kept && reset, "통화 숨김: 마이크를 바꿔도 유지, 연결이 끊기면 풀림")
    }

    // MARK: 화면 동작과 알림 길(리팩토링 2단계, 2026-12-08)

    /// 화면 동작(NotchViewAction)은 컨트롤러의 handle 하나로, 노치 밖 일(NotchEvent)은 허브를 거쳐 앱으로 간다
    private static func actionRouting() {
        let hub = NotchHub()
        var got: [String] = []
        hub.onEvent = { got.append("\($0)") }
        let c = hub.primary
        c.model.modes = PlaybackModes(bundle: "com.spotify.client", shuffle: false, repeatMode: .off)
        c.handle(.music(.command(4)))
        c.handle(.music(.seek(12)))
        c.handle(.music(.shuffle))
        c.handle(.voice(.toggleMute))
        c.onEvent(.openSettings)
        check(got == ["musicCommand(4)", "musicSeek(12.0)", "musicMode(NotchNoti.MusicModeAction.shuffle(true))", "voice(NotchNoti.VoiceAction.toggleMute)", "openSettings"]
              && c.model.modes.shuffle == true,
              "화면 동작: 재생 조작, 위치, 셔플, 통화 버튼, 설정 열기가 허브를 거쳐 앱으로 감", got.joined(separator: ", "))
        got = []
        hub.updateVoice(VoiceState(connected: true))
        c.handle(.toggleVoiceHidden)
        let hidden = hub.controllers.allSatisfy { $0.model.voiceHidden }
        c.handle(.toggleVoiceHidden)
        check(hidden && hub.controllers.allSatisfy { !$0.model.voiceHidden } && got.isEmpty,
              "화면 동작: 통화 숨김은 허브가 모든 노치에 적용하고 앱으로 보내지 않음", got.joined(separator: ", "))
        c.onEvent(.dashboard(true))
        c.onEvent(.waveformVisible(true))
        check(got == ["dashboard(false)", "waveformVisible(false)"],
              "화면 동작: 대시보드와 파형은 허브가 모든 노치의 실제 상태로 모아 알림", got.joined(separator: ", "))
    }

    /// 새 화면의 노치는 공유 상태(SharedState) 하나로 다른 노치와 같은 상태가 된다(리팩토링 3단계)
    private static func sharedStateReplay() {
        var s = SharedState()
        s.music = song("A", playing: true)
        s.voice = VoiceState(connected: true, muted: true)
        s.voiceHidden = true
        s.modes = PlaybackModes(bundle: "com.spotify.client", shuffle: true, repeatMode: .all)
        s.input = HUDState(kind: .input, level: 0, glyph: "あ", options: ["A", "あ"])
        for island in [false, true] {
            let c = freshController(island: island)
            s.apply(to: c)
            check(c.model.inline == .music && c.model.voiceHidden && c.model.voice.muted && c.model.modes == s.modes
                  && c.model.inputOptions == ["A", "あ"] && c.model.inputGlyph == "あ",
                  "공유 상태(\(island ? "아일랜드" : "노치")): 새 노치가 음악, 통화 숨김, 셔플과 반복, 입력 소스를 그대로 받음", "\(c.model.inline)")
        }
    }

    /// 설정 키 목록(리팩토링 5단계): 저장 이름이 겹치지 않고, 음악 앱별 키가 모두 목록에 있다
    private static func settingKeys() {
        let raws = SettingKey.allCases.map(\.rawValue)
        check(Set(raws).count == raws.count && MusicSource.allCases.allSatisfy { $0.key.rawValue == "music.source.\($0.rawValue)" },
              "설정 키: 저장 이름이 겹치지 않고 음악 앱별 키가 모두 있음", "\(raws.count)개")
    }

    /// 노치를 띄울 화면(2026-12-29): 내장은 늘, 외장은 켠 것만, 예전 설정(내장, 선택, 전체)을 이어받음
    private static func displayChoice() {
        let three: [(id: String, builtin: Bool)] = [("D", false), ("M", true), ("S", false)]
        let some = DisplayChoice(external: ["D": true, "S": false], newOn: true)
        check(some.targets(three, fallback: "M") == ["M", "D"], "표시 화면: 세 대 중 내장과 켠 외장 하나에만, 내장 먼저")
        check(some.targets(three + [("N", false)], fallback: "M") == ["M", "D", "N"], "표시 화면: 새 모니터는 새 모니터 설정을, 기억한 모니터는 제 값을 따름")
        check(DisplayChoice().targets(three, fallback: "M") == ["M"], "표시 화면: 기본은 내장만")
        check(some.targets([("D", false), ("S", false)], fallback: "S") == ["D"]
              && DisplayChoice().targets([("D", false), ("S", false)], fallback: "S") == ["S"],
              "표시 화면: 맥북을 덮으면 켠 외장에, 켠 외장이 없으면 주 화면에")
        func old(_ v: [String: Any]) -> DisplayChoice { DisplayChoice.stored { v[$0] } }
        check(old([:]) == DisplayChoice() && old(["display.mode": "builtin", "display.screen": "D"]) == DisplayChoice()
              && old(["display.mode": "selected", "display.screen": "D"]) == DisplayChoice(external: ["D": true])
              && old(["display.mode": "all"]) == DisplayChoice(newOn: true),
              "표시 화면: 예전 설정(내장, 선택, 전체)을 이어받음")
        check(old(["display.mode": "all", "display.external": ["D": false], "display.newOn": false]) == DisplayChoice(external: ["D": false]),
              "표시 화면: 새 설정이 있으면 예전 설정을 쓰지 않음")
    }

    /// 알림을 띄울 화면(2026-12-29): 노치를 띄운 화면 가운데 끄지 않은 화면, 하나도 없으면 첫 화면
    private static func notiScreens() {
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

    /// 메뉴 막대 아이콘 피하기(2026-12-29): 모든 표시의 오른쪽 끝이 아이콘 앞에 멈추고, 왼쪽도 막히면 줄어든다
    private static func barRoom() {
        // 자리 읽기: 실제로 읽은 DELL 화면의 자리(2026-12-29), 밀려난 아이콘과 넓은 빈 아이콘은 뺀다
        let builtin = CGRect(x: 0, y: 0, width: 1800, height: 1169), dell = CGRect(x: -177, y: -1440, width: 2560, height: 1440)
        let icons = [(1774, 49), (1839, 46), (1907, 21), (1940, 34), (1972, 46), (2024, 24), (2062, 24), (2101, 22), (2130, 66),
                     (2204, 26), (2246, 22), (2284, 26), (2324, 37)].map { CGRect(x: $0.0, y: -1437, width: $0.1, height: 24) }
        let menu = CGRect(x: 132, y: -1440, width: 55, height: 30)
        let use = MenuBarUse.measure(items: icons, menuEnd: menu, screens: [builtin, dell], last: nil)
        check(use == MenuBarUse(menus: 364, icons: 609), "메뉴 막대 자리: 앱 메뉴와 아이콘의 폭", "\(String(describing: use))")
        let pushed = icons + [CGRect(x: 200, y: -1437, width: 24, height: 24), CGRect(x: -8000, y: -1437, width: 9700, height: 24)]
        check(MenuBarUse.measure(items: pushed, menuEnd: nil, screens: [builtin, dell], last: use) == use,
              "메뉴 막대 자리: 화면 밖으로 민 아이콘은 빼고, 앱 메뉴를 못 읽으면 지난 값")
        check(MenuBarUse.measure(items: [], menuEnd: menu, screens: [builtin, dell], last: use) == nil, "메뉴 막대 자리: 아이콘을 못 읽으면 바꾸지 않음")

        // 모든 표시: 넉넉함(가운데), 오른쪽이 좁음(왼쪽으로), 양쪽이 좁음(줄어듦)
        let kinds: [(String, (NotchController) -> Void)] = [
            ("빈 알약", { _ in }), ("음악", { $0.updateMusic(song("아주 긴 노래 제목입니다 정말로", playing: true)) }),
            ("통화", { $0.updateVoice(VoiceState(connected: true)) }),
            ("음악과 통화", { $0.updateMusic(song("A", playing: true)); $0.updateVoice(VoiceState(connected: true)) }),
            ("볼륨", { $0.showHUD(HUDState(kind: .volume, level: 0.5)) }), ("밝기", { $0.showHUD(HUDState(kind: .brightness, level: 0.5)) }),
            ("입력 소스", { $0.showHUD(HUDState(kind: .input, level: 0, glyph: "A", options: ["한", "A"])) }),
            ("곡 정보", { $0.updateMusic(song("A", playing: true)); $0.updateMusic(song("B", playing: true)) }),
        ]
        var bad: [String] = []
        for (name, make) in kinds {
            let c = freshController(island: true), m = c.model
            make(c)
            let full = m.shapeWidth
            m.barRoom = BarRoom(left: 900, right: 700)
            if m.shapeShift != 0 || m.shapeWidth != full { bad.append("\(name) 넉넉함") }
            for (left, right, shrinks) in [(CGFloat(600), CGFloat(20), false), (90, 20, true)] {
                m.barRoom = BarRoom(left: left, right: right)
                let side = m.sideCapsuleShown ? Island.splitGap + m.sideCapsuleWidth : 0
                let end = m.shapeShift + m.shapeWidth / 2 + side
                if end > right || end < right - 1.5 { bad.append("\(name) 오른쪽 끝 \(end)") }
                if !shrinks && m.shapeWidth != full { bad.append("\(name) 줄어듦") }
                if shrinks && m.shapeWidth > full { bad.append("\(name) 넓어짐") }
            }
            m.dashboard = true
            if m.shapeShift != 0 || m.shapeWidth != m.dashboardWidth { bad.append("\(name) 알림 센터") }
        }
        check(bad.isEmpty, "아이콘 피하기: 모든 표시의 오른쪽 끝이 아이콘 앞에 멈추고 알림 센터는 가운데", bad.joined(separator: ", "))

        let c = freshController(island: true)
        c.updateMusic(song("아주 긴 노래 제목입니다 정말로", playing: true))
        c.model.barRoom = BarRoom(left: 70, right: 20)
        check(c.model.shapeWidth == 90 && c.model.shapeShift - 45 >= -70, "아이콘 피하기: 양쪽이 막히면 음악 캡슐이 남은 자리만큼 줄어듦", "\(c.model.shapeWidth)")
        let idle = freshController(island: true)
        idle.model.barRoom = BarRoom(left: 5, right: 5)
        check(!idle.model.shapeVisible, "아이콘 피하기: 자리가 없으면 빈 알약(날짜, 시간)을 숨김")
        let notch = freshController(island: false)
        notch.updateMusic(song("A", playing: true))
        let w = notch.model.shapeWidth
        notch.setBarUse(MenuBarUse(menus: 600, icons: 900))
        check(notch.model.barRoom == nil && notch.model.shapeWidth == w && notch.model.shapeShift == 0, "아이콘 피하기: 실제 노치는 그대로")
    }

    /// 음악 앱 직접 읽기를 켤 때: 웹 브라우저나 설정에서 뺀 앱이 재생 중이면, 또는 재생 정보가 비었는데 음악 앱이 켜져 있으면(2026-12-17)
    private static func scriptedAsk() {
        let emptyRunning = ScriptedMusic.shouldAsk(nowPlayingBundle: "", runningMusicApp: true)
        let emptyNone = ScriptedMusic.shouldAsk(nowPlayingBundle: "", runningMusicApp: false)
        let web = ScriptedMusic.shouldAsk(nowPlayingBundle: "com.google.Chrome", runningMusicApp: true)
        check(emptyRunning && !emptyNone && web, "음악 앱 직접 읽기: 재생 정보가 비어도 음악 앱이 켜져 있으면 물어봄, 꺼져 있으면 묻지 않음")
    }

    /// 재생 막대로 옮긴 직후의 옛 위치: 스포티파이에서 받은 순서 그대로(100초를 누르고 0.85초 뒤 30초를 누름, 2026-12-22)
    private static func seekGuard() {
        let t0 = Date()
        func at(_ dt: Double) -> Date { t0.addingTimeInterval(dt) }
        func info(_ e: Double, _ dt: Double, playing: Bool = false, title: String = "곡") -> MusicState {
            var m = song(title, playing: playing)
            m.elapsed = e; m.timestamp = at(dt); m.rate = playing ? 1 : 0; m.duration = 197
            return m
        }
        var g = SeekGuard()
        g.seeked(to: 100, in: info(60, 0), now: at(0))
        let first = g.filter(info(100, 0.2), now: at(0.2)).elapsed
        g.seeked(to: 30, in: info(100, 0.2), now: at(0.85))
        let late = g.filter(info(100, 0.96), now: at(0.97)).elapsed        // 100초의 두 번째 알림이 늦게 옴
        let heldLate = g.held
        let arrived = g.filter(info(30, 1.03), now: at(1.04)).elapsed
        check(first == 100 && late == 30 && heldLate && arrived == 30 && !g.held, "재생 막대: 옮긴 직후에 온 옛 위치를 무시함")
        // 재생 중: 옮긴 곳부터 흘러간 위치로 보인다
        g.seeked(to: 30, in: info(100, 0, playing: true), now: at(0))
        let play = g.filter(info(100, 0, playing: true), now: at(1)).position(at: at(1))
        // 기간이 지나면 받은 위치를 그대로 쓰고, 다른 곡이면 바로 받아들인다
        let expired = g.filter(info(100, 1.6), now: at(1.6)).elapsed
        g.seeked(to: 30, in: info(100, 0), now: at(0))
        let other = g.filter(info(0, 0.3, title: "다음 곡"), now: at(0.3)).elapsed
        check(abs(play - 31) < 0.01 && expired == 100 && other == 0, "재생 막대: 재생 중, 기간이 지난 뒤, 다른 곡")
    }

    /// 음악 닫기(×): 다음 곡, 일시정지 후 다시 재생에도 숨긴 채로, 다른 앱이 재생하면 풀림
    private static func musicHide() {
        var h = MusicHide(bundle: "com.spotify.client")
        let next = h.filter(song("다음 곡", playing: true)).hasTrack
        let paused = h.filter(song("다음 곡", playing: false)).hasTrack
        let resumed = h.filter(song("다음 곡", playing: true)).hasTrack
        let otherPaused = h.filter(song("영상", playing: false, bundle: "com.google.Chrome")).hasTrack && h.bundle != nil
        let other = h.filter(song("영상", playing: true, bundle: "com.google.Chrome")).hasTrack
        let back = h.filter(song("다음 곡", playing: true)).hasTrack
        check(!next && !paused && !resumed && otherPaused && other && h.bundle == nil && back,
              "음악 닫기: 다음 곡, 일시정지 후 재생에도 숨김, 다른 앱이 재생하면 풀림")
    }

    /// 아일랜드를 macOS 27.3 시스템 알약에 맞춘 값(2026-12-17 측정): 높이 24pt(막대가 낮으면 위아래 3pt), 위아래 가운데,
    /// 글자 12pt, 바탕 70%(펼치면 불투명), 비활성 화면에서 35%(펼쳤거나 마우스를 올렸으면 그대로)
    private static func islandSystemMatch() {
        let sizes = [24, 30, 37, 39].map { Island.height(menuBar: CGFloat($0)) }
        let gaps = [Island.topGap(menuBar: 30), Island.topGap(menuBar: 39, scale: 2), Island.topGap(menuBar: 39, scale: 1)]
        check(sizes == [18, 24, 24, 24] && gaps == [3, 7.5, 8] && Island.textSize(height: 24) == 12,
              "아일랜드 크기: 높이 24pt(막대 24pt면 18pt), 위아래 가운데(화면 픽셀에 맞춤), 글자 12pt", "높이 \(sizes), 위 여백 \(gaps)")
        let c = freshController(island: true)
        let idle = (c.model.shapeFillOpacity, c.model.shapeGroupOpacity)
        c.model.menuBarActive = false
        let dim = c.model.shapeGroupOpacity
        c.model.dashboard = true
        let open = (c.model.shapeFillOpacity, c.model.shapeGroupOpacity)
        let n = freshController(island: false)
        n.model.menuBarActive = false
        check(idle == (0.7, 1) && dim == 0.35 && open == (1, 1) && n.model.shapeFillOpacity == 1 && n.model.shapeGroupOpacity == 1,
              "아일랜드 색: 바탕 70%, 비활성 화면 35%, 펼치면 불투명, 노치는 그대로", "평소 \(idle), 비활성 \(dim), 펼침 \(open)")
    }

    /// 전체 화면 숨기기: 빈 아일랜드의 날짜 글자도 알약과 함께 숨고, 나오면 다시 보인다(2026-12-15)
    private static func fullscreenIdle() {
        let c = freshController(island: true)
        // 대기 표시가 "숨김"이면(이 Mac의 설정) 평소에도 알약이 없다
        let before = c.model.islandIdle == .hidden || (c.model.idleTextShown && c.model.shapeVisible)
        c.model.fullscreen = true
        let hidden = !c.model.idleTextShown && !c.model.shapeVisible
        c.model.fullscreen = false
        check(before && hidden && (c.model.idleTextShown || c.model.islandIdle == .hidden), "전체 화면: 빈 아일랜드의 날짜, 시간 글자도 알약과 함께 숨음",
              "평소 \(before), 전체 화면에서 숨음 \(hidden)")
    }

    /// 알림 센터 버튼 이름: macOS 문구 표에서 여러 언어의 이름을 읽음(한국어, 영어, 일본어, 중국어)
    private static func systemLabels() {
        let close = ["닫기", "Close", "閉じる", "关闭"], clear = ["지우기", "Clear", "消去", "清除"]
        check(close.allSatisfy(SystemLabels.close.contains) && clear.allSatisfy(SystemLabels.clear.contains),
              "알림 센터 버튼 이름: macOS 언어별 닫기, 지우기를 모두 앎", "닫기 \(SystemLabels.close.count)개, 지우기 \(SystemLabels.clear.count)개")
    }

    /// 설정 창 닫기 단축키: ⌘W, ⌘C(한글 자판 글자여도 키 위치로), 다른 조합은 닫지 않음
    private static func settingsCloseKeys() {
        func key(_ code: UInt16, _ ch: String, _ mods: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0, windowNumber: 0,
                             context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code)!
        }
        let closes = [key(13, "w", .command), key(8, "c", .command), key(13, "ㅈ", .command), key(8, "ㅊ", .command)]
        let keeps = [key(13, "w", [.command, .shift]), key(8, "c", [.command, .option]), key(0, "a", .command), key(13, "w", [])]
        check(closes.allSatisfy(SettingsWindow.isCloseKey) && !keeps.contains(where: SettingsWindow.isCloseKey),
              "설정 창 닫기: ⌘W, ⌘C(한글 입력 중 포함)만 닫고 다른 조합은 그대로")
    }

    // MARK: 입력 소스(2026-12-08)

    /// 입력 소스 글자: 그 언어의 문자, 일본어 입력기는 모드마다, 라틴 문자 언어는 언어 코드 두 글자
    private static func inputGlyphs() {
        let g = InputSourceWatcher.glyph
        let jp = "com.apple.inputmethod.Kotoeri.RomajiTyping"
        let cases: [(String, String, String)] = [
            ("ko", "com.apple.inputmethod.Korean.2SetKorean", "한"), ("en", "com.apple.keylayout.ABC", "A"), ("", "x", "A"),
            ("ja", jp + ".Japanese", "あ"), ("ja", jp + ".Japanese.Katakana", "ア"), ("ja", jp + ".Japanese.HalfWidthKana", "ｱ"),
            ("ja", jp + ".Japanese.FullWidthRoman", "Ａ"), ("en", jp + ".Roman", "A"),
            ("zh-Hans", "com.apple.inputmethod.SCIM.ITABC", "中"), ("zh-Hant", "com.apple.inputmethod.TCIM.Zhuyin", "中"),
            ("ru", "com.apple.keylayout.Russian", "Я"), ("ar", "com.apple.keylayout.Arabic", "ع"), ("el", "com.apple.keylayout.Greek", "Ω"),
            ("fr", "com.apple.keylayout.French", "FR"), ("de", "com.apple.keylayout.German", "DE"),
        ]
        let wrong = cases.filter { g($0.0, $0.1) != $0.2 }.map { "\($0.0) \(g($0.0, $0.1))" }
        check(wrong.isEmpty, "입력 소스 글자: 한국어 한, 영어 A, 일본어 あ ア ｱ Ａ, 중국어 中, 러시아어 Я, 아랍어 ع, 그리스어 Ω, 프랑스어 FR",
              wrong.joined(separator: ", "))
        let all = InputSourceWatcher.enabled()
        check(!all.isEmpty && all.allSatisfy { !$0.id.isEmpty && !$0.glyph.isEmpty }, "입력 소스 목록: 켜 둔 입력 소스를 읽음", "\(all.count)개")
    }

    /// 입력 소스 칸: 두 개에서 네 개까지 칸, 다섯 개 이상이거나 같은 글자가 겹치면 지금 글자와 이름, 폭은 칸 수만큼
    private static func inputLayouts() {
        func src(_ g: String, _ n: String = "") -> InputSourceWatcher.Source { .init(id: "id." + g + n, glyph: g, name: n.isEmpty ? g : n) }
        let seg = InputSourceWatcher.segments
        let ae = [src("A"), src("あ")], four = [src("한"), src("A"), src("あ"), src("中")]
        check(seg(ae, ae[1]) == ["A", "あ"] && seg([src("한"), src("中")], src("中")) == ["한", "中"], "입력 소스 칸: 영/일 A | あ, 한/중 한 | 中")
        check(seg(four, four[3]) == ["한", "A", "あ", "中"], "입력 소스 칸: 네 개까지 칸")
        check(seg(four + [src("Я")], src("Я")) == nil, "입력 소스 칸: 다섯 개 이상이면 지금 글자와 이름")
        let dup = [src("A", "ABC"), src("A", "Dvorak")]
        check(seg(dup, dup[1]) == nil && InputSourceWatcher.state(for: dup[1], in: dup).name == "Dvorak",
              "입력 소스 칸: 같은 글자가 겹치면(ABC, Dvorak) 지금 글자와 이름")
        check(seg([src("A")], src("A")) == nil && seg(ae, src("中")) == nil, "입력 소스 칸: 하나뿐이거나 목록에 없는 소스면 칸 없음")

        for island in [false, true] {
            let form = island ? "아일랜드" : "노치"
            var widths: [CGFloat] = []
            for n in 2...4 {
                let c = freshController(island: island)
                let opts = Array(four.prefix(n))
                c.showHUD(InputSourceWatcher.state(for: opts[n - 1], in: opts))
                widths.append(c.model.shapeWidth)
            }
            let step = c2(widths)
            let seg = freshController(island: island).model.inputSegment
            // 노치는 양쪽 날개를 함께 넓혀 칸 두 개만큼, 아일랜드는 칸 하나만큼(두세 칸은 빈 알약 최소 폭(날짜 폭)에 걸려
            // 덜 넓어지거나 그대로일 수 있다. 2026-12-17 알약을 24pt로 낮춰 칸이 작아진 뒤로 세 칸도 최소 폭 안에 든다)
            let ok = island ? (step.0 >= 0 && step.0 <= seg + 0.5 && step.1 > 0 && step.1 <= seg + 0.5)
                            : (abs(step.0 - seg * 2) < 0.5 && abs(step.1 - seg * 2) < 0.5)
            check(ok, "입력 소스 폭(\(form)): 칸이 늘수록 넓어짐(칸 하나만큼)", widths.map { "\(Int($0))" }.joined(separator: ", "))
            let short = freshController(island: island), long = freshController(island: island)
            short.showHUD(InputSourceWatcher.state(for: dup[1], in: dup))
            let longName = [src("A", "U.S. International – PC with a very long name"), src("A", "ABC")]
            long.showHUD(InputSourceWatcher.state(for: longName[0], in: longName))
            let cap = long.model.inputBlock - long.model.inlineArtSize * 1.5
            check(short.model.inputOptions.isEmpty && short.model.shapeWidth < long.model.shapeWidth
                  && abs(cap - InlineMetrics.inputNameMax) < 0.5,
                  "입력 소스 폭(\(form)): 이름 표시는 이름 길이만큼, 긴 이름은 최대 폭에서 줄임", "\(Int(short.model.shapeWidth)), \(Int(long.model.shapeWidth))")
            // 칸 구성이 같으면 글자만 바뀐다(원이 미끄러짐), 한/A로 돌아오면 원래 폭
            let c = freshController(island: island), base = freshController(island: island)
            c.showHUD(InputSourceWatcher.state(for: ae[1], in: ae))
            c.showHUD(InputSourceWatcher.state(for: ae[0], in: ae))
            let slid = c.model.inputGlyph == "A" && c.model.inputOptions == ["A", "あ"]
            c.showHUD(HUDState(kind: .input, level: 0, glyph: "한"))
            base.showHUD(HUDState(kind: .input, level: 0, glyph: "한"))
            check(slid && abs(c.model.shapeWidth - base.model.shapeWidth) < 0.5, "입력 소스(\(form)): 같은 칸에서 글자만 바뀌고, 한/A로 돌아오면 원래 폭")
        }
        func c2(_ w: [CGFloat]) -> (CGFloat, CGFloat) { (w[1] - w[0], w[2] - w[1]) }
    }

    // MARK: 멈춤 위치

    /// 스포티파이가 멈추는 순간 보내는 "멈춤, 마지막 재생 시작 위치, 그때 시각, 속도 1"은 지금 위치로 고쳐 읽는다(재생바가 되돌아가지 않게)
    private static func pausedPositionRule() {
        let now = Date()
        let stale = MusicMonitor.pausedPosition(elapsed: 2.5, rate: 1, timestamp: now.addingTimeInterval(-2.6), playing: false, duration: 194, now: now)
        check(abs(stale.elapsed - 5.1) < 0.01 && stale.timestamp == now, "멈춤 위치: 지난 기준 시각과 속도로 지금 위치를 셈", "\(stale.elapsed)")
        let real = MusicMonitor.pausedPosition(elapsed: 5.6, rate: nil, timestamp: now, playing: false, duration: 194, now: now)
        check(real.elapsed == 5.6, "멈춤 위치: 속도가 없는 실제 멈춤 정보는 그대로")
        let playing = MusicMonitor.pausedPosition(elapsed: 2.5, rate: 1, timestamp: now.addingTimeInterval(-2.6), playing: true, duration: 194, now: now)
        check(playing.elapsed == 2.5, "멈춤 위치: 재생 중 정보는 그대로(재생바가 기준 시각부터 셈)")
        let end = MusicMonitor.pausedPosition(elapsed: 190, rate: 1, timestamp: now.addingTimeInterval(-10), playing: false, duration: 194, now: now)
        check(end.elapsed == 194, "멈춤 위치: 곡 길이를 넘지 않음")
    }

}
