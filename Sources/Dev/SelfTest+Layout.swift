// SelfTest+Layout.swift: 논리 점검 중 아일랜드와 노치의 치수, 모양, 폭, 자리

import Cocoa
import SwiftUI
import CoreAudio

extension SelfTest {
    // MARK: 1. 아일랜드 치수

    static func islandTokens() {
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

    static func screenLayouts() {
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
    static func carvedDepth(_ path: Path, y: CGFloat, minX: CGFloat) -> CGFloat {
        var x = minX
        while x < minX + 20 {
            if path.contains(CGPoint(x: x + 0.05, y: y)) { return x - minX }
            x += 0.1
        }
        return 20
    }

    static func pinches() {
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

    // MARK: 5. 폭 규칙

    static func widthRules() {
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

    static func dateLink() {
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

    static func notiSizes() {
        let cases: [(String, String, String)] = [
            ("짧음", "홍길동", "응"),
            ("중간", "개발팀 프로젝트 공지방", "오늘 배포는 6시에 진행합니다"),
            ("긺", "아주 긴 보낸 사람 이름이 들어간 단체방", String(repeating: "아주 긴 메시지 본문 ", count: 8)),
        ]
        // 사용자 설정(비공개 등)에 따라 보이는 글자가 짧아지므로, 보낸 사람과 메시지를 표시하는 임시 설정에서 잰다
        withSettings(["noti.defaultRule": [String: String](), "noti.appRules": ["com.kakao.kakaotalkmac": ["sender": "full", "message": "show", "scope": "all"]]]) { notiSizeCases(cases) }
        for (value, want) in [("auto", 5.4), ("1", 1.4), ("2.5", 2.9), ("5", 5.4), ("9", 5.4), ("이상한 값", 5.4)] {
            withSettings(["noti.stay": value, "noti.defaultRule": [String: String](), "noti.appRules": [String: Any]()]) {
                let c = freshController(island: true)
                c.show(NotiItem(appName: "앱", bundleID: "com.example.stay", title: "홍길동", subtitle: nil, body: "응", icon: NSImage()))
                check(abs(c.notiUntil.timeIntervalSinceNow - want) < 0.3, "미리보기 표시 시간: \(value)", "\(c.notiUntil.timeIntervalSinceNow)초")
            }
        }
        let steps = Array(stride(from: 1.0, through: 5.0, by: 0.5))
        check(steps.map(NotiStay.text) == ["1", "1.5", "2", "2.5", "3", "3.5", "4", "4.5", "5"] && steps.allSatisfy { NotiStay.read(NotiStay.text($0)) == $0 }
              && NotiStay.snap(2.3) == 2.5 && NotiStay.snap(0) == 1 && NotiStay.read("") == 5,
              "미리보기 표시 시간: 1~5초를 0.5초 단위로 저장하고 다시 읽음, 고르지 않으면 5초")
    }

    /// 보낸 사람을 가린 아일랜드 알림: 이름 자리를 비우지 않고 아이콘 바로 옆에 본문을 둔다
    static func notiSenderHidden() {
        withSettings(["noti.defaultRule": ["sender": "hidden", "message": "hide"], "noti.appRules": [String: Any]()]) {
            let c = freshController(island: true), m = c.model
            c.show(NotiItem(appName: "앱", bundleID: "com.example.hidden", title: "홍길동", subtitle: nil, body: "안녕하세요", icon: NSImage()))
            let blank = m.shapeWidth - m.metrics.notiTextLeading - m.bodyWidth(m.displayBody) - m.metrics.notiTextTrailing
            check(m.islandBodyFits && abs(blank) < 0.5, "알림 규격(아일랜드): 보낸 사람을 가리면 빈자리 없이 본문만", "남는 폭 \(blank)")
        }
    }

    static func notiSizeCases(_ cases: [(String, String, String)]) {
        for island in [false, true] {
            let form = island ? "아일랜드" : "노치"
            var sizes: [NotiSize] = []
            for (label, title, body) in cases {
                let c = freshController(island: island)
                c.show(NotiItem(appName: "카카오톡", bundleID: "com.kakao.KakaoTalkMac", title: title, subtitle: nil, body: body, icon: NSImage()))
                let w = c.model.shapeWidth
                if island {
                    let m = c.model
                    let between = w - m.metrics.notiTextLeading - m.titleWidth(m.displayTitle) - m.bodyWidth(m.displayBody) - m.metrics.notiTextTrailing
                    let fits = between >= Island.textGap - 0.5
                    check(fits ? abs(between - Island.textGap) < 0.5 && m.islandBodyFits : w == 360,
                          "알림 규격(\(form)): \(label) 알림은 이름과 본문 사이가 14pt이거나 최대 폭 360pt", "폭 \(w), 사이 \(between)")
                } else {
                    let allowed = NotiSize.allCases.map { c.model.notch.width + $0.notchWing * 2 }
                    check(allowed.contains { abs($0 - w) < 0.5 }, "알림 규격(\(form)): \(label) 알림 폭이 두 규격 중 하나",
                          "\(w)pt, \(c.model.notiSize.label)")
                }
                sizes.append(c.model.notiSize)
            }
            check(sizes == sizes.sorted { $0.rawValue < $1.rawValue } && sizes.first == .small && sizes.last == .medium,
                  "알림 규격(\(form)): 짧을수록 작은 규격, 긴 알림은 보통에서 줄임", sizes.map(\.label).joined(separator: ", "))
        }
    }

    // MARK: 배치가 바뀐 뒤 인라인 폭(2026-12-08)

    /// 디스코드 통화 표시가 떠 있는 동안 알약 높이가 바뀌면(메뉴 막대를 다시 잼) 폭도 새 높이에 맞춰 다시 잰다
    static func refitAfterRelayout() {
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

    // MARK: 동심원(카드 모서리 = 대시보드 모서리 − 여백)

    static func concentric() {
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

    static func notchUntouched() {
        let m = freshController(island: false).model
        check(m.inlineArtSize == 28 && m.inlineSlotSize == 28 && m.inlineSlotInset == m.inlineArtMargin && m.inlineSlotTop == 0,
              "노치 치수: 커버 28pt, 위 여백 0", "커버 \(m.inlineSlotSize), 위 \(m.inlineSlotTop)")
        check(!m.voiceLayout || m.hasNotch, "노치 치수: 음악+통화 한 모양 배치는 노치에서만")
        check(m.dashHeaderExtra == 0 && m.musicCardInset == 0 && m.style.pinches && m.style.topGap == 0,
              "노치 치수: 대시보드 위쪽 줄, 카드, 위 여백이 노치 값")
        check(m.islandIdle == .empty, "노치 치수: 빈 노치에는 날짜나 시간을 보이지 않음")
    }

    /// 노치에 계속 떠 있는 표시는 모두 같은 폭(노치 + 양쪽 바깥 여백과 한 칸)이다(2027-01-02)
    static func notchSlots() {
        let run = TimerState(chosen: 300, total: 300, endsAt: Date().addingTimeInterval(200))
        for (name, music, voice, timer) in [("음악", true, false, false), ("통화", false, true, false), ("타이머", false, false, true),
                                            ("음악+통화", true, true, false), ("음악+타이머", true, false, true), ("모두", true, true, true)] {
            let c = freshController(island: false), m = c.model
            if voice { c.updateVoice(VoiceState(connected: true)) }
            if music { c.updateMusic(song("A", playing: true)); c.trackInfoUntil = .distantPast; c.refresh() }
            if timer { c.updateTimer(run) }
            check(m.shapeWidth == m.notch.width + (m.inlineSlotInset + m.inlineSlotSize) * 2, "노치 칸 폭: \(name)", "\(m.inline) \(m.shapeWidth)")
        }
    }

    // MARK: 인라인 치수 표(InlineMetrics)

    /// 2026-12-08 정리: 노치·아일랜드 치수를 NotchModel의 3항식에서 DesignSystem의 표로 옮겼다. 표 값이 예전 계산과 같은지,
    /// 폭 계산과 배치가 함께 읽는 글자 자리(알림, 곡 정보)가 칸 위치에서 나온 값인지 본다.
    static func inlineMetricsTable() {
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
                    ("마이크 묶음", m.voiceRightBlock, island ? side + icon * 2 + Island.iconGap : margin + art),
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

    /// 메뉴 막대 아이콘 피하기(2026-12-29): 모든 표시의 오른쪽 끝이 아이콘 앞에 멈추고, 왼쪽도 막히면 줄어든다
    static func barRoom() {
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
        check(notch.model.inline == .none && notch.model.shapeWidth == notch.model.notch.width && notch.model.shapeShift == 0,
              "아이콘 피하기: 실제 노치는 옮기지 않고 양쪽을 접음", "\(w) → \(notch.model.shapeWidth)")
        let free = notch.screenFrame.width / 2 - 400
        notch.setBarUse(MenuBarUse(menus: free, icons: free))
        check(notch.model.inline == .music && notch.model.shapeWidth == w, "아이콘 피하기: 자리가 나면 노치를 다시 폄", "\(notch.model.shapeWidth)")
    }

    /// 아일랜드를 macOS 27.3 시스템 알약에 맞춘 값(2026-12-17 측정): 높이 24pt(막대가 낮으면 위아래 3pt), 위아래 가운데,
    /// 글자 12pt, 바탕 70%(펼치면 불투명), 비활성 화면에서 35%(펼쳤거나 마우스를 올렸으면 그대로)
    static func islandSystemMatch() {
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
}
