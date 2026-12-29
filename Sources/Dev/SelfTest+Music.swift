// SelfTest+Music.swift: 논리 점검 중 음악 표시와 곡 바뀜, 재생 위치

import Cocoa
import SwiftUI
import CoreAudio

extension SelfTest {
    static func trackChanges() {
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
    static func webPreviewMask() {
        let c = freshController(island: true)
        var web = song("아주 긴 웹 영상 제목", playing: true, bundle: "com.google.Chrome")
        web.artwork = NSImage(size: NSSize(width: 4, height: 4))
        c.updateMusic(web)
        let shown = c.model.centerTitleWidth(.music)
        c.setWebMask(WebPreviewMask(hideTitle: true, hideArt: true))
        check(shown > 0 && c.model.centerTitleWidth(.music) == 0 && c.model.inlineTitleHidden && c.model.inlineArtHidden
              && c.model.music.withoutArtwork.artwork == nil && c.model.music.artwork != nil,
              "웹 미리보기 가림: 이름을 가리면 가운데 제목이 빠지고, 커버는 미리보기에서만 빠짐", "제목 폭 \(shown)")
        c.updateMusic(song("스포티파이 곡", playing: true))
        check(!c.model.inlineTitleHidden && !c.model.inlineArtHidden && c.model.centerTitleWidth(.music) > 0,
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

    // MARK: 음악 앱 우선(2026-12-08)

    /// 지금 재생 앱이 웹 브라우저여도 직접 읽은 음악 앱이 재생 중이면 음악 앱을 보이고, 지금 재생 앱이 켜 둔 음악 앱이거나
    /// 음악 앱이 멈춰 있으면 지금 재생 정보 그대로 둔다
    static func musicAppFirst() {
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
    static func pauseKeep() {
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
    static func staleMusicPosition() {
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

    // MARK: 셔플, 반복

    /// 반복 버튼: 음악 앱은 끔 → 전체 → 한 곡 → 끔, 스포티파이는 끔 ↔ 켬
    static func repeatCycle() {
        let music = "com.apple.Music", spotify = "com.spotify.client"
        let m1 = PlaybackModes.nextRepeat(.off, bundle: music), m2 = PlaybackModes.nextRepeat(m1, bundle: music)
        let m3 = PlaybackModes.nextRepeat(m2, bundle: music)
        check(m1 == .all && m2 == .one && m3 == .off, "반복(음악 앱): 끔 → 전체 → 한 곡 → 끔")
        check(PlaybackModes.nextRepeat(.off, bundle: spotify) == .all && PlaybackModes.nextRepeat(.all, bundle: spotify) == .off
              && PlaybackModes.nextRepeat(.one, bundle: spotify) == .off, "반복(스포티파이): 끔 ↔ 켬")
        check(!PlaybackModes().known && !PlaybackModes(bundle: spotify).known
              && PlaybackModes(bundle: spotify, shuffle: false).known, "셔플, 반복 상태를 모르면 버튼을 숨김")
    }

    /// 음악 앱 직접 읽기를 켤 때: 웹 브라우저나 설정에서 뺀 앱이 재생 중이면, 또는 재생 정보가 비었는데 음악 앱이 켜져 있으면(2026-12-17)
    static func scriptedAsk() {
        let emptyRunning = ScriptedMusic.shouldAsk(nowPlayingBundle: "", runningMusicApp: true)
        let emptyNone = ScriptedMusic.shouldAsk(nowPlayingBundle: "", runningMusicApp: false)
        let web = ScriptedMusic.shouldAsk(nowPlayingBundle: "com.google.Chrome", runningMusicApp: true)
        check(emptyRunning && !emptyNone && web, "음악 앱 직접 읽기: 재생 정보가 비어도 음악 앱이 켜져 있으면 물어봄, 꺼져 있으면 묻지 않음")
    }

    /// 재생 막대로 옮긴 직후의 옛 위치: 스포티파이에서 받은 순서 그대로(100초를 누르고 0.85초 뒤 30초를 누름, 2026-12-22)
    static func seekGuard() {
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
    static func musicHide() {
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

    // MARK: 멈춤 위치

    /// 스포티파이가 멈추는 순간 보내는 "멈춤, 마지막 재생 시작 위치, 그때 시각, 속도 1"은 지금 위치로 고쳐 읽는다(재생바가 되돌아가지 않게)
    static func pausedPositionRule() {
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
