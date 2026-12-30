// Demo.swift: 권한 없이 가짜 알림, 음악, HUD로 노치 화면을 돌려 보는 데모(--demo)와 장면별 찍기(--frames-*).
// tools/selfcheck.sh의 화면 점검이 이 장면들을 찍어 픽셀로 확인한다. 앱의 평소 동작에는 쓰이지 않는다.

import Cocoa

extension AppDelegate {
    func runDemo() {
        notch.setCalculatorReady(true)   // 계산기 버튼을 켠 채 찍을 때 준비가 끝난 모습으로
        // 데모용 프로필 사진: 색 원에 이름 첫 글자
        func fakeAvatar(_ ch: String, _ color: NSColor) -> NSImage {
            NSImage(size: NSSize(width: 64, height: 64), flipped: false) { r in
                color.setFill(); r.fill()
                let s = NSAttributedString(string: ch, attributes: [
                    .font: NSFont.systemFont(ofSize: 34, weight: .bold), .foregroundColor: NSColor.white])
                let sz = s.size()
                s.draw(at: NSPoint(x: (r.width - sz.width) / 2, y: (r.height - sz.height) / 2))
                return true
            }
        }
        let samples = [
            NotiItem(appName: "카카오톡", bundleID: "com.kakao.KakaoTalkMac", title: "홍길동",
                     subtitle: nil, body: "내일 회의 3시로 옮겨도 될까요?", icon: appIcon("com.kakao.KakaoTalkMac"),
                     avatar: fakeAvatar("홍", .systemTeal)),
            NotiItem(appName: "Discord", bundleID: "com.hnc.Discord", title: "디스코드 친구 (#일반, 채팅)",
                     subtitle: nil, body: "노치 알림 테스트 메시지입니다. 두 줄까지 보이는지 확인하려고 조금 길게 씁니다.",
                     icon: appIcon("com.hnc.Discord")),
            NotiItem(appName: "Discord", bundleID: "com.hnc.Discord", title: "디스코드 친구 (#일반, 채팅)",
                     subtitle: nil, body: ":test: :wave~1:", icon: appIcon("com.hnc.Discord")),
            NotiItem(appName: "카카오톡", bundleID: "com.kakao.KakaoTalkMac", title: "개발팀 프로젝트 공지방",
                     subtitle: nil, body: "오늘 배포는 6시에 진행합니다", icon: appIcon("com.kakao.KakaoTalkMac")),
        ]
        // 디스코드 이모지 판별 확인
        for b in [":test:", ":test: :wave~1:", "😀", "😀 :test:", "안녕 :test:", "ok", "시간 10:30:00"] {
            log("이모지만 있는 본문인가: \"\(b)\" → \(isEmojiOnly(b))")
        }
        // 데모 순서: 음악 → 알림 두 개(이어서) → 볼륨 HUD → 밝기 HUD → 마우스 오버 대시보드 → 음악으로 복귀
        let snapDir = args.firstIndex(of: "--snap").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
        /// base(실제로 일이 일어난 때)부터 dt초 뒤. 대시보드를 닫은 뒤의 장면은 시작 시각 대신 닫기를 부른 때부터 센다
        /// (Mac이 바쁘면 앞 단계가 밀려 닫히는 중에 찍혔다, 2026-12-10).
        func after(_ base: DispatchTime, _ dt: Double, _ action: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: base + dt) { action() }
        }
        func at(_ t: Double, _ name: String? = nil, _ action: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { action() }
            if let name, let dir = snapDir {
                DispatchQueue.main.asyncAfter(deadline: .now() + t + 1) { self.notch.snapshot(to: "\(dir)/\(name).png") }
            }
        }
        var music = MusicState()
        music.title = "밤편지"; music.artist = "데모 가수"; music.album = "데모 앨범"
        music.playing = true; music.duration = 253; music.elapsed = 61; music.rate = 1; music.timestamp = Date()
        music.bundle = "com.apple.Music"; music.artwork = fakeAvatar("♪", .systemPink)
        if LaunchOptions.demoStill { music.rate = 0 }   // 재생 중이지만 위치는 그대로
        // --demo-elapsed <초>: 재생 위치(재생 막대의 양 끝 확인용)
        if let t = optionValues("--demo-elapsed").first.flatMap(Double.init) { music.elapsed = t; music.playing = false; music.rate = 0 }
        // --demo-art <이미지 경로>: 실제 앨범 커버로 확인할 때
        if let path = optionValues("--demo-art").first, let img = NSImage(contentsOfFile: path) { music.artwork = img }
        var demoList = [samples[0], samples[1], samples[3]].enumerated().map { i, s -> NotiItem in
            var s = s
            s.date = Date().addingTimeInterval(-Double(i + 1) * 240)
            return s
        }
        // --demo-synology: 파일 갱신 알림이 자주 오는 앱(Synology Drive)을 목록 맨 앞(가장 최근)에 더한다(조용한 앱 시안 확인용)
        if args.contains("--demo-synology") {
            let syn = "com.synology.CloudStationUI"
            let items = (0..<3).map { i in
                NotiItem(appName: "Synology Drive", bundleID: syn, title: "Synology Drive", subtitle: nil,
                         body: "파일 \(12 - i * 4)개가 동기화되었습니다", icon: appIcon(syn), date: Date().addingTimeInterval(-Double(i) * 30 - 20))
            }
            demoList = items + demoList
        }
        // --demo-empty-list: 대시보드 알림 목록을 비운다("알림 없음" 확인용)
        notch.listProvider = { args.contains("--demo-empty-list") ? [] : demoList }
        // 대시보드 음악 카드의 셔플(켬), 반복(끔, --demo-repeat <all|one>이면 그 상태)
        let demoRepeat: PlaybackModes.Repeat = ["all": .all, "one": .one][optionValues("--demo-repeat").first ?? ""] ?? .off
        notch.updateModes(PlaybackModes(bundle: music.bundle, shuffle: true, repeatMode: demoRepeat))
        // --demo-levels "a,b,c,d,e": 파형에 고정 대역 세기(0~1, 낮은음→높은음 5개)를 계속 넣는다(파형 확인용)
        if let spec = optionValues("--demo-levels").first {
            let values = spec.split(separator: ",").compactMap { Float($0) }
            if values.count == 5 {
                Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                    guard let levels = self?.notch.model.audioLevels else { return }
                    levels.updated = Date()
                    levels.values = values
                }
            }
        }
        // --demo-voice-levels "a,b,c,d,e/a,b,c,d,e": 통화 파형에 고정 세기(0~1 다섯 개씩, 내 목소리/상대 목소리)를 계속 넣는다.
        // 통화 장면(--frames-voice)은 옵션이 없어도 두 사람이 함께 말하는 세기를 넣는다.
        let voiceSpec = optionValues("--demo-voice-levels").first ?? (args.contains("--frames-voice") ? "0.9,0.7,0.8,0.5,0.6/0.6,0.9,0.7,0.8,0.5" : nil)
        if let sides = voiceSpec?.split(separator: "/", omittingEmptySubsequences: false).map({ $0.split(separator: ",").compactMap { Float($0) } }),
           sides.count == 2, sides.allSatisfy({ $0.count == 5 }) {
            Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                guard let levels = self?.notch.model.voiceLevels else { return }
                levels.mic = sides[0]; levels.micUpdated = Date()
                levels.speaker = sides[1]; levels.speakerUpdated = Date()
            }
        }
        if args.contains("--frames-track-select"), let dir = snapDir {
            // 음악 앱에서 다른 곡을 고를 때(크롬 확인, 2026-12-06): 새 제목이 커버 없이 "멈춤"으로 먼저 오고, 0.1초 뒤 커버와 함께 "재생"이 온다
            var picked = music
            picked.title = "고른 곡 제목"; picked.artist = "다른 가수"; picked.artwork = nil; picked.playing = false
            var playing = picked
            playing.playing = true; playing.artwork = fakeAvatar("♫", .systemBlue); playing.timestamp = Date().addingTimeInterval(2.1)
            at(0.5) { self.notch.updateMusic(music) }
            at(1.9) { self.notch.snapshot(to: "\(dir)/before.png") }
            at(2.0) { self.notch.updateMusic(picked) }
            at(2.1) { self.notch.updateMusic(playing) }
            for k in 0..<12 { at(2.0 + 0.07 * Double(k)) { self.notch.snapshot(to: "\(dir)/sel\(k).png") } }
            at(3.5) { self.notch.snapshot(to: "\(dir)/after.png") }
            at(5.5) { self.notch.snapshot(to: "\(dir)/later.png") }
            at(5.8) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-track"), let dir = snapDir {
            // 곡이 바뀌어 곡 정보가 넓어지는 중간 장면을 찍는다(--slow와 함께 쓴다)
            var next = music
            next.title = "다음 곡 제목"; next.artist = "다른 가수"
            // --frames-track-art: 실제처럼 다음 곡은 커버 이미지도 바뀐다
            if args.contains("--frames-track-art") { next.artwork = fakeAvatar("♫", .systemBlue) }
            // --frames-track-noart: 실제처럼 다음 곡 정보가 커버 없이 먼저 들어온다
            if args.contains("--frames-track-noart") { next.artwork = nil }
            // --frames-track-voice: 디스코드 통화에 연결된 채로 곡을 넘긴다(곡 정보가 끝나고 돌아오는 장면까지 찍는다)
            let withVoice = args.contains("--frames-track-voice")
            if withVoice { at(0.3) { self.notch.updateVoice(VoiceState(connected: true)) } }
            at(0.5) { self.notch.updateMusic(music) }
            at(1.9) { self.notch.snapshot(to: "\(dir)/before.png") }
            at(2.0) { self.notch.updateMusic(next) }
            let span = 0.4 * animScale
            let count = Int(optionValues("--frame-count").first ?? "") ?? 8
            for k in 0..<count {
                at(2.0 + span * Double(k) / Double(count - 1)) { self.notch.snapshot(to: "\(dir)/track\(k).png") }
            }
            if withVoice {
                // 곡 정보(3초)가 끝나고 음악과 디스코드를 함께 보이는 표시로 돌아오는 장면
                for k in 0..<count {
                    at(5.0 + span * Double(k) / Double(count - 1)) { self.notch.snapshot(to: "\(dir)/back\(k).png") }
                }
                at(6.5) { self.notch.snapshot(to: "\(dir)/after.png") }
                at(7.0) { NSApp.terminate(nil) }
            } else {
                at(2.0 + span + 1.0) { NSApp.terminate(nil) }
            }
            return
        }
        if args.contains("--frames-voice"), let dir = snapDir {
            // 디스코드 보이스: 연결(인라인, 통화 파형에 주황과 초록), 마이크 음소거(주황이 가라앉음), 헤드셋 음소거(모두 가라앉음),
            // 음악과 함께(통화 파형 없음), 대시보드 카드를 찍는다
            at(0.5) { self.notch.updateVoice(VoiceState(connected: true)) }
            at(1.5) { self.notch.snapshot(to: "\(dir)/v1-connected.png") }
            at(1.8) { self.notch.updateVoice(VoiceState(connected: true, muted: true)) }
            at(2.6) { self.notch.snapshot(to: "\(dir)/v2-muted.png") }
            at(2.8) { self.notch.updateVoice(VoiceState(connected: true, muted: true, deafened: true)) }
            at(3.6) { self.notch.snapshot(to: "\(dir)/v3-deafened.png") }
            at(4.0) { self.notch.updateMusic(music) }
            for k in 0..<6 { at(4.0 + 0.06 * Double(k)) { self.notch.snapshot(to: "\(dir)/mv\(k).png") } }
            at(4.9) { self.notch.snapshot(to: "\(dir)/v4-music-voice.png") }
            at(5.0) { self.notch.updateVoice(VoiceState(connected: true, muted: false)) }
            at(5.6) { self.notch.snapshot(to: "\(dir)/v5-music-voice-unmuted.png") }
            at(5.8) { self.notch.simulateHover(true) }
            at(7.0) { self.notch.snapshot(to: "\(dir)/v6-dashboard.png") }
            at(7.3) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-emoji"), let dir = snapDir {
            // fn 이모지 패널이 열리는 장면과 열린 모습을 찍는다
            at(0.5) { self.notch.updateMusic(music) }
            at(1.0) { self.notch.toggleEmoji() }
            for k in 0..<6 { at(1.0 + 0.08 * Double(k)) { self.notch.snapshot(to: "\(dir)/e\(k).png") } }
            at(2.0) { self.notch.snapshot(to: "\(dir)/open.png") }
            at(2.2) { self.notch.model.emojiQuery = "하트" }
            at(2.8) { self.notch.snapshot(to: "\(dir)/search.png") }
            at(3.0) { self.notch.model.emojiQuery = "" }
            at(3.6) { self.notch.toggleEmoji() }
            at(4.4) { self.notch.snapshot(to: "\(dir)/closed.png") }
            at(4.6) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-focus"), let dir = snapDir {
            // 방해금지가 켜지고(빈 노치에서 펼쳐짐) 떠 있는 동안 꺼지는 장면, 대시보드에서 켜지는 장면을 찍는다
            at(1.0) { self.notch.showHUD(HUDState(kind: .focus, level: 0, focusOn: true, symbol: "moon.fill")) }
            at(1.6) { self.notch.snapshot(to: "\(dir)/f1-on.png") }
            at(1.8) { self.notch.showHUD(HUDState(kind: .focus, level: 0, focusOn: false, symbol: "moon.fill")) }
            at(2.4) { self.notch.snapshot(to: "\(dir)/f2-off.png") }
            at(4.0) { self.notch.updateMusic(music); self.notch.simulateHover(true) }
            at(5.0) { self.notch.showHUD(HUDState(kind: .focus, level: 0, focusOn: true, symbol: "bed.double.fill")) }
            at(5.6) { self.notch.snapshot(to: "\(dir)/f3-dash-on.png") }
            at(6.0) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-vol-symbol"), let dir = snapDir {
            // 볼륨이 작은 단계에서 큰 단계로 넘어갈 때 스피커 아이콘이 바뀌는 중간 장면을 찍는다
            at(1.0) { self.notch.showHUD(HUDState(kind: .volume, level: 0.3)) }
            at(1.8) { self.notch.showHUD(HUDState(kind: .volume, level: 0.7)) }
            for k in 0..<8 {
                at(1.8 + 0.05 * Double(k)) { self.notch.snapshot(to: "\(dir)/v\(k).png") }
            }
            at(2.4) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-level-ends"), let dir = snapDir {
            // 볼륨 최대·밝기 최소·볼륨 중간에서 막대 캡슐을 찍는다(최대·최소면 캡슐 하나만 남아야 한다)
            at(1.0) { self.notch.showHUD(HUDState(kind: .volume, level: 1)) }
            at(1.6) { self.notch.snapshot(to: "\(dir)/e1-volume-max.png") }
            at(2.0) { self.notch.showHUD(HUDState(kind: .brightness, level: 0)) }
            at(2.6) { self.notch.snapshot(to: "\(dir)/e2-brightness-min.png") }
            at(3.0) { self.notch.showHUD(HUDState(kind: .volume, level: 0.5)) }
            at(3.6) { self.notch.snapshot(to: "\(dir)/e3-volume-mid.png") }
            at(4.0) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-stress"), let dir = snapDir {
            // 자체 점검(겹친 동작): 전환이 끝나기 전에 다음 일이 잇달아 오는 장면. 0.04초마다 찍어 모양이 깨지는지 본다.
            var b = music; b.title = "다음 곡 제목"; b.artist = "다른 가수"
            var c = music; c.title = "세 번째 곡"; c.artist = "또 다른 가수"
            at(0.5) { self.notch.updateMusic(music) }
            at(0.8) { self.notch.show(samples[3]) }
            at(0.9) { self.notch.showHUD(HUDState(kind: .volume, level: 0.5)) }
            at(1.0) { self.notch.updateMusic(b) }
            at(1.1) { self.notch.showHUD(HUDState(kind: .brightness, level: 0.3)) }
            at(1.2) { self.notch.show(samples[2]) }
            at(1.3) { self.notch.updateVoice(VoiceState(connected: true)) }
            at(1.45) { self.notch.showHUD(HUDState(kind: .input, level: 0, glyph: "A")) }
            at(1.6) { self.notch.updateMusic(c) }
            at(1.7) { self.notch.updateVoice(VoiceState(connected: true, muted: true)) }
            at(1.8) { self.notch.show(samples[3]) }
            at(2.0) { self.notch.updateVoice(VoiceState()) }
            at(2.1) { self.notch.showHUD(HUDState(kind: .focus, level: 0, focusOn: true, symbol: "moon.fill")) }
            for k in 0..<70 { at(0.8 + 0.04 * Double(k)) { self.notch.snapshot(to: String(format: "\(dir)/s%03d.png", k)) } }
            at(3.8) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-stress-dash"), let dir = snapDir {
            // 자체 점검(겹친 동작): 대시보드가 열리는 동안과 열린 동안 알림, 볼륨, 곡 바뀜, 통화가 오고, 닫히는 중에 또 알림이 오는 장면
            var b = music; b.title = "다음 곡 제목"; b.artist = "다른 가수"
            at(0.5) { self.notch.updateMusic(music) }
            at(1.0) { self.notch.simulateHover(true) }
            at(1.05) { self.notch.show(samples[3]) }
            at(1.1) { self.notch.showHUD(HUDState(kind: .volume, level: 0.6)) }
            at(1.2) { self.notch.updateMusic(b) }
            at(1.3) { self.notch.updateVoice(VoiceState(connected: true)) }
            for k in 0..<6 { at(1.75 + 0.04 * Double(k)) { self.notch.snapshot(to: "\(dir)/open\(k).png") } }
            // 벗어난 뒤의 일은 실제로 벗어난 때부터 센다. Mac이 바쁘면 앞의 찍기가 밀려, 시작 시각 기준으로 잡으면
            // 찍기 25장이 닫기(벗어나고 0.3초 뒤)보다 먼저 줄을 서서 열린 채로 찍혔다(2026-12-10 부하 30에서 확인).
            at(2.0) {
                self.notch.simulateHover(false)
                let left = DispatchTime.now()
                after(left, 0.4) { self.notch.show(samples[2]) }   // 닫히는 중
                for k in 0..<25 { after(left, 0.9 + 0.04 * Double(k)) { self.notch.snapshot(to: String(format: "\(dir)/after%02d.png", k)) } }
                after(left, 2.0) { NSApp.terminate(nil) }
            }
            return
        }
        if args.contains("--frames-input-layouts"), let dir = snapDir {
            // 입력 소스 칸이 켜 둔 목록에 맞게 바뀌는 장면: 영/일, 세 칸, 네 칸, 같은 글자(이름 표시), 긴 이름, 한/A로 돌아옴
            typealias S = InputSourceWatcher.Source
            func src(_ g: String, _ n: String = "") -> S { S(id: "demo." + g + n, glyph: g, name: n.isEmpty ? g : n) }
            let ae = [src("A"), src("あ")], three = [src("한"), src("A"), src("あ")], four = three + [src("中")]
            let dup = [src("A", "ABC"), src("A", "Dvorak")], long = [src("A", "ABC"), src("A", "U.S. International – PC")]
            let steps: [(String, HUDState)] = [
                ("a-ja", InputSourceWatcher.state(for: ae[1], in: ae)),
                ("b-en", InputSourceWatcher.state(for: ae[0], in: ae)),
                ("c-three", InputSourceWatcher.state(for: three[2], in: three)),
                ("d-four", InputSourceWatcher.state(for: four[3], in: four)),
                ("e-name", InputSourceWatcher.state(for: dup[1], in: dup)),
                ("f-long", InputSourceWatcher.state(for: long[1], in: long)),
                ("g-ko", HUDState(kind: .input, level: 0, glyph: "한")),
            ]
            // 표시가 끝난 빈 모양에서 하나씩 새로 띄운다(떠 있는 채로 바뀌는 것은 기본 데모가 본다)
            runScenes(steps.flatMap { step in
                [Scene(nil) { self.notch.primary.endHUD() }, Scene("\(dir)/\(step.0).png") { self.notch.showHUD(step.1) }]
            })
            return
        }
        if args.contains("--frames-web"), let dir = snapDir {
            // 웹 재생(2026-12-10): 영상이 바뀌어도 곡 정보를 펼치지 않고, 미리보기에서 이름과 커버를 가리면
            // 제목이 빠지고 커버 대신 브라우저 아이콘이 보인다. 대시보드 카드는 그대로.
            var web = music
            web.bundle = "com.google.Chrome"; web.title = "웹 영상 제목"; web.artist = "채널 이름"
            var next = web
            next.title = "다음 영상 제목"; next.artwork = fakeAvatar("▶", .systemRed)
            at(0.5) { self.notch.updateMusic(web) }
            at(1.4) { self.notch.snapshot(to: "\(dir)/a-web.png") }
            at(1.5) { self.notch.updateMusic(next) }
            at(2.4) { self.notch.snapshot(to: "\(dir)/b-next.png") }
            at(2.5) { self.notch.setWebMask(WebPreviewMask(hideTitle: true, hideArt: true)) }
            at(3.4) { self.notch.snapshot(to: "\(dir)/c-masked.png") }
            at(3.5) { self.notch.simulateHover(true) }
            at(4.5) { self.notch.snapshot(to: "\(dir)/d-dash.png") }
            at(4.6) {
                self.notch.simulateHover(false)
                let left = DispatchTime.now()
                after(left, 1.0) { self.notch.snapshot(to: "\(dir)/e-closed.png") }
                after(left, 1.2) { NSApp.terminate(nil) }
            }
            return
        }
        if args.contains("--frames-voice-hide"), let dir = snapDir {
            // 통화 카드의 눈 버튼: 음악과 통화가 함께 뜬 채 대시보드에서 통화 표시를 숨기고 닫은 뒤, 마이크를 끄고, 다시 들어가는 장면
            at(0.5) { self.notch.updateMusic(music) }
            at(0.6) { self.notch.updateVoice(VoiceState(connected: true)) }
            at(1.4) { self.notch.snapshot(to: "\(dir)/a-closed.png") }
            at(1.5) { self.notch.simulateHover(true) }
            at(2.5) { self.notch.snapshot(to: "\(dir)/b-dash.png") }
            at(2.6) { self.notch.setVoiceHidden(true) }
            at(3.2) { self.notch.snapshot(to: "\(dir)/c-dash-hidden.png") }
            at(3.3) {
                self.notch.simulateHover(false)
                let left = DispatchTime.now()
                after(left, 1.0) { self.notch.snapshot(to: "\(dir)/d-closed-hidden.png") }
                // 숨긴 동안 마이크를 끄면 잠깐(2초) 보였다가 다시 숨는다
                after(left, 1.1) { self.notch.updateVoice(VoiceState(connected: true, muted: true)) }
                after(left, 1.9) { self.notch.snapshot(to: "\(dir)/e-peek.png") }
                after(left, 3.7) { self.notch.snapshot(to: "\(dir)/f-peek-end.png") }
                after(left, 3.8) { self.notch.updateVoice(VoiceState()) }
                after(left, 3.9) { self.notch.updateVoice(VoiceState(connected: true)) }   // 다시 들어가면 숨김이 풀려 있어야 한다
                after(left, 4.7) { self.notch.snapshot(to: "\(dir)/g-closed-rejoin.png") }
                after(left, 4.9) { NSApp.terminate(nil) }
            }
            return
        }
        if args.contains("--frames-peek-move"), let dir = snapDir {
            // 살짝 펼침 알림의 움직임을 눈으로 볼 때: 내려오는 동안(m)과 올라가는 동안(n) 0.06초마다
            for i in 0..<9 {
                at(1.0 + Double(i) * 0.06) { self.notch.snapshot(to: "\(dir)/m\(i).png") }
                at(2.5 + Double(i) * 0.06) { self.notch.snapshot(to: "\(dir)/n\(i).png") }
            }
            at(0.98) { self.notch.show(samples[1]) }
            at(2.48) { self.notch.primary.notiUntil = .distantPast; self.notch.primary.refresh() }
            at(3.5) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-timer"), let dir = snapDir {
            // 타이머: 혼자, 통화와 함께, 셋 다, 셋 다(음소거), 음악과 함께, 알림 센터 카드, 끝남 카드
            // 스톱워치: 혼자(맨 처음), 음악과 함께(옆 알약), 알림 센터 카드
            let run = TimerState(chosen: 300, total: 300, endsAt: Date().addingTimeInterval(222))
            let watch = TimerState.stopwatch(from: Date(), elapsed: 83)
            func scene(_ name: String, _ action: @escaping () -> Void) -> Scene { Scene("\(dir)/\(name).png", action) }
            runScenes([
                scene("a0-stopwatch") { self.notch.updateTimer(watch) },
                scene("a-timer") { self.notch.updateTimer(run) },
                scene("b-voice") { self.notch.updateVoice(VoiceState(connected: true)) },
                Scene(nil) { self.notch.updateMusic(music); self.notch.primary.trackInfoUntil = .distantPast; self.notch.primary.refresh() },
                scene("c-all") {},
                scene("c-muted") { self.notch.updateVoice(VoiceState(connected: true, muted: true, deafened: true)) },
                scene("c-music") { self.notch.updateVoice(VoiceState()) },
                Scene(nil) { self.notch.updateVoice(VoiceState(connected: true)) },
                scene("d-dash") { self.notch.simulateHover(true) },
                Scene(nil) { self.notch.simulateHover(false) },
                scene("e-done") { self.notch.updateTimer(TimerState(chosen: 300, total: 300, done: true)) },
                scene("f-music") { self.notch.updateTimer(TimerState()) },
                scene("g-stopwatch") { self.notch.updateTimer(watch) },
                scene("h-stopwatch-dash") { self.notch.simulateHover(true) },
            ])
            return
        }
        if args.contains("--frames-noti-x"), let dir = snapDir {
            // 인라인 알림에 마우스를 올려 ×가 나온 모습(긴 본문, 짧은 본문). 커지는 효과는 빼고 ×만 본다.
            runScenes([
                Scene("\(dir)/a-long.png") { self.notch.show(samples[1]); self.notch.primary.model.hovering = true },
                Scene("\(dir)/b-short.png") { self.notch.show(samples[0]) },
            ])
            return
        }
        if args.contains("--frames-peek"), let dir = snapDir {
            // 살짝 펼침 알림(--noti-peek): 두 줄, 이어서 한 줄, 볼륨이 끼어든 뒤 다시, 알림 센터를 엶, 끝나고 음악으로
            func scene(_ name: String, _ action: @escaping () -> Void) -> Scene { Scene("\(dir)/\(name).png", action) }
            runScenes([
                scene("a-long") { self.notch.show(samples[1]) },
                scene("a-x") { self.notch.primary.model.hovering = true },
                scene("b-short") { self.notch.primary.model.hovering = false; self.notch.show(samples[0]) },
                Scene(nil) { self.notch.updateMusic(music) },
                scene("c-volume") { self.notch.showHUD(HUDState(kind: .volume, level: 0.62)) },
                scene("d-again") { self.notch.primary.endHUD(); self.notch.show(samples[1]) },
                scene("e-dash") { self.notch.simulateHover(true) },
                scene("f-music") { self.notch.primary.notiUntil = .distantPast; self.notch.simulateHover(false); self.notch.primary.refresh() },
            ])
            return
        }
        if args.contains("--frames-dash-noti"), let dir = snapDir {
            // 대시보드가 열린 채 긴 알림(카카오톡)이 오는 장면: 대시보드 폭이 그대로인지 본다
            at(0.5) { self.notch.updateMusic(music) }
            at(1.0) { self.notch.simulateHover(true) }
            at(2.0) { self.notch.snapshot(to: "\(dir)/a-before.png") }
            at(2.2) { self.notch.show(samples[3]) }
            at(3.0) { self.notch.snapshot(to: "\(dir)/b-noti.png") }
            at(3.2) {
                self.notch.simulateHover(false)
                let left = DispatchTime.now()
                after(left, 1.0) { self.notch.snapshot(to: "\(dir)/c-closed.png") }
                after(left, 1.2) { NSApp.terminate(nil) }
            }
            return
        }
        if args.contains("--frames-groups"), let dir = snapDir {
            // 알림 묶음: 조용한 묶음 펼치기, 접기, 묶음 지우기. --demo-synology, --slow와 함께 쓴다.
            // 조용한 앱은 -noti.quietApps '("com.synology.cloudstationui")'로 준다. --demo-one: 조용한 알림을 하나만 둔다.
            let syn = "com.synology.cloudstationui"
            if args.contains("--demo-one") {
                let first = demoList.first { $0.bundleID.lowercased() == syn }?.id
                demoList.removeAll { $0.bundleID.lowercased() == syn && $0.id != first }
            }
            let span = 0.38 * animScale
            func shoot(_ name: String, _ t: Double, _ action: @escaping () -> Void) {
                at(t) {
                    let base = DispatchTime.now()
                    action()
                    for k in 0..<6 { after(base, span * (0.05 + Double(k) * 0.19)) { self.notch.snapshot(to: "\(dir)/\(name)\(k).png") } }
                }
            }
            let step = span + 0.6, start = 1.0 + 0.6 * animScale + 0.5
            at(0.5) { self.notch.simulateHover(true) }
            shoot("a-open", start) { self.notch.primary.handle(.toggleGroup(syn)) }
            shoot("b-close", start + step) { self.notch.primary.handle(.toggleGroup(syn)) }
            shoot("c-clear", start + step * 2) {
                demoList.removeAll { $0.bundleID.lowercased() == "com.kakao.kakaotalkmac" }
                self.notch.primary.handle(.clearGroup("com.kakao.kakaotalkmac"))
            }
            at(start + step * 3) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-music-card"), let dir = snapDir {
            // 열린 대시보드의 음악 카드: 다음 곡(커버는 0.2초 늦게 옴) → 일시정지 → 닫기(×). --slow와 함께 쓴다.
            // --card-playing: 일시정지하지 않고 재생 중에 닫는다. --card-back: 이전 곡 버튼을 누른 것처럼 바뀐다
            var next = music
            next.title = "다음 곡 제목"; next.artist = "다른 가수"; next.artwork = nil
            var loaded = next; loaded.artwork = fakeAvatar("♫", .systemBlue)
            var paused = loaded; paused.playing = false; paused.rate = 0
            let span = 0.5 * animScale
            func shots(_ t: Double, _ tag: String) {
                for k in 0..<8 { at(t + span * Double(k) / 7) { self.notch.snapshot(to: "\(dir)/\(tag)\(k).png") } }
            }
            at(0.5) { self.notch.updateMusic(music) }
            at(1.0) { self.notch.simulateHover(true) }
            let t1 = 1.5 + span, t2 = t1 + span + 1, t3 = t2 + span + 1
            at(t1) {
                if args.contains("--card-back") { self.notch.controllers.forEach { $0.backPressedAt = Date() } }
                self.notch.updateMusic(next)
            }
            at(t1 + 0.2) { self.notch.updateMusic(loaded) }
            shots(t1 + 0.15, "a-next")
            if !args.contains("--card-playing") { at(t2) { self.notch.updateMusic(paused) } }
            shots(t2 + 0.02, "b-pause")
            at(t3) { self.notch.updateMusic(MusicState()) }
            shots(t3 + 0.02, "c-close")
            at(t3 + span + 1) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-dash-hud"), let dir = snapDir {
            // 대시보드가 열린 채 볼륨 HUD(또는 --frames-dash-input이면 한/A)가 떴다가 사라지는 장면을 찍는다
            let input = args.contains("--frames-dash-input")
            at(0.5) { self.notch.updateMusic(music) }
            at(1.0) { self.notch.simulateHover(true) }
            at(2.0) { self.notch.snapshot(to: "\(dir)/a-before.png") }
            at(2.2) { self.notch.showHUD(input ? HUDState(kind: .input, level: 0, glyph: "A")
                                                : HUDState(kind: .volume, level: 0.5)) }
            for k in 0..<8 { at(2.2 + 0.05 * Double(k)) { self.notch.snapshot(to: "\(dir)/h\(k).png") } }
            at(3.0) { self.notch.snapshot(to: "\(dir)/b-shown.png") }   // 다 나타난 모습
            at(4.4) { self.notch.snapshot(to: "\(dir)/c-after.png") }
            at(4.6) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-hover"), let dir = snapDir {
            // 마우스를 올렸을 때 움찔하며 커지는 장면(알림 센터는 열지 않고 반응만): 빈 모양, 음악이 뜬 모양
            func hover(_ t: Double, _ tag: String) {
                at(t) { self.notch.simulateHoverOnly(true) }
                for (i, dt) in [0.0, 0.05, 0.1, 0.2, 0.4].enumerated() { at(t + dt) { self.notch.snapshot(to: "\(dir)/\(tag)\(i).png") } }
                at(t + 0.6) { self.notch.simulateHoverOnly(false) }
                at(t + 1.0) { self.notch.snapshot(to: "\(dir)/\(tag)-out.png") }
            }
            hover(1.0, "idle")
            at(2.5) { self.notch.updateMusic(music) }
            hover(3.5, "music")
            at(5.0) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-noti-sizes"), let dir = snapDir {
            // 알림 크기 규격(작음, 보통)과 넘쳐서 줄인 알림을 한 장씩 찍는다(규격 설명용, 2026-12-07)
            let items = [("com.kakao.KakaoTalkMac", "카카오톡", "홍길동", "내일 봐요"),
                         ("com.hnc.Discord", "Discord", "친구 (#일반)", "안녕"),
                         ("com.hnc.Discord", "Discord", "디스코드 친구 (#일반, 채팅)", "노치 알림 테스트 메시지입니다"),
                         ("com.hnc.Discord", "Discord", "디스코드 친구 (#일반, 채팅)", "노치 알림 테스트 메시지입니다. 조금 길게 씁니다")]
            for (i, s) in items.enumerated() {
                let t = 1.0 + Double(i) * 2.0
                at(t) { self.notch.show(NotiItem(appName: s.1, bundleID: s.0, title: s.2, subtitle: nil, body: s.3, icon: appIcon(s.0))) }
                at(t + 1.2) { self.notch.snapshot(to: "\(dir)/size\(i).png") }
            }
            at(9.5) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-inline"), let dir = snapDir {
            // 빈 노치에서 음악 인라인이 펼쳐지는 장면과, 음악이 사라져 다시 접히는 장면을 찍는다(--slow와 함께 쓴다)
            let span = 0.36 * animScale
            at(2.0) { self.notch.updateMusic(music) }
            at(2.0 + span + 1.0) { self.notch.updateMusic(MusicState()) }
            for k in 0..<8 {
                let dt = span * Double(k) / 7
                at(2.0 + dt) { self.notch.snapshot(to: "\(dir)/in\(k).png") }
                at(2.0 + span + 1.0 + dt) { self.notch.snapshot(to: "\(dir)/sw\(k).png") }
            }
            at(2.0 + 2 * span + 2.0) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-hud"), let dir = snapDir {
            // 볼륨 HUD가 펼쳐지는 장면과, 떠 있는 동안 밝기 HUD로 바뀌는 장면을 찍는다(--slow 2와 함께 쓴다).
            // --frames-hud-music이면 음악 인라인이 떠 있는 상태에서 시작한다.
            if args.contains("--frames-hud-music") { at(0.5) { self.notch.updateMusic(music) } }
            let span = 0.4 * animScale
            at(2.0) { self.notch.showHUD(HUDState(kind: .volume, level: 0.62)) }
            at(2.0 + span + 0.3) { self.notch.showHUD(HUDState(kind: .brightness, level: 0.35)) }
            for k in 0..<8 {
                let dt = span * Double(k) / 7
                at(2.0 + dt) { self.notch.snapshot(to: "\(dir)/in\(k).png") }
                at(2.0 + span + 0.3 + dt) { self.notch.snapshot(to: "\(dir)/sw\(k).png") }
            }
            at(2.0 + 2 * span + 1.0) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-input"), let dir = snapDir {
            // 한/A 표시가 빈 노치에서 펼쳐지는 장면과, 떠 있는 동안 한→A로 바뀌는 장면을 찍는다(--slow와 함께 쓴다).
            // --frames-input-music이면 음악 인라인이 떠 있는 상태에서 시작한다.
            if args.contains("--frames-input-music") { at(0.5) { self.notch.updateMusic(music) } }
            let span = 0.4 * animScale
            at(0.3) { self.notch.setInitialInput(HUDState(kind: .input, level: 0, glyph: "A")) }
            at(2.0) { self.notch.showHUD(HUDState(kind: .input, level: 0, glyph: "한")) }
            at(2.0 + span + 0.3) { self.notch.showHUD(HUDState(kind: .input, level: 0, glyph: "A")) }  // --slow 4 이하에서는 떠 있는 동안 바뀐다
            for k in 0..<8 {
                let dt = span * Double(k) / 7
                at(2.0 + dt) { self.notch.snapshot(to: "\(dir)/in\(k).png") }
                at(2.0 + span + 0.3 + dt) { self.notch.snapshot(to: "\(dir)/sw\(k).png") }
            }
            // 마지막 입력 뒤 1.5초에 사라진다: 사라지는 장면도 찍는다
            let outAt = 2.0 + span + 0.3 + 1.5
            for k in 0..<8 {
                at(outAt + span * Double(k) / 7) { self.notch.snapshot(to: "\(dir)/out\(k).png") }
            }
            at(outAt + span + 1.0) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames-idle-pill"), let dir = snapDir {
            // 빈 아일랜드 알약 하나(대기 표시는 --island-idle, 시계는 --island-clock): 크기 확인용
            at(1.2) { self.notch.snapshot(to: "\(dir)/idle.png") }
            at(1.4) { NSApp.terminate(nil) }
            return
        }
        if args.contains("--frames"), let dir = snapDir {
            // 대시보드가 열리고 닫히는 중간 장면을 찍는다(--slow와 함께 쓴다).
            // --frames-idle이면 음악 없이 빈 노치에서 연다.
            if !args.contains("--frames-idle") { at(0.5) { self.notch.updateMusic(music) } }
            let span = 0.8 * animScale
            at(2.0) { self.notch.simulateHover(true) }
            at(2.0 + span + 1.5) { self.notch.simulateHover(false) }
            for k in 0..<10 {
                let dt = span * Double(k) / 9
                at(2.0 + dt) { self.notch.snapshot(to: "\(dir)/open\(k).png") }
                // 닫힘은 마우스가 벗어나고 0.3초 뒤에 시작한다
                at(2.0 + span + 1.5 + 0.3 + dt) { self.notch.snapshot(to: "\(dir)/close\(k).png") }
            }
            at(2.0 + 2 * span + 3.5) { NSApp.terminate(nil) }
            return
        }
        var next = music
        next.title = "아주 긴 노래 제목이 들어가면 어떻게 될까"; next.artist = "꽤 긴 가수 이름 테스트"
        next.elapsed = 0; next.timestamp = Date()
        func scene(_ name: String, _ action: @escaping () -> Void) -> Scene { Scene(snapDir.map { "\($0)/\(name).png" }, action) }
        runScenes([
            scene("d1-music") { self.notch.updateMusic(music) },
            // 곡 넘김: 잠깐 넓어지며 제목·가수를 보인다
            scene("d1b-track") { self.notch.updateMusic(next) },
            scene("d2-kakao") { self.notch.show(samples[3]) },
            scene("d3-discord") { self.notch.show(samples[2]) },
            Scene(nil) { self.notch.showHUD(HUDState(kind: .volume, level: 0.62)) },
            scene("d4-volume") { self.notch.showHUD(HUDState(kind: .volume, level: 0.69)) },
            scene("d4b-muted") { self.notch.showHUD(HUDState(kind: .volume, level: 0.69, muted: true)) },
            scene("d5-brightness") { self.notch.showHUD(HUDState(kind: .brightness, level: 0.35)) },
            scene("d5b-input-ko") { self.notch.showHUD(HUDState(kind: .input, level: 0, glyph: "한")) },
            scene("d5c-input-en") { self.notch.showHUD(HUDState(kind: .input, level: 0, glyph: "A")) },
            // 볼륨 등의 표시와 알림이 제 시간에 스스로 끝나 음악으로 돌아오는 것까지 기다린다
            Scene(nil, until: { self.notch.model.inline == .music }) {},
            scene("d6-dashboard") { self.notch.simulateHover(true) },
            scene("d7-back-to-music") { self.notch.simulateHover(false) },
        ])
    }

    /// 데모 장면 하나: 할 일, 끝났다고 볼 조건(없으면 바로), 찍을 파일(없으면 찍지 않음)
    struct Scene {
        let path: String?
        let until: () -> Bool
        let action: () -> Void
        init(_ path: String?, until: @escaping () -> Bool = { true }, _ action: @escaping () -> Void) {
            self.path = path; self.until = until; self.action = action
        }
    }

    /// 장면을 차례로 돌린다. 정한 시각에 찍는 대신, 모양이 멈춘 것을 확인하면 바로 찍고 다음으로 넘어간다(2026-12-29).
    /// Mac이 바빠 움직임이 늦어져도 덜 끝난 모습을 찍지 않고, 한가하면 기다리지 않는다. 다 돌면 앱을 끝낸다.
    func runScenes(_ scenes: [Scene]) {
        let tick = 0.06, least = 0.5, most = 12.0   // 글자가 서서히 나타나는 시간(0.25초 안팎)까지 넉넉히 least초는 기다린다
        func run(_ i: Int) {
            guard i < scenes.count else { NSApp.terminate(nil); return }
            let s = scenes[i], start = Date()
            var last = CGRect.null, same = 0
            s.action()
            func wait() {
                DispatchQueue.main.asyncAfter(deadline: .now() + tick) {
                    let box = self.notch.primary.shownBox(), took = Date().timeIntervalSince(start)
                    same = box == last && s.until() ? same + 1 : 0
                    last = box
                    if took > most { log("[장면] 실패 \(i): \(Int(most))초 안에 멈추지 않음") }
                    guard took > most || (same >= 3 && took >= least) else { wait(); return }
                    if let p = s.path { self.notch.snapshot(to: p) }
                    run(i + 1)
                }
            }
            wait()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { run(0) }
    }
}
