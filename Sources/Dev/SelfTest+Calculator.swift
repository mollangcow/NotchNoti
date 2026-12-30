// SelfTest+Calculator.swift: 논리 점검 중 화면 계산기(숫자 읽기, 계산, 수식 버튼 자리, 실제 누름과 키보드)

import Cocoa

extension SelfTest {
    static func calculator() {
        // 글에서 숫자 찾기   // 번역 안 함: 점검 글
        func texts(_ s: String) -> [String] { NumberText.settle(NumberText.find(in: s)).map(\.text) }
        let cases: [(String, [String])] = [
            ("14% 39,800원", ["14%", "39,800"]), ("배송비 3,000원, 리뷰 803개, 평점 4.6", ["3,000", "803", "4.6"]),   // 번역 안 함: 점검 글
            ("문의 02-345-6789, 2026-12-30 14:33", []), ("v1.38.2", []), ("-99,510", ["-99,510"]), ("A-1", ["1"]),   // 번역 안 함: 점검 글
            ("3.5만 원", ["35,000"]), ("1억 2,000만 원", ["120,000,000"]), ("3만족 도전", ["3"]), ("조각 3 조각", ["3"]),   // 번역 안 함: 점검 글
            ("850.397", ["850.397"]), ("1,000 850.397", ["1,000", "850,397"]), ("7.215,678", ["7,215,678"]), ("211,.752", ["211,752"]),
            ("579,46", ["579.46"]), ("0.125", ["0.125"]), ("39, 800", ["39,800"]), ("끝 1,234.", ["1,234"]), ("10,000~20,000", ["10,000", "20,000"]),   // 번역 안 함: 점검 글
        ]
        for (s, want) in cases { check(texts(s) == want, "계산기 숫자 찾기: \"\(s)\"", texts(s).joined(separator: " | ")) }

        // 계산: 누른 차례대로
        func run(_ keys: String) -> ScreenCalc {
            var c = ScreenCalc()
            for k in keys { if k == "=" { c.commitTyped() } else if let op = CalcOp(key: k) { c.press(op) } else { _ = c.typeKey(k) } }
            return c
        }
        let sums: [(String, String, String)] = [
            ("39800+3000=", "39,800 + 3,000 =", "42,800"), ("39800+3000/3=", "42,800 ÷ 3 =", "14,266.666667"), ("0.1+0.2=", "0.1 + 0.2 =", "0.3"),
            ("39800-14%=", "39,800 − 14% =", "34,228"), ("200*14%=", "200 × 14% =", "28"), ("14%*200=", "14% × 200 =", "28"), ("5+*3=", "5 × 3 =", "15"),
            ("7", "", "7"), ("7+", "7 +", ""), ("+", "", "0"), ("5=8=", "", "8"),
        ]
        for (k, f, m) in sums { let c = run(k); check(c.formula == f && c.main == m, "계산기 계산: \(k)", "\(c.formula) \(c.main)") }
        let zero = run("5/0=")
        check(zero.failed && zero.result == nil && !zero.wantsOp && run("5/0=8+1=").main == "9", "계산기 계산: 0으로 나누면 답이 없고, 다음 숫자로 새로 시작")

        // 수식 버튼 자리: 다른 숫자를 덜 가리는 쪽, 화면과 카드 밖으로 나가지 않음
        let screen = CGSize(width: 1000, height: 600), card = CGRect(x: 320, y: 0, width: 360, height: 84), n = CGRect(x: 480, y: 300, width: 60, height: 20)
        func spot(_ n: CGRect, _ others: [CGRect] = []) -> CGRect { CalcSession.opsFrame(near: n, others: others, card: card, in: screen) }
        check(spot(n).maxY < n.minY && spot(n, [n.offsetBy(dx: 0, dy: -30)]).minY > n.maxY, "계산기 수식 버튼: 숫자 위, 위에 다른 숫자가 있으면 아래")
        check(spot(CGRect(x: 480, y: 100, width: 60, height: 20)).minY > 120 && spot(CGRect(x: 0, y: 580, width: 30, height: 15)).maxY < 580
              && spot(CGRect(x: 0, y: 300, width: 30, height: 15)).minX >= 0 && spot(CGRect(x: 980, y: 300, width: 20, height: 15)).maxX <= 1000,
              "계산기 수식 버튼: 카드와 화면 가장자리를 피함")

        for island in [false, true] { calculatorClicks(island: island) }
        calculatorKeepsDashboardClosed()
    }

    /// 창에 실제 누름과 키 신호를 보내 상품값과 배송비를 더한다
    private static func calculatorClicks(island: Bool) {
        let form = island ? "아일랜드" : "노치", size = CGSize(width: 900, height: 600)
        guard let ctx = CGContext(data: nil, width: 90, height: 60, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let image = ctx.makeImage() else { return }
        let place = CalcPlace(screenID: "", size: size, notch: CGSize(width: island ? 90 : 186, height: island ? 24 : 38), hasNotch: !island, topGap: island ? 3 : 0)
        let s = CalcSession(image: image, place: place), p = CalcPanel(session: s, frame: CGRect(origin: CGPoint(x: 100, y: 100), size: size))
        var closed = 0
        s.onClose = { closed += 1 }
        p.alphaValue = 0
        p.orderFrontRegardless()
        s.found([ScreenNumber(number: CalcNumber(value: 39800), box: CGRect(x: 0.2, y: 0.5, width: 0.08, height: 0.03)),
                 ScreenNumber(number: CalcNumber(value: 3000), box: CGRect(x: 0.2, y: 0.7, width: 0.06, height: 0.02))])
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        func click(_ x: CGFloat, _ y: CGFloat) {
            for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let e = NSEvent.mouseEvent(with: t, location: NSPoint(x: x, y: size.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: p.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { p.sendEvent(e) }
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        }
        func key(_ code: UInt16, _ text: String) {
            if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: p.windowNumber, context: nil,
                                        characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) { p.sendEvent(e) }
        }
        let a = s.rect(0), b = s.rect(1)
        click(a.midX, a.midY)
        let first = s.calc.main, ops = s.opsFrame ?? .zero
        click(ops.minX + 5 + 16, ops.midY)   // +
        let waiting = s.calc.formula, hidden = s.opsFrame == nil
        click(b.midX, b.midY)
        check(first == "39,800" && waiting == "39,800 +" && hidden && s.calc.main == "42,800" && s.picked == [0, 1],
              "계산기 누르기(\(form)): 숫자, +, 숫자를 누르면 답이 나오고 수식 버튼은 고르면 사라짐", "\(first) / \(waiting) / \(s.calc.main)")
        key(44, "/"); key(20, "3"); key(36, "\r")
        let typed = s.calc.main
        key(51, "\u{7f}"); key(51, "\u{7f}")
        check(typed == "14,266.666667" && s.calc.main == "42,800", "계산기 키보드(\(form)): 화면에 없는 숫자로 나누고, 두 번 되돌리면 앞의 답", "\(typed) / \(s.calc.main)")
        click(place.card.maxX - 12 - 14, place.card.maxY - (island ? place.card.height : CalcPlace.rowHeight) / 2)
        key(53, "\u{1b}")
        check(closed == 2, "계산기 닫기(\(form)): × 버튼과 Esc", "\(closed)번")
        p.orderOut(nil)
    }

    /// 버튼을 누르면 알림 센터를 닫고 앱에 알리며, 준비가 끝나기 전에는 아무 일도 하지 않는다
    private static func calculatorKeepsDashboardClosed() {
        let hub = NotchHub(), c = hub.primary
        var opened = 0
        hub.onEvent = { if case .calculator = $0 { opened += 1 } }
        c.model.dashboard = true
        c.handle(.calculatorButton)
        let before = opened == 0 && c.model.dashboard
        hub.setCalculatorReady(true)
        c.handle(.calculatorButton)
        let during = opened == 1 && !c.model.dashboard && c.calculatorOpen
        hub.calculatorClosed()
        check(before && during && !c.calculatorOpen, "계산기 버튼: 준비 전에는 그대로, 준비되면 알림 센터를 닫고 엶", "\(before) \(during)")
    }
}
