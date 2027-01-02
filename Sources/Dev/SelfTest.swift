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

    static func check(_ ok: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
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
        notiSenderHidden()
        maskScope()
        notiSources()
        minimumOS()
        overlapping()
        audioOutputs()
        concentric()
        notchUntouched()
        notchSlots()
        inlineMetricsTable()
        repeatCycle()
        voiceHide()
        voiceWave()
        actionRouting()
        sharedStateReplay()
        settingKeys()
        displayChoice()
        barRoom()
        notiScreens()
        playingScreens()
        screenChanges()
        notiPeek()
        previewClose()
        previewClicks()
        timers()
        calculator()
        clipboard()
        capture()
        systemTimerPill()
        settingsCloseKeys()
        systemLabels()
        feedback()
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
        fnKeyRules()
        inputPace()
        refitAfterRelayout()
        log("[점검] 논리 점검 끝: 통과 \(passes)개, 실패 \(failures)개")
        return failures == 0 ? 0 : 1
    }

    // MARK: 4. 곡 바뀜 판정

    static func song(_ title: String, playing: Bool, bundle: String = "com.spotify.client") -> MusicState {
        var m = MusicState()
        m.title = title; m.artist = "가수"; m.playing = playing; m.bundle = bundle; m.duration = 200; m.rate = playing ? 1 : 0
        return m
    }

    static func freshController(island: Bool) -> NotchController {
        let c = NotchController()
        c.model.hasNotch = !island
        c.model.notch = island ? CGSize(width: Island.idleWidth(height: 26), height: 26) : CGSize(width: 220, height: 38)
        return c
    }

    // MARK: 가릴 곳(인라인만, 인라인과 대시보드)

    /// 설정을 잠깐 바꿔 본다. 저장되지 않는 인자 영역(NSArgumentDomain)에 넣어 사용자의 실제 설정은 건드리지 않는다.
    static func withSettings(_ values: [String: Any], _ body: () -> Void) {
        let old = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        UserDefaults.standard.setVolatileDomain(old.merging(values) { _, new in new }, forName: UserDefaults.argumentDomain)
        body()
        UserDefaults.standard.setVolatileDomain(old, forName: UserDefaults.argumentDomain)
    }
}
