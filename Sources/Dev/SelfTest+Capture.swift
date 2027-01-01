// SelfTest+Capture.swift: 스크롤 캡처 점검: 스크롤된 부분만 찾아 정답과 똑같이 잇는지, 범위 고르기와 잘라내기

import Cocoa

extension SelfTest {
    // 사이드바(왼쪽 200), 고정 머리글(위 60), 입력창(아래 50)이 있는 1000×700 화면
    private static let w = 1000, h = 700, x0 = 200, top = 60, foot = 650

    private static func hash(_ a: Int, _ b: Int) -> UInt32 {
        var v = UInt32(truncatingIfNeeded: a &* 73856093 ^ b &* 19349663)
        v ^= v >> 13; v = v &* 1274126177
        return v ^ (v >> 16)
    }

    /// 본문의 점: 길이가 다른 글줄과 흰 여백
    private static func page(_ r: Int, _ x: Int) -> UInt32 {
        r / 26 == 24 && r % 26 < 14 && x > 690 && x < 740 ? (hash(r, x) % 2 == 0 ? 0xFF222222 : 0xFF777777) :   // 중간에만 있는 더 긴 글줄
        r % 26 < 14 && x > 20 && x < 150 + Int(hash(r / 26, 1) % 550) && hash(r / 2, x / 3) % 3 == 0 ? 0xFF222222 : 0xFFFFFFFF
    }

    /// busy: 사이드바에서도 다른 글이 계속 흐른다
    private static func scene(_ y: Int, _ t: Int, busy: Bool) -> [UInt32] {
        var f = [UInt32](repeating: 0xFFDDDDDD, count: w * h)
        for r in 0..<h { for x in 0..<w {
            if y > 0, !busy || (100..<400).contains(y), x >= 984, x < 996, r >= top + y / 6, r < top + y / 6 + 120 { f[r * w + x] = 0xFF8A8A8A }   // 스크롤할 때만 보이는 막대
            else if x >= x0, r >= top, r < foot { f[r * w + x] = page(r - top + y, x - x0) }
            else if x >= x0 { f[r * w + x] = hash(r / 3, x / 7) % 4 == 0 ? 0xFF0055AA : 0xFFCCDDEE }
            else if busy, x < 60, r > 200, r < 500 { f[r * w + x] = hash((r + t * 9) / 3, x / 5) % 2 == 0 ? 0xFF444444 : 0xFFEEEEEE }
        } }
        return f
    }

    /// 이어 붙인 그림이 본문과 다른 점의 수(크기가 다르면 -1)
    private static func wrong(_ image: CGImage, rows: Int, from: Int = 0) -> Int {
        guard image.width == w - x0, image.height == rows, let d = image.dataProvider?.data as Data? else { return -1 }
        var bad = 0
        d.withUnsafeBytes { p in
            for r in 0..<rows { for x in 0..<(w - x0) where p.loadUnaligned(fromByteOffset: r * image.bytesPerRow + x * 4, as: UInt32.self) & 0xFFFFFF != page(from + r, x) & 0xFFFFFF { bad += 1 } }
        }
        return bad
    }

    static func capture() {
        for busy in [false, true] {
            let s = ScrollStitcher(frame: scene(0, 0, busy: busy), width: w, height: h)
            var y = 0, t = 0
            _ = s.add(scene(0, 1, busy: busy))
            for d in [3, 20, 90, 200, -120, 150, 37, 210, 60] { y += d; t += 1; _ = s.add(scene(y, t + 1, busy: busy)) }
            let down = y + foot - top
            _ = s.add(scene(y - 180, t + 2, busy: busy))
            let r = s.result()
            let bad = r.map { wrong($0.image, rows: down) } ?? -2
            check(bad == 0 && r?.keep == 0..<down - 180,
                  "스크롤 캡처\(busy ? "(다른 곳도 움직임)" : ""): 사이드바, 머리글, 스크롤 막대 없이 본문만 정답대로 잇고, 위로 올리면 보이는 곳까지만 남김",
                  "틀린 점 \(bad), 끝 \(r?.keep.upperBound ?? 0)/\(down - 180)")
        }
        // 스크롤하기 전에 화면이 통째로 달라지고(앱 전환), 그 뒤에 스크롤을 시작함
        let fresh = ScrollStitcher(frame: [UInt32](repeating: 0xFF335577, count: w * h), width: w, height: h)
        for (t, y) in [0, 0, 6, 90, 260, 400].enumerated() { _ = fresh.add(scene(y, t, busy: false)) }
        let late = fresh.result()
        check(late.map { wrong($0.image, rows: 400 + foot - top) } == 0, "스크롤 캡처: 화면이 달라진 뒤에 시작해도 본문을 찾음",
              "\(late?.image.width ?? 0)×\(late?.image.height ?? 0), 틀린 점 \(late.map { wrong($0.image, rows: 400 + foot - top) } ?? -2)")
        // 맨 아래에서 시작해 위로 올리며 찍기(채팅), 그리고 위로 갔다가 시작한 곳보다 더 아래로
        for back in [170, 900] {
            let start = 1300, s = ScrollStitcher(frame: scene(start, 0, busy: false), width: w, height: h)
            var y = start, t = 0
            for d in [-4, -30, -120, -200, 90, -180, -210, -60, -130] { y += d; t += 1; _ = s.add(scene(y, t, busy: false)) }
            let high = y
            for _ in 0..<back / 10 { y += 10; t += 1; _ = s.add(scene(y, t, busy: false)) }
            let r = s.result(), view = foot - top, low = max(start, y) + view
            let bad = r.map { wrong($0.image, rows: low - high, from: high) } ?? -2
            check(bad == 0 && r?.keep == min(start, y) - high..<low - high && r?.upward == (y < start),
                  "스크롤 캡처: 위로 올려도 이어지고, \(back == 170 ? "되돌리면 줄어듦" : "시작한 곳을 지나 내리면 아래로 이어짐")",
                  "틀린 점 \(bad), 남김 \(r.map { "\($0.keep)" } ?? "없음")")
        }
        // 조금만 움직였으면 맨 아래 빈 줄(글줄 간격 26 안)은 빠질 수 있다
        let s = ScrollStitcher(frame: scene(0, 0, busy: false), width: w, height: h)
        _ = s.add(scene(80, 1, busy: false))
        let lost = s.add(scene(1500, 2, busy: false)), back = s.add(scene(160, 3, busy: false))
        check(lost == .lost && back == .moved && (0..<26).contains(160 + foot - top - s.length), "스크롤 캡처: 너무 빨리 내리면 알리고, 되돌아오면 다시 이어짐", "\(lost) \(back) \(s.length)")
        let still = ScrollStitcher(frame: scene(0, 0, busy: false), width: w, height: h).result()
        check(still?.image.width == w && still?.image.height == h, "스크롤 캡처: 스크롤하지 않으면 보이는 그대로 한 장")

        var cut = CaptureCut(top: 0, bottom: 900)
        cut.move(top: false, to: 2000, height: 1200)
        let wide = cut.bottom == 1200
        cut.move(top: false, to: 500, height: 1200); cut.move(top: true, to: 800, height: 1200)
        check(wide && cut == CaptureCut(top: 480, bottom: 500), "스크롤 캡처 다듬기: 그림 안에서만 움직이고 위아래 선이 엇갈리지 않음", "\(cut)")

        // 완료한 뒤: 삭제는 아무것도 남기지 않고, 복사는 클립보드에만, 저장(Return)은 파일에도. 한 번만 처리한다
        func ended(_ act: (CaptureSession) -> Void) -> String {
            let s = CaptureSession(place: CalcPlace(screenID: "", size: CGSize(width: 1000, height: 700), notch: .zero, hasNotch: false, topGap: 3), windows: [], scale: 2, mode: .window)
            var got: [String] = []
            s.onSave = { got.append("\($1 ? "file" : "copy") \($0.height)") }
            s.onClose = { got.append("close") }
            guard let still else { return "" }
            s.finished(still)
            s.cut = CaptureCut(top: 10, bottom: 110)
            act(s); s.save(file: true)
            return got.first ?? ""
        }
        check(ended { _ = $0.key(53) } == "close" && ended { $0.save(file: false) } == "copy 100" && ended { _ = $0.key(36) } == "file 100",
              "스크롤 캡처 완료: 삭제(Esc), 복사는 클립보드에만, 저장(Return)은 파일에도, 다듬은 만큼만")
        let tmp = NSTemporaryDirectory() + "notchnoti-save-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: tmp) }
        withSettings([SettingKey.clipboardSaveFolder.rawValue: tmp + "/그림"]) {
            let store = ClipboardStore(directory: tmp + "/기록"), now = Date(), data = Data([1, 2, 3])
            let a = store.writeToSaveFolder(data, date: now), b = store.writeToSaveFolder(data, date: now)
            check(a != nil && b != nil && a != b && b?.path == store.lastSavedPath && b.flatMap { try? Data(contentsOf: $0) } == data,
                  "이미지 저장: 저장 위치에 파일로 쓰고, 같은 이름이 있으면 번호를 붙임")
        }
        withSettings([SettingKey.clipboardSaveFolder.rawValue: "/dev/null/그림"]) {
            check(ClipboardStore(directory: tmp + "/기록").writeToSaveFolder(Data([1]), date: Date()) == nil, "이미지 저장: 저장 위치에 쓸 수 없으면 알림")
        }

        let prev = UserDefaults.standard.object(forKey: SettingKey.captureMode.rawValue)
        defer { if let v = prev { UserDefaults.standard.set(v, forKey: SettingKey.captureMode.rawValue) } else { UserDefaults.standard.removeObject(forKey: SettingKey.captureMode.rawValue) } }
        let place = CalcPlace(screenID: "", size: CGSize(width: 1000, height: 700), notch: .zero, hasNotch: false, topGap: 3)
        let front = CaptureSession.Window(id: 7, frame: CGRect(x: 100, y: 100, width: 300, height: 300)), behind = CaptureSession.Window(id: 8, frame: CGRect(x: 0, y: 0, width: 900, height: 600))
        func started(_ mode: CaptureMode, _ a: CGPoint, _ b: CGPoint) -> CaptureTarget? {
            var got: CaptureTarget?
            let s = CaptureSession(place: place, windows: [front, behind], scale: 2, mode: mode)
            s.onStart = { got = $0 }
            s.dragged(from: a, to: b); s.released(at: b)
            return got
        }
        let p = CGPoint(x: 150, y: 150)
        check(started(.window, p, p) == .window(7) && started(.screen, p, p) == .area(CGRect(x: 0, y: 0, width: 1000, height: 700))
              && started(.area, CGPoint(x: 400, y: 300), p) == .area(CGRect(x: 150, y: 150, width: 250, height: 150)) && started(.area, p, p) == nil,
              "스크롤 캡처 범위: 앞에 있는 창, 전체 화면, 끌어 고른 영역(누르기만 하면 시작하지 않음)")
    }
}
