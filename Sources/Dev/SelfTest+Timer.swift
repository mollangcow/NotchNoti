// SelfTest+Timer.swift: 논리 점검 중 타이머

import Cocoa

extension SelfTest {
    static func timers() {
        // 시간 글자와 직접 입력
        typealias T = TimerState
        check(T.clock(299) == "4:59" && T.clock(3661) == "1:01:01" && T.clock(-3) == "0:00", "타이머 글자: 분과 초, 1시간부터는 시간도")
        let inputs: [(String, TimeInterval?)] = [("5", 300), (" 90 ", 5400), ("1:30", 90), ("0:10", 10), ("1:00:00", 3600),
                                                 ("", nil), ("0", nil), ("abc", nil), ("1:75", nil), ("-3", nil), ("24:00:00", nil), ("1:2:3:4", nil)]
        for (text, want) in inputs { check(T.parse(text) == want, "타이머 직접 입력: \"\(text)\"", "\(String(describing: T.parse(text)))") }

        // 동작(시각을 바꿔 가며)
        var now = Date(timeIntervalSince1970: 1_000_000), shown = T()
        let f = TimerFeature(live: false, now: { now }) { shown = $0 }
        f.perform(.start(300))
        check(shown.active && shown.text(at: now) == "5:00" && shown.fraction(at: now) == 1, "타이머: 시작하면 고른 시간부터")
        now += 60
        f.check()
        check(shown.text(at: now) == "4:00" && abs(shown.fraction(at: now) - 0.8) < 0.001, "타이머: 1분 뒤 4:00, 고리는 80%")
        f.perform(.pauseOrResume); now += 1000; f.check()
        check(shown.paused && shown.text(at: now) == "4:00", "타이머: 일시정지하면 시간이 멈춤")
        f.perform(.addMinute); f.perform(.pauseOrResume)
        check(!shown.paused && shown.text(at: now) == "5:00" && shown.total == 360, "타이머: 1분 추가하고 계속")
        now += 5000; f.check()   // 잠자는 동안 끝나는 시각이 지난 것과 같다
        check(shown.done && !shown.active && shown.chosen == 300, "타이머: 늦게 봐도 끝난 것으로 처리")
        f.perform(.restart)
        check(!shown.done && shown.text(at: now) == "5:00", "타이머: 다시 시작은 처음 고른 시간으로")
        f.perform(.cancel)
        check(shown == T(), "타이머: 취소하면 빈 상태")

        stopwatches()
        for island in [false, true] { timerInline(island: island); timerDoneClicks(island: island); stopwatchInline(island: island); controlCenterClicks(island: island) }
    }

    /// 스톱워치(2026-12-30): 흐른 시간, 일시정지와 초기화, 자릿수에 따른 폭, 타이머와 동시에 돌지 않음
    static func stopwatches() {
        typealias T = TimerState
        var now = Date(timeIntervalSince1970: 2_000_000), shown = T()
        let f = TimerFeature(live: false, now: { now }) { shown = $0 }
        f.perform(.stopwatch)
        check(shown.stopwatch && shown.active && !shown.counting && !shown.paused && shown.text(at: now) == "0:00" && shown.widestText == "0:00",
              "스톱워치: 시작하면 0:00부터", shown.text(at: now))
        now += 83.4
        check(shown.text(at: now) == "1:23" && shown.text(at: now, hundredths: true) == "1:23.40", "스톱워치: 83.4초 뒤 1:23, 카드에는 1:23.40",
              "\(shown.text(at: now)) / \(shown.text(at: now, hundredths: true))")
        f.perform(.pauseOrResume); now += 500
        check(shown.paused && shown.stopwatch && shown.text(at: now) == "1:23", "스톱워치: 일시정지하면 시간이 멈춤", shown.text(at: now))
        f.perform(.pauseOrResume); now += 10
        check(!shown.paused && shown.text(at: now) == "1:33", "스톱워치: 계속하면 멈춘 데서 이어짐", shown.text(at: now))

        // 타이머와 동시에 돌지 않는다
        f.perform(.start(300))
        check(shown.stopwatch && !shown.counting && shown.text(at: now) == "1:33", "동시 실행 막기: 스톱워치가 도는 동안에는 타이머가 시작되지 않음")
        f.perform(.addMinute); f.perform(.restart)
        check(shown.stopwatch && !shown.counting && shown.text(at: now) == "1:33", "동시 실행 막기: 1분 추가와 다시 시작도 스톱워치를 바꾸지 않음")
        f.perform(.pauseOrResume); f.perform(.start(300))
        check(shown.stopwatch && !shown.counting, "동시 실행 막기: 스톱워치가 멈춰 있어도 타이머가 시작되지 않음")
        f.perform(.reset)
        check(shown.stopwatch && shown.paused && shown.text(at: now, hundredths: true) == "0:00.00", "스톱워치: 초기화하면 0에서 멈춘 채로",
              shown.text(at: now, hundredths: true))
        f.perform(.cancel)
        check(shown == T(), "스톱워치: 끝내면 빈 상태")
        f.perform(.start(300))
        f.perform(.stopwatch)
        check(shown.counting && !shown.stopwatch && shown.text(at: now) == "5:00", "동시 실행 막기: 타이머가 도는 동안에는 스톱워치가 시작되지 않음")
        f.perform(.pauseOrResume); f.perform(.stopwatch)
        check(shown.counting && !shown.stopwatch, "동시 실행 막기: 타이머가 멈춰 있어도 스톱워치가 시작되지 않음")
        f.perform(.pauseOrResume); now += 400; f.check()
        f.perform(.stopwatch)
        check(shown.stopwatch && !shown.done, "스톱워치: 타이머가 끝난 뒤(끝남 카드)에는 시작할 수 있음")
        check(!(T(chosen: 1, total: 1, endsAt: now).stopwatch) && !T.stopwatch(from: now).counting, "동시 실행 막기: 한 상태는 타이머나 스톱워치 하나만")

        // 자릿수가 늘면 폭의 기준이 넓어진다(10분, 1시간, 10시간)
        f.perform(.cancel); f.perform(.stopwatch)
        var widths: [String] = []
        for step in [599.0, 2, 2998, 2, 32398, 2] { now += step; f.check(); widths.append("\(shown.text(at: now)) \(shown.widestText)") }
        check(widths == ["9:59 0:00", "10:01 00:00", "59:59 00:00", "1:00:01 0:00:00", "9:59:59 0:00:00", "10:00:01 00:00:00"],
              "스톱워치: 글자 자릿수가 늘 때 폭의 기준도 넓어짐", widths.joined(separator: ", "))
        check(T.stopwatchSpan(.infinity) == T.stopwatchSpan(400_000), "스톱워치: 가장 넓은 폭 뒤로는 더 넓히지 않음")
        f.perform(.cancel)
    }

    /// 스톱워치는 타이머와 같은 자리에 뜬다
    static func stopwatchInline(island: Bool) {
        let form = island ? "아일랜드" : "노치", c = freshController(island: island), m = c.model
        let watch = TimerState.stopwatch(from: Date(), elapsed: 83), timer = TimerState(chosen: 300, total: 300, endsAt: Date().addingTimeInterval(200))
        c.updateTimer(timer)
        let timerWidth = m.shapeWidth
        c.updateTimer(watch)
        check(m.inline == .timer && !m.sideTimer && abs(m.shapeWidth - timerWidth) < 0.5, "스톱워치(\(form)): 혼자면 타이머와 같은 자리와 폭",
              "\(m.shapeWidth) / \(timerWidth)")
        c.updateVoice(VoiceState(connected: true))
        check(m.inline == .voice && m.sideTimer, "스톱워치(\(form)): 통화와 함께면 옆 알약")
        let narrow = m.sideTotal
        c.updateTimer(TimerState.stopwatch(from: Date(), elapsed: 4000))
        check(m.sideTimer && m.sideTotal > narrow, "스톱워치(\(form)): 1시간이 넘으면 알약이 넓어짐", "\(narrow) → \(m.sideTotal)")
        c.updateTimer(TimerState.stopwatch(from: Date(), elapsed: 83, paused: true))
        check(m.sideTimer && m.timer.paused && abs(m.sideTotal - narrow) < 0.5, "스톱워치(\(form)): 멈춰 있어도 알약은 남음")
        c.model.dashboard = true
        check(m.timerCardShown && !m.sideTimer, "스톱워치(\(form)): 알림 센터에서는 카드로")
        c.model.dashboard = false
        c.updateTimer(TimerState())
        check(m.inline == .voice && !m.sideTimer, "스톱워치(\(form)): 끝내면 통화만", "\(m.inline)")
    }

    /// 다른 표시와 겹칠 때의 순서
    static func timerInline(island: Bool) {
        let form = island ? "아일랜드" : "노치", c = freshController(island: island), m = c.model
        let run = TimerState(chosen: 300, total: 300, endsAt: Date().addingTimeInterval(200))
        let done = TimerState(chosen: 300, total: 300, done: true)
        c.updateTimer(run)
        check(m.inline == .timer && m.shapeWidth >= m.notch.width && !m.sideTimer, "타이머(\(form)): 남은 시간이 뜸", "폭 \(m.shapeWidth)")
        c.updateVoice(VoiceState(connected: true))
        check(m.inline == .voice && m.sideTimer && !m.sideCapsuleShown, "타이머(\(form)): 통화와 함께면 옆 알약")
        c.updateMusic(song("A", playing: true))
        c.trackInfoUntil = .distantPast; c.refresh()
        check(m.inline == .musicVoice && m.sideTimer && m.sideCapsuleShown == island && m.voiceLayout == !island,
              "타이머(\(form)): 음악, 통화와 함께면 셋 다 보임", "\(m.inline)")
        let plain = freshController(island: island)
        plain.updateVoice(VoiceState(connected: true)); plain.updateMusic(song("A", playing: true))
        plain.trackInfoUntil = .distantPast; plain.refresh()
        check(abs(plain.model.shapeWidth - m.shapeWidth) < 0.5, "타이머(\(form)): 옆 알약이 떠도 가운데 폭은 그대로")
        let long = TimerState(chosen: 36000, total: 36000, endsAt: Date().addingTimeInterval(36000))
        c.updateTimer(long)
        check(m.shapeWidth / 2 + m.sideTotal <= c.fixedPanelSize().width / 2, "타이머(\(form)): 10시간 타이머 알약도 창 안에 들어감", "\(m.sideTotal)")
        c.updateTimer(run)
        c.showHUD(HUDState(kind: .volume, level: 0.5))
        check(m.inline == .hud && !m.sideTimer, "타이머(\(form)): 볼륨 표시가 먼저")
        c.updateTimer(done)
        check(m.inline == .hud, "타이머(\(form)): 볼륨 표시 중에 끝나면 기다림")
        c.endHUD()
        check(m.inline == .timerDone && m.peekShown && abs(m.shapeWidth - m.peek.width) < 0.5, "타이머(\(form)): 이어서 끝남 카드", "\(m.inline) \(m.shapeWidth)")
        c.show(NotiItem(appName: "앱", bundleID: "com.example.timer", title: "홍길동", subtitle: nil, body: "네", icon: NSImage()), peek: false)
        check(m.inline == .notification, "타이머(\(form)): 끝남 카드 위로 알림이 뜸")
        c.closePreview()
        check(m.inline == .timerDone, "타이머(\(form)): 알림이 닫히면 끝남 카드로 돌아옴")
        c.hovered(true)
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        check(!m.dashboard, "타이머(\(form)): 끝남 카드에 마우스를 올려도 알림 센터가 열리지 않음")
        c.hovered(false)
        c.setFullscreen(true)
        check(m.inline == .timerDone, "타이머(\(form)): 전체 화면에서도 끝나면 뜸")
        c.updateTimer(run)
        check(m.inline == .none, "타이머(\(form)): 전체 화면에서는 남은 시간을 숨김", "\(m.inline)")
        c.setFullscreen(false)
        c.updateTimer(TimerState())
        check(m.inline == .musicVoice, "타이머(\(form)): 취소하면 음악과 통화로 돌아옴", "\(m.inline)")
    }

    /// 통화와 함께면 오른쪽 알약, 아이콘에 닿으면 왼쪽 알약, 앱 메뉴에도 닿으면 노치 왼쪽 칸. 음악만 있으면 늘 오른쪽 칸.
    static func notchRoom() {
        let c = freshController(island: false), m = c.model
        c.updateVoice(VoiceState(connected: true)); c.updateMusic(song("A", playing: true))
        c.trackInfoUntil = .distantPast; c.refresh()
        let w = m.shapeWidth
        c.updateTimer(TimerState(chosen: 1800, total: 1800, endsAt: Date().addingTimeInterval(1500)))
        let need = w / 2 + m.sideTotal, half = c.screenFrame.width / 2
        let fits = half - need - BarRoom.gap - 1, tight = half - need - BarRoom.gap + 1
        func same() -> Bool { m.shapeWidth == w && m.shapeShift == 0 }
        c.setBarUse(MenuBarUse(menus: tight, icons: fits))
        check(m.sideTimer && !m.sideTimerLeft && !m.timerInside && same(), "노치 옆 타이머: 자리가 있으면 오른쪽 알약", "\(m.sideTotal)")
        let right = c.shapeRect()
        c.setBarUse(MenuBarUse(menus: fits, icons: tight))
        check(m.sideTimer && m.sideTimerLeft && !m.timerInside && same(), "노치 옆 타이머: 아이콘에 닿으면 왼쪽 알약", "\(m.sideTotal)")
        let left = c.shapeRect()
        check(abs((left.minX + right.maxX) / 2 - c.screenFrame.midX) < 0.5 && left.minX < right.minX, "노치 옆 타이머: 마우스 영역도 왼쪽으로",
              "\(left) \(right)")
        c.setBarUse(MenuBarUse(menus: tight, icons: tight))
        check(!m.sideTimer && m.timerInside && m.timerTakesCover && m.sideTotal == 0 && same(), "노치 옆 타이머: 양쪽 다 닿으면 노치 왼쪽 칸으로", "\(m.shapeWidth)")
        c.updateTimer(TimerState())
        check(!m.timerInside && !m.timerTakesCover && same(), "노치 옆 타이머: 취소하면 원래 모습", "\(m.shapeWidth)")
        foldedNotch()
        let only = freshController(island: false)
        only.updateMusic(song("A", playing: true)); only.trackInfoUntil = .distantPast; only.refresh()
        only.updateTimer(TimerState(chosen: 300, total: 300, endsAt: Date().addingTimeInterval(200)))
        check(only.model.timerInside && !only.model.sideTimer && !only.model.timerTakesCover, "노치 타이머: 음악만 있으면 오른쪽 칸(알약 없음)")
        // 한 칸에 들어가는 짧은 글자
        let now = Date()
        let texts = [221.0, 599, 600, 754, 3600, 7300].map { TimerState(chosen: $0, total: $0, endsAt: now.addingTimeInterval($0)).slotText(at: now) }
        check(texts[0] == "3:41" && texts[1] == "9:59" && texts[2...].allSatisfy { !$0.contains(":") } && texts[3].contains("12") && texts[5].contains("2"),
              "노치 타이머: 10분부터는 분이나 시간만", texts.joined(separator: ", "))
    }

    /// 메뉴나 아이콘이 옆 칸까지 오면 양쪽을 접고, 타이머는 자리가 있으면 알약으로 남긴다. 잠깐 뜨는 것은 그대로 펼친다.
    static func foldedNotch() {
        let run = TimerState(chosen: 300, total: 300, endsAt: Date().addingTimeInterval(200))
        for (name, music, voice) in [("음악", true, false), ("통화", false, true), ("음악+통화", true, true), ("타이머만", false, false)] {
            let c = freshController(island: false), m = c.model, half = c.screenFrame.width / 2
            let blocked = half - m.notch.width / 2 - 10   // 노치에서 10pt(간격 6pt를 빼면 4pt)만 남음
            let free = half - 400
            if voice { c.updateVoice(VoiceState(connected: true)) }
            if music { c.updateMusic(song("A", playing: true)); c.trackInfoUntil = .distantPast; c.refresh() }
            if !music && !voice { c.updateTimer(run) }
            let open = m.inline, wide = m.shapeWidth
            for (side, use) in [("왼쪽", MenuBarUse(menus: blocked, icons: free)), ("오른쪽", MenuBarUse(menus: free, icons: blocked))] {
                c.setBarUse(use)
                check(m.inline == .none && m.shapeWidth == m.notch.width && c.hasLastingInline, "노치 접기(\(name)): \(side)이 막히면 노치만", "\(m.shapeWidth)")
                c.updateTimer(run)
                check(m.inline == .none && m.sideTimer && m.sideTimerLeft == (side == "오른쪽"), "노치 접기(\(name)): \(side)이 막히면 타이머는 반대쪽 알약")
                c.showHUD(HUDState(kind: .volume, level: 0.5))
                check(m.inline == .hud && !m.sideTimer, "노치 접기(\(name)): 볼륨은 그대로 펼침")
                c.endHUD()
                check(m.inline == .none && m.sideTimer, "노치 접기(\(name)): 볼륨이 끝나면 다시 접음")
                if music || voice { c.updateTimer(TimerState()) }
            }
            c.setBarUse(MenuBarUse(menus: blocked, icons: blocked))
            check(m.inline == .none && !m.sideTimer && m.sideTotal == 0, "노치 접기(\(name)): 양쪽 다 막히면 알약도 없음")
            c.setBarUse(MenuBarUse(menus: free, icons: free))
            check(m.inline == open && m.shapeWidth == wide, "노치 접기(\(name)): 자리가 나면 다시 폄", "\(m.inline) \(m.shapeWidth)")
        }
    }

    /// 끝남 카드의 버튼을 실제 누름 신호로 누른다
    static func timerDoneClicks(island: Bool) {
        let form = island ? "아일랜드" : "노치", c = freshController(island: island), m = c.model
        var got: [TimerAction] = []
        c.onEvent = { if case .timer(let a) = $0 { got.append(a) } }
        let size = c.fixedPanelSize()
        c.panel.alphaValue = 0
        c.panel.setFrame(NSRect(origin: CGPoint(x: 100, y: 100), size: size), display: true)
        c.panel.orderFrontRegardless()
        c.updateTimer(TimerState(chosen: 300, total: 300, done: true))
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        let y = island ? m.peekHeight / 2 : (m.notch.height + m.peekHeight) / 2 - 4
        for x in [m.peek.trailing + 12, m.peek.trailing + 26 + 8 + 30, m.shapeWidth - 60] {   // ×, 다시 시작, 글자(아무 일 없음)
            let at = NSPoint(x: size.width / 2 + m.shapeWidth / 2 - x, y: size.height - m.shapeTopGap - y)
            for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let e = NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: c.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                    c.panel.sendEvent(e)
                }
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
        }
        check(got == [.closeDone, .restart] && !m.dashboard, "타이머 끝남 카드 누르기(\(form)): ×는 닫기, 다시 시작, 글자는 아무 일 없음", "\(got)")
        c.panel.orderOut(nil)
    }

    /// 제어 센터의 스톱워치 버튼을 실제 누름 신호로 누른다: 쉬는 중이면 메뉴 없이 바로 시작
    /// (타이머 버튼은 메뉴가 떠서 점검이 멈추므로 누르지 않는다)
    static func controlCenterClicks(island: Bool) {
        let form = island ? "아일랜드" : "노치", c = freshController(island: island), m = c.model
        guard m.showsStopwatchButton else { check(true, "제어 센터(\(form)): 스톱워치 버튼을 꺼 두어 누르기는 건너뜀"); return }
        var got: [TimerAction] = []
        c.onEvent = { if case .timer(let a) = $0 { got.append(a) } }
        let size = c.fixedPanelSize()
        c.panel.alphaValue = 0
        c.panel.setFrame(NSRect(origin: CGPoint(x: 100, y: 100), size: size), display: true)
        c.panel.orderFrontRegardless()
        c.outputMenuOpen = true   // 실제 마우스가 밖에 있어도 점검하는 동안 닫히지 않게(메뉴가 떠 있는 동안과 같다)
        c.model.dashboard = true
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        let w = m.shapeWidth, x = size.width / 2 + w / 2 - m.controlCenterTrailing(in: w) - m.inlineArtSize / 2
        let y = size.height - m.shapeTopGap - m.inlineTop - m.dashHeaderShift - m.inlineArtSize / 2
        for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: t, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: c.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                c.panel.sendEvent(e)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        if m.overflowControlItems.isEmpty {
            check(got == [.stopwatch], "제어 센터(\(form)): 스톱워치 버튼을 누르면 바로 시작", "\(got) 대시보드 \(m.dashboard)")
        } else {
            let expanded = m.controlCenterExpanded
            c.handle(.stopwatchButton)
            check(expanded && got == [.stopwatch], "제어 센터(\(form)): 4개 이상이면 맨 오른쪽 더보기(⊞)가 펼쳐지고 스톱워치도 바로 시작",
                  "펼침=\(expanded) \(got)")
        }
        c.panel.orderOut(nil)
    }

    /// macOS 시계 앱의 타이머는 메뉴 막대 아이콘 줄에 실시간 현황 알약으로 뜬다(MenuBarAgent, 2026-12-30 확인).
    /// 그 알약이 생기면 아일랜드가 왼쪽으로 비켜 겹치지 않아야 한다.
    static func systemTimerPill() {
        let screen = CGRect(x: 0, y: 0, width: 1324, height: 800)
        let icons = stride(from: 760, to: 1310, by: 38).map { CGRect(x: $0, y: 3, width: 24, height: 24) }
        let pill = CGRect(x: 676, y: 3, width: 70, height: 24)
        let c = freshController(island: true), m = c.model
        c.updateMusic(song("A", playing: true))
        c.updateTimer(TimerState(chosen: 300, total: 300, endsAt: Date().addingTimeInterval(200)))
        c.trackInfoUntil = .distantPast; c.refresh()
        for (name, items) in [("없을 때", icons), ("있을 때", icons + [pill])] {
            let use = MenuBarUse.measure(items: items, menuEnd: CGRect(x: 100, y: 0, width: 60, height: 30), screens: [screen], last: nil)
            m.barRoom = use?.room(screenWidth: screen.width)
            let right = screen.midX + m.shapeShift + m.shapeWidth / 2 + m.sideTotal
            let limit = items.map(\.minX).min() ?? 0
            check(m.sideTimer && right <= limit - BarRoom.gap + 0.5, "시스템 타이머 알약이 \(name): 아일랜드와 타이머가 그 앞에서 멈춤", "오른쪽 끝 \(right), 첫 아이콘 \(limit)")
        }
        notchRoom()
        check(NotiSources.isSystem("com.apple.clock"), "시스템 타이머 알림: 원래 배너 그대로 둠")
    }
}
