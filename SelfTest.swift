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
        notchUntouched()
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
        check(Island.sideWidth(height: h) == (h - Island.iconSize(height: h)) + Island.iconSize(height: h) * 2 + Island.iconGap,
              "사이드 캡슐 폭 = 양 끝 여백 + 마이크 + 간격 + 헤드셋")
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
        }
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

    // MARK: 6. 노치 치수(아일랜드 값이 새지 않는지)

    private static func notchUntouched() {
        let m = freshController(island: false).model
        check(m.inlineArtSize == 28 && m.inlineCoverSize == 28 && m.inlineCoverInset == m.inlineArtMargin && m.inlineCoverTop == 0,
              "노치 치수: 커버 28pt, 위 여백 0", "커버 \(m.inlineCoverSize), 위 \(m.inlineCoverTop)")
        check(!m.voiceLayout || m.hasNotch, "노치 치수: 음악+통화 한 모양 배치는 노치에서만")
        check(m.dashHeaderExtra == 0 && m.musicCardInset == 0 && m.style.pinches && m.style.topGap == 0,
              "노치 치수: 대시보드 위쪽 줄, 카드, 위 여백이 노치 값")
        check(m.islandIdle == .empty, "노치 치수: 빈 노치에는 날짜나 시간을 보이지 않음")
    }
}
