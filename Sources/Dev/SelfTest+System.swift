// SelfTest+System.swift: 논리 점검 중 겹친 동작, 통화, OSD, 전체 화면, 설정

import Cocoa
import SwiftUI
import CoreAudio

extension SelfTest {
    // MARK: 볼륨 0 음소거(2026-12-08)

    /// 볼륨 키로 0까지 내리면 음소거를 켜고(블루투스 스피커가 0에서도 소리를 내던 문제), 음소거 중에 올리면 끈다
    static func volumeZeroMute() {
        let toZero = MediaKeyTap.muteAfterVolumeKey(newLevel: 0, up: false, muted: false)
        let stayZero = MediaKeyTap.muteAfterVolumeKey(newLevel: 0, up: false, muted: true)
        let upFromMute = MediaKeyTap.muteAfterVolumeKey(newLevel: 1.0 / 16, up: true, muted: true)
        let normal = MediaKeyTap.muteAfterVolumeKey(newLevel: 0.5, up: false, muted: false)
        check(toZero == true && stayZero == nil && upFromMute == false && normal == nil,
              "볼륨 키: 0이 되면 음소거, 음소거 중에 올리면 해제, 그 밖에는 그대로")
    }

    // MARK: fn 키와 Esc(2027-01-02 전용 스레드로 옮김)

    /// fn을 혼자 짧게 눌렀다 뗄 때만 이모지 패널을 열고, Esc는 패널이 열려 있을 때만 가로챈다. 글자 키는 늘 그대로 넘긴다.
    static func fnKeyRules() {
        typealias D = FnKeyTap.Detector
        let fn = CGEventFlags.maskSecondaryFn
        var d = D()
        let alone = [d.feed(keyDown: false, keycode: 63, flags: fn, emojiOpen: false, at: 0),
                     d.feed(keyDown: false, keycode: 63, flags: [], emojiOpen: false, at: 0.2)]
        d = D()
        let long = [d.feed(keyDown: false, keycode: 63, flags: fn, emojiOpen: false, at: 0),
                    d.feed(keyDown: false, keycode: 63, flags: [], emojiOpen: false, at: 0.7)]
        d = D()
        let combo = [d.feed(keyDown: false, keycode: 63, flags: fn, emojiOpen: false, at: 0),
                     d.feed(keyDown: true, keycode: 9, flags: fn, emojiOpen: false, at: 0.1),
                     d.feed(keyDown: false, keycode: 63, flags: [], emojiOpen: false, at: 0.2)]
        d = D()
        let shift = [d.feed(keyDown: false, keycode: 63, flags: fn, emojiOpen: false, at: 0),
                     d.feed(keyDown: false, keycode: 56, flags: [fn, .maskShift], emojiOpen: false, at: 0.1),
                     d.feed(keyDown: false, keycode: 63, flags: .maskShift, emojiOpen: false, at: 0.2)]
        check(alone == [.swallow, .fnTap] && long == [.swallow, .swallow] && combo == [.swallow, .pass, .swallow] && shift == [.swallow, .pass, .swallow],
              "fn 키: 혼자 짧게 눌렀다 뗄 때만 이모지 패널, 길게 누르거나 다른 키와 함께면 아님",
              "혼자 \(alone), 길게 \(long), fn+V \(combo), fn+Shift \(shift)")
        d = D()
        let esc = [d.feed(keyDown: true, keycode: 53, flags: [], emojiOpen: false, at: 0),
                   d.feed(keyDown: true, keycode: 53, flags: [], emojiOpen: true, at: 1),
                   d.feed(keyDown: true, keycode: 0, flags: [], emojiOpen: true, at: 2)]
        check(esc == [.pass, .escape, .pass], "Esc: 이모지 패널이 열려 있을 때만 가로채고, 글자 키는 늘 넘김", "\(esc)")
    }

    // MARK: 입력 소스를 빠르게 잇달아 바꿀 때(2027-01-02)

    /// 한 번 보인 칸은 0.15초 두고, 그동안의 전환은 쌓지 않는다. 지나면 그때의 실제 소스로 바로 간다.
    static func inputPace() {
        typealias P = InputSourceWatcher.Pace
        var p = P()
        p.shown = "A"
        let first = p.feed("K", at: 10), same = p.feed("K", at: 10.01)
        var waits = true
        for (i, id) in ["A", "K", "A"].enumerated() {   // 유지하는 동안 세 번 더
            let s = p.feed(id, at: 10.03 + 0.03 * Double(i))
            if id == "K" { waits = waits && s == .none } else if case .wait(let left) = s { waits = waits && left <= P.hold } else { waits = false }
        }
        let latest = p.feed("A", at: 10.16), back = p.feed("A", at: 10.2), later = p.feed("K", at: 10.5)
        check(first == .show && same == .none && waits && latest == .show && p.shown == "K" && back == .none && later == .show,
              "입력 소스: 빠르게 바꿔도 0.15초 뒤 지금 소스로 바로 가고 밀리지 않음",
              "처음 \(first), 같음 \(same), 유지 \(waits), 최신 \(latest), 그대로 \(back), 나중 \(later)")
    }

    // MARK: 전체 화면(2026-12-07)

    /// 전체 화면 판정(다른 앱 창이 화면을 바닥까지 덮고 맨 위나 노치 바로 아래에서 시작)과, 전체 화면일 때 보일 것:
    /// 음악과 통화, 빈 모양은 숨기고 알림과 OSD는 띄운다.
    static func fullscreenRules() {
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

    // MARK: 겹친 동작(전환 중에 또 다른 일이 일어날 때)

    /// 한 단계가 끝날 때마다 화면 상태가 서로 맞는지 본다. 애니메이션은 상태를 바꾼 뒤 따로 움직이므로,
    /// 일을 잇달아 일으키는 것은 "전환이 끝나기 전에 다음 일이 오는 것"과 같다.
    static func consistent(_ c: NotchController, _ form: String, _ step: String, _ bad: inout [String]) {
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
        if m.sideTimer && (m.timerInside || !m.timer.active || m.dashboard) { p.append("타이머 알약이 떠서는 안 됨") }
        if m.voiceLayout && !m.hasNotch { p.append("아일랜드에서 노치용 통화 배치") }
        if m.inline == .notification && m.item == nil { p.append("알림 표시인데 알림 없음") }
        if !p.isEmpty { bad.append("\(step): " + p.joined(separator: ", ")) }
    }

    static func overlapping() {
        // 앞의 점검들이 만든 창 수십 개를 먼저 그려 둔다. 아래에서 기다리는 동안 한꺼번에 그리면 0.35초가 1.5초를 넘겨,
        // 볼륨 표시 시간이 지난 채로 확인하게 된다(2027-01-01 바쁜 Mac에서 가끔 실패하던 까닭)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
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

    static func audioOutputs() {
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

    static func minimumOS() {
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

    /// 통화 카드의 눈 버튼: 노치와 아일랜드에서 통화 표시만 숨기고, 통화 카드는 그대로, 마이크나 헤드셋이 바뀌면 잠깐 보임, 연결이 끊기면 풀림
    static func voiceHide() {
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

    /// 통화 파형(2026-12-30): 주황과 초록의 몫, 막대 높이, 소리 받기를 켜고 끄는 규칙, 디스코드 프로세스 고르기, 파형 자리의 폭
    static func voiceWave() {
        // 몫: 왼쪽 끝은 주황만, 오른쪽 끝은 초록만, 가운데는 반반, 왼쪽에서 오른쪽으로 줄어든다
        let shares = (0..<9).map { VoiceWaveMath.micShare(Double($0) / 8) }
        check(abs(shares[0] - 1) < 1e-9 && abs(shares[8]) < 1e-9 && abs(shares[4] - 0.5) < 1e-9
              && zip(shares, shares.dropFirst()).allSatisfy { $0 > $1 },
              "통화 파형: 주황의 몫은 왼쪽 1, 가운데 0.5, 오른쪽 0", shares.map { String(format: "%.2f", $0) }.joined(separator: " "))
        let loud: [Float] = [0.8, 1, 0.9, 0.7, 0.6]
        let mic = VoiceWaveMath.bars(loud, count: 9, centerLeft: true), spk = VoiceWaveMath.bars(loud, count: 9, centerLeft: false)
        check(mic[0] > 0.7 && mic[8] == 0 && spk[8] > 0.7 && spk[0] == 0, "통화 파형: 주황은 왼쪽 끝이 크고 오른쪽 끝은 없음, 초록은 그 반대",
              String(format: "주황 %.2f~%.2f, 초록 %.2f~%.2f", mic[0], mic[8], spk[0], spk[8]))
        check(mic[4] > 0.2 && spk[4] > 0.2, "통화 파형: 가운데 막대에는 두 색이 모두 있음", String(format: "%.2f / %.2f", mic[4], spk[4]))
        check(mic.allSatisfy { $0 >= 0 && $0 <= 1 } && spk.allSatisfy { $0 >= 0 && $0 <= 1 }, "통화 파형: 막대 높이는 0~1")
        let quiet = VoiceWaveMath.bars([0.05, 0.06, 0.04, 0.03, 0.02], count: 9, centerLeft: true)
        check(quiet.allSatisfy { $0 == 0 } && VoiceWaveMath.bars(nil, count: 9, centerLeft: true).allSatisfy { $0 == 0 },
              "통화 파형: 방 소음 정도의 세기와 값이 없을 때는 막대 없이 점만")

        // 규칙: 통화 중이고 파형이 보일 때만 소리를 받고, 마이크는 음소거가 아니고 권한이 있을 때만 연다
        func rule(_ v: VoiceState, on: Bool = true, visible: Bool = true, mic: Bool = true) -> VoiceWaveRule {
            VoiceWaveRule(enabled: on, visible: visible, voice: v, micAllowed: mic)
        }
        let talk = VoiceState(connected: true)
        check(rule(talk).speaker && rule(talk).mic, "통화 파형 규칙: 통화 중이고 보이면 디스코드 소리와 마이크를 받음")
        check(!rule(VoiceState()).active && !rule(VoiceState()).speaker && !rule(VoiceState()).mic, "통화 파형 규칙: 통화가 아니면 아무것도 받지 않음")
        check(rule(VoiceState(connected: true, muted: true)).speaker && !rule(VoiceState(connected: true, muted: true)).mic,
              "통화 파형 규칙: 마이크 음소거면 마이크는 열지 않고 상대 목소리만")
        check(!rule(VoiceState(connected: true, muted: true, deafened: true)).active, "통화 파형 규칙: 헤드셋 음소거면 아무것도 받지 않음")
        check(rule(talk, mic: false).speaker && !rule(talk, mic: false).mic, "통화 파형 규칙: 마이크 권한이 없으면 상대 목소리만")
        check(rule(talk, visible: false).active && !rule(talk, visible: false).speaker && !rule(talk, visible: false).mic,
              "통화 파형 규칙: 안 보이면(음악과 함께, 알림 센터, 화면 잠금) 받지 않음")
        check(!rule(talk, on: false).active, "통화 파형 규칙: 설정에서 끄면 받지 않음")

        // 디스코드 프로세스: 정식판 본체와 도우미만(통화 상태를 읽는 대상과 같다)
        check(DiscordAudio.matches("com.hnc.Discord") && DiscordAudio.matches("com.hnc.Discord.helper.Renderer")
              && !DiscordAudio.matches("com.hnc.DiscordPTB") && !DiscordAudio.matches("com.hnc.DiscordCanary.helper")
              && !DiscordAudio.matches("com.spotify.client"), "통화 파형: 디스코드 정식판의 본체와 도우미 소리만 읽음")

        // 보임 신호와 자리: 통화만 뜬 표시에서만 보이고, 파형(노치 한 칸, 아일랜드 두 칸 폭)이 왼쪽 칸 안에 들어간다
        for island in [false, true] {
            let form = island ? "아일랜드" : "노치"
            let c = freshController(island: island)
            c.updateVoice(talk)
            let m = c.model
            let pair = island ? m.inlineSlotSize * 2 + Island.iconGap : m.inlineSlotSize
            let wing = (m.shapeWidth - m.notch.width) / 2
            let room = island ? m.shapeWidth / 2 : wing
            check(m.inline == .voice && m.inlineSlotInset + pair <= room + 0.5, "통화 파형(\(form)): 파형이 왼쪽 자리에 들어감",
                  String(format: "파형 %.1fpt + 여백 %.1fpt / 자리 %.1fpt", pair, m.inlineSlotInset, room))
            let n = island ? VoiceWaveLook.bars : VoiceWaveLook.notchBars, bar = m.inlineSlotSize * VoiceWaveLook.barRatio
            // 아일랜드는 막대 묶음을 가운데에, 노치는 막대가 칸을 양 끝까지 채운다
            let span = island ? bar * (CGFloat(n) + VoiceWaveLook.gapRatio * CGFloat(n - 1)) : waveBarX(n - 1, of: n, bar: bar, span: pair) + bar
            check(span <= pair + 0.5, "통화 파형(\(form)): 막대 \(n)개 묶음이 자리 안", String(format: "%.1f / %.1fpt", span, pair))
            c.updateMusic(song("A", playing: true))
            check(c.model.inline == .musicVoice, "통화 파형(\(form)): 음악과 함께면 통화만 뜬 표시가 아님(파형 없음)", "\(c.model.inline)")
        }
    }

    // MARK: 화면 동작과 알림 길(리팩토링 2단계, 2026-12-08)

    /// 화면 동작(NotchViewAction)은 컨트롤러의 handle 하나로, 노치 밖 일(NotchEvent)은 허브를 거쳐 앱으로 간다
    static func actionRouting() {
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
        c.onEvent(.voiceWaveVisible(true))
        check(got == ["dashboard(false)", "waveformVisible(false)", "voiceWaveVisible(false)"],
              "화면 동작: 대시보드, 음악 파형, 통화 파형은 허브가 모든 노치의 실제 상태로 모아 알림", got.joined(separator: ", "))
    }

    /// 새 화면의 노치는 공유 상태(SharedState) 하나로 다른 노치와 같은 상태가 된다(리팩토링 3단계)
    static func sharedStateReplay() {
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
    static func settingKeys() {
        let raws = SettingKey.allCases.map(\.rawValue)
        check(Set(raws).count == raws.count && MusicSource.allCases.allSatisfy { $0.key.rawValue == "music.source.\($0.rawValue)" },
              "설정 키: 저장 이름이 겹치지 않고 음악 앱별 키가 모두 있음", "\(raws.count)개")
    }

    /// 모니터를 꽂거나 뽑는 신호가 오면 노치를 다시 놓는지(ScreenList 하나가 받아 전한다). 신호만 흉내 낸다.
    static func screenChanges() {
        let list = ScreenList.shared, before = list.onChange
        var calls = 0
        list.onChange = { calls += 1 }
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        check(calls == 1 && list.list == ScreenInfo.connected, "화면 바뀜: 신호 한 번에 한 번 알리고 목록이 지금 화면과 같음", "\(calls)번")
        list.onChange = before
    }

    /// 노치를 띄울 화면(2026-12-29): 내장은 늘, 외장은 켠 것만, 예전 설정(내장, 선택, 전체)을 이어받음
    static func displayChoice() {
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

    /// 전체 화면 숨기기: 빈 아일랜드의 날짜 글자도 알약과 함께 숨고, 나오면 다시 보인다(2026-12-15)
    static func fullscreenIdle() {
        let c = freshController(island: true)
        // 대기 표시가 "숨김"이면(이 Mac의 설정) 평소에도 알약이 없다
        let before = c.model.islandIdle == .hidden || (c.model.idleTextShown && c.model.shapeVisible)
        c.model.fullscreen = true
        let hidden = !c.model.idleTextShown && !c.model.shapeVisible
        c.model.fullscreen = false
        check(before && hidden && (c.model.idleTextShown || c.model.islandIdle == .hidden), "전체 화면: 빈 아일랜드의 날짜, 시간 글자도 알약과 함께 숨음",
              "평소 \(before), 전체 화면에서 숨음 \(hidden)")
    }

    /// 설정 창 닫기 단축키: ⌘W, ⌘C(한글 자판 글자여도 키 위치로), 다른 조합은 닫지 않음
    static func settingsCloseKeys() {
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
    static func inputGlyphs() {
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
    static func inputLayouts() {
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

    /// 피드백 주소: 설문의 앱 정보만 채우고 종류는 비운다. 설문 주소가 없으면 GitHub 이슈
    static func feedback() {
        let form = "https://docs.google.com/forms/d/e/abc/viewform?usp=pp_url&entry.11=%EB%B2%84%EA%B7%B8+%EC%A0%9C%EB%B3%B4&entry.22=APPINFO"
        let u = Feedback.url(form: form, info: "NotchNoti 1.40, macOS 27.3, ko")
        let q = u.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
        check(q.map(\.name) == ["usp", "entry.22"] && q.last?.value == "NotchNoti 1.40, macOS 27.3, ko", "피드백: 설문에 앱 정보만 채움", u?.absoluteString ?? "없음")
        check(Feedback.url(form: "", info: "x")?.host == "github.com" && Feedback.url(form: "http://example.com/a?b=APPINFO", info: "x") == nil,
              "피드백: 설문 주소가 없으면 GitHub 이슈, 구글 설문이 아닌 주소는 열지 않음")
    }
}
