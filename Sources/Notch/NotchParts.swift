// NotchParts.swift: 노치 화면의 작은 부품: 보낸 사람 사진, 앨범 커버, 파형, 레벨 막대와 계산 도우미.

import Cocoa
import SwiftUI
import Combine
import CoreAudio

// MARK: - 작은 부품

/// 프로필 사진이 있으면 원형 사진에 작은 앱 아이콘 배지를, 없으면 앱 아이콘을 보여 준다.
struct SenderIcon: View {
    let item: NotiItem
    let size: CGFloat
    /// macOS 앱 아이콘 그림에는 둘레에 투명한 여백(실측 약 15%)이 있다. true면 그만큼 키워 그려서
    /// 보이는 아이콘 모양이 size를 꽉 채우게 한다(인라인 알림에서 음악 커버와 같은 크기로 보이게).
    var fillAppIcon = false
    /// 아일랜드: 알약 끝과 같은 곡선으로 잘라 동심원이 되게 한다. 알약 끝은 정확한 반원이 아니라 부드러운 모서리
    /// (NotchShape.smoothing)라, 원으로 자르면 간격이 고르지 않아 보였다(2026-12-06). 같은 모양을 줄인 것으로 자른다.
    var circle = false
    static func islandClip(_ size: CGFloat) -> NotchShape { NotchShape(top: 0, bottom: size / 2, island: true) }

    /// 앱 아이콘을 칸(size)에 그릴 크기. macOS 앱 아이콘은 그림 둘레에 투명한 여백(약 15%)이 있어, fill이면 그만큼
    /// 키워(÷0.85) 칸을 채운다. circle(아일랜드의 둥근 칸)이면 모서리 여백까지 잘리도록 조금 더(×1.12) 키운다.
    static func drawnSize(_ size: CGFloat, fill: Bool, circle: Bool) -> CGFloat {
        let drawn = fill ? size / 0.85 : size
        return circle ? drawn * 1.12 : drawn
    }

    var body: some View {
        if let avatar = item.avatar {
            Image(nsImage: avatar)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: size, height: size)
                .clipShape(circle ? AnyShape(Self.islandClip(size)) : AnyShape(Circle()))
                .overlay(alignment: .bottomTrailing) {
                    Image(nsImage: item.icon)
                        .resizable()
                        .frame(width: size / 2, height: size / 2)
                        .offset(x: size * 0.14, y: size * 0.14)
                }
        } else {
            let drawn = Self.drawnSize(size, fill: fillAppIcon, circle: circle)
            Image(nsImage: item.icon)
                .resizable()
                .frame(width: drawn, height: drawn)
                .frame(width: size, height: size)
                .clipShape(circle ? AnyShape(Self.islandClip(size)) : AnyShape(Rectangle()))
        }
    }
}

/// 앨범 아트. 없으면 재생 중인 앱의 아이콘.
struct Artwork: View {
    let music: MusicState
    let size: CGFloat
    let corner: CGFloat
    /// 음악 카드 자리에서 곡이 바뀌면 커버를 밀어 바꾼다. 인라인은 노치 전환과 함께 움직이므로 쓰지 않는다.
    var animatesChange = false
    /// 밀어 올리는 방향: 1이면 위로(다음 곡), -1이면 아래로(이전 곡)
    var direction: CGFloat = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 바뀌는 동안 남겨 두는 이전 그림
    @State private var previous: NSImage?
    /// 밀어 바꾸는 중인지. 아니면 제자리에서 서서히 바꾼다(같은 곡의 그림만 다시 온 때, 동작 줄이기 설정)
    @State private var pushing = false
    /// 새 커버를 기다리는 중(이전 커버를 그대로 보인다)
    @State private var waiting = false
    /// 움직임(0 시작 → 1 끝)과 이전 그림의 흐려짐(0 → 1). 이전 그림은 더 빨리 사라져 날짜, 알림 목록과 겹쳐 보이지 않는다.
    @State private var move: CGFloat = 1
    @State private var fade: CGFloat = 1
    @State private var work: DispatchWorkItem?
    @State private var generation = 0

    /// 새 곡의 커버가 아직 안 왔으면 이전 커버를 이만큼까지 붙들고 기다린다(그사이 앱 아이콘이 번쩍 보이지 않게)
    private static let coverWait = 0.8
    /// 미는 거리(커버 크기의 비율), 가장 작을 때의 크기, 가장 흐릴 때의 블러(커버 크기의 비율)
    private static let travel: CGFloat = 0.36, small: CGFloat = 0.7, blur: CGFloat = 0.12

    private struct Shown: Equatable { let track: String; let picture: NSImage }
    private var shown: Shown { Shown(track: music.bundle + "\u{1}" + music.title + "\u{1}" + music.artist, picture: picture) }

    /// 보여 줄 그림: 앨범 커버, 없으면 재생 앱 아이콘, 그것도 없으면 음표 기호
    private var picture: NSImage {
        if let art = music.artwork { return art }
        if !music.bundle.isEmpty { return appIcon(music.bundle) }
        return NSImage(systemSymbolName: "music.note", accessibilityDescription: nil) ?? NSImage()
    }

    /// 이미지 뷰 하나에 그림만 바꿔 넣는다. 그림 종류마다 다른 뷰로 갈아 끼우면, 곡이 바뀌어 커버가 잠깐 없어질 때
    /// 새로 생긴 뷰가 애니메이션 없이 최종 위치에 바로 놓여서 노치가 넓어지는 동안 커버만 먼저 가 있는 것처럼 보였다.
    var body: some View {
        let on = pushing && animatesChange
        ZStack {
            // 새 그림: 밀리는 반대쪽에서 작고 흐린 채로 들어와 커지며 선명해진다
            cover(picture)
                .scaleEffect(on ? Self.small + (1 - Self.small) * move : 1)
                .blur(radius: on ? size * Self.blur * (1 - move) : 0)
                .offset(y: on ? direction * size * Self.travel * (1 - move) : 0)
                .opacity(on ? move : 1)
            // 이전 그림: 작아지고 흐려지며 밀려 나간다(블러 리플레이스 + 푸시, 2026-12-22 상우님 요청)
            if animatesChange, let previous {
                cover(previous)
                    .scaleEffect(on ? 1 - (1 - Self.small) * move : 1)
                    .blur(radius: on ? size * Self.blur * move : 0)
                    .offset(y: on ? -direction * size * Self.travel * move : 0)
                    .opacity(1 - fade)
                    .transition(.identity)
            }
        }
        .frame(width: size, height: size)
        .onChange(of: shown) { old, new in changed(from: old, to: new) }
        .onChange(of: animatesChange) { _, on in if !on { finish() } }
    }

    private func cover(_ image: NSImage) -> some View {
        Image(nsImage: image)
            .resizable()
            .aspectRatio(contentMode: .fill)
            .frame(width: size, height: size)
            .clipShape(SmoothRect(radius: corner))   // 노치와 같은 정도의 부드러운 모서리
            // 어두운 커버가 검은 노치 배경에 묻히지 않도록 옅은 테두리(1픽셀, 흰색 26%)로 윤곽을 잡는다
            .overlay(SmoothRect(radius: corner).stroke(Color.white.opacity(0.26), lineWidth: 0.5))
    }

    private func changed(from old: Shown, to new: Shown) {
        guard animatesChange else { return }
        if new.track != old.track {
            // 커버를 기다리는 중에 또 넘어가면 보이고 있던 그림에서 이어서 바꾼다
            begin(from: waiting ? previous ?? old.picture : old.picture, push: !reduceMotion)
        } else if waiting {
            if music.artwork != nil { schedule(after: 0.02) }   // 기다리던 커버가 왔다
        } else if previous == nil {
            // 같은 곡의 그림만 다시 왔다(대개 같은 그림이라 보이지 않는다)
            begin(from: old.picture, push: false)
        }
    }

    private func begin(from old: NSImage, push: Bool) {
        // 곡이 바뀌는 순간은 노치 전환의 withAnimation 안이라, 시작 모습은 애니메이션 없이 놓는다
        var tr = Transaction(); tr.disablesAnimations = true
        withTransaction(tr) {
            previous = old
            pushing = push
            waiting = true
            move = 0
            fade = 0
        }
        schedule(after: music.artwork == nil ? Self.coverWait : 0.02)
    }

    /// 시작 모습이 한 번 그려진 뒤에 움직이기 시작한다
    private func schedule(after delay: Double) {
        work?.cancel()
        generation += 1
        let now = generation
        let w = DispatchWorkItem {
            waiting = false
            withAnimation(pushing ? easeOutAnim(0.26) : .easeInOut(duration: 0.3 * animScale)) { fade = 1 }
            withAnimation(.spring(response: 0.46 * animScale, dampingFraction: 0.82)) { move = 1 } completion: {
                if generation == now { finish() }
            }
        }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    private func finish() {
        work?.cancel()
        generation += 1
        previous = nil
        pushing = false
        waiting = false
        move = 1
        fade = 1
    }
}

/// 네 모서리가 NotchShape와 같은 정도(smoothing, pull)로 부드러운 사각형
struct SmoothRect: Shape {
    var radius: CGFloat
    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    func path(in r: CGRect) -> Path {
        let k = NotchShape.pull
        let d = max(0, min(radius * NotchShape.smoothing, r.width / 2, r.height / 2))
        func corner(_ p: inout Path, from a: CGPoint, via c: CGPoint, to z: CGPoint) {
            p.addCurve(to: z,
                       control1: CGPoint(x: a.x + (c.x - a.x) * k, y: a.y + (c.y - a.y) * k),
                       control2: CGPoint(x: z.x + (c.x - z.x) * k, y: z.y + (c.y - z.y) * k))
        }
        var p = Path()
        p.move(to: CGPoint(x: r.minX + d, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - d, y: r.minY))
        corner(&p, from: CGPoint(x: r.maxX - d, y: r.minY), via: CGPoint(x: r.maxX, y: r.minY), to: CGPoint(x: r.maxX, y: r.minY + d))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - d))
        corner(&p, from: CGPoint(x: r.maxX, y: r.maxY - d), via: CGPoint(x: r.maxX, y: r.maxY), to: CGPoint(x: r.maxX - d, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + d, y: r.maxY))
        corner(&p, from: CGPoint(x: r.minX + d, y: r.maxY), via: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.minX, y: r.maxY - d))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + d))
        corner(&p, from: CGPoint(x: r.minX, y: r.minY + d), via: CGPoint(x: r.minX, y: r.minY), to: CGPoint(x: r.minX + d, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// 스포티파이 소리의 대역별 세기(0~1, 낮은음 → 높은음 5개). AudioLevelTap이 초당 약 30번 갱신한다.
/// 소리 세기. 화면을 다시 그리게 하지 않는 보통 클래스다: 파형은 자기 TimelineView가 그릴 때마다
/// 이 값을 읽는다(초당 15번). (예전엔 @Published라 값이 들어올 때마다 따로 다시 그려, 타임라인과 합쳐 초당 수십 번 그렸다)
final class AudioLevels {
    /// 화면마다 노치가 있어도 소리 세기는 하나를 함께 쓴다
    static let shared = AudioLevels()
    var values: [Float] = []
    /// 마지막으로 값을 받은 시각. 0.5초 넘게 안 오면 소리를 못 받는 것으로 본다.
    var updated = Date.distantPast
    var live: Bool { Date().timeIntervalSince(updated) < 0.5 && values.count == 5 }
}

/// 파형이 움직이는 시각. 점검(--demo-still)에서는 늘 같은 모양이 되게 멈춰 둔다.
func waveTime(_ d: Date) -> Double { LaunchOptions.demoStill ? 1000 : d.timeIntervalSinceReferenceDate }

/// 파형 막대 다섯 개. 스포티파이 소리를 받으면 대역별 세기를 그대로 보여 주고,
/// 못 받으면(권한 없음 등) 재생 중일 때만 임의로 움직인다.
/// 통화 파형: 한 파형 안에서 왼쪽은 주황(내 목소리), 오른쪽은 초록(상대 목소리)이 중심이고 가운데에서 두 색이 겹친다.
/// 색과 치수는 VoiceWaveLook, 막대 높이 계산은 VoiceWaveMath(Voice/VoiceWave.swift).
/// 같은 자리의 두 막대는 큰 쪽을 먼저, 작은 쪽을 그 위에 그려 둘 다 보이게 한다. 소리가 없는 자리는 흐린 점이다.
struct VoiceWaveBars: View {
    let levels: VoiceLevels
    /// 마이크 음소거(주황을 그리지 않는다), 헤드셋 음소거(둘 다 그리지 않는다)
    var muted = false
    var deafened = false
    /// 화면에 실제로 보이는지(가려지거나 화면이 꺼지면 멈춘다)
    var onScreen = true
    /// 칸 한 개의 한 변(막대 폭과 높이의 기준). 파형은 width 폭의 가운데에 놓인다.
    var box: CGFloat = 28
    var width: CGFloat = 56
    /// 노치: 막대 7개가 width를 왼쪽 끝부터 오른쪽 끝까지 채운다
    var fills = false
    @Environment(\.displayScale) private var scale

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !onScreen)) { _ in
            let n = fills ? VoiceWaveLook.notchBars : VoiceWaveLook.bars
            let mic = VoiceWaveMath.bars(muted || deafened ? nil : levels.liveMic, count: n, centerLeft: true)
            let speaker = VoiceWaveMath.bars(deafened ? nil : levels.liveSpeaker, count: n, centerLeft: false)
            Canvas { gc, size in
                let s = max(scale, 1)
                let wPx = max(1, (box * VoiceWaveLook.barRatio * s).rounded())      // 막대 폭(픽셀, 정수)
                let gapPx = max(1, (wPx * VoiceWaveLook.gapRatio).rounded())        // 간격(픽셀, 정수: 모든 간격이 같게)
                let spanPx = wPx * CGFloat(n) + gapPx * CGFloat(n - 1)
                let leftPx = ((size.width * s - spanPx) / 2).rounded()              // 묶음을 영역 가운데에
                let maxH = box * VoiceWaveLook.heightRatio
                for i in 0..<n {
                    let x = fills ? waveBarX(i, of: n, bar: wPx, span: size.width * s) / s : (leftPx + (wPx + gapPx) * CGFloat(i)) / s, w = wPx / s
                    func bar(_ h: CGFloat, _ color: Color) {
                        let rect = CGRect(x: x, y: (size.height - h) / 2, width: w, height: h)
                        gc.fill(Path(roundedRect: rect, cornerRadius: w / 2), with: .color(color))
                    }
                    let layers = [(mic[i], VoiceWaveLook.mic), (speaker[i], VoiceWaveLook.speaker)]
                        .filter { $0.0 > 0 }.sorted { $0.0 > $1.0 }
                    if layers.isEmpty {
                        let t = Double(i) / Double(n - 1)
                        bar(w, VoiceWaveLook.blend(1 - VoiceWaveMath.micShare(t)).opacity(VoiceWaveLook.idleOpacity))
                    }
                    for (v, color) in layers { bar(maxH * CGFloat(0.18 + 0.82 * v), color) }
                }
            }
            .frame(width: width, height: box)
        }
        .frame(width: width, height: box)
    }
}

/// 막대 n개가 폭 span을 양 끝까지 채울 때 i번째 막대의 왼쪽 자리(모두 픽셀, 정수)
func waveBarX(_ i: Int, of n: Int, bar: CGFloat, span: CGFloat) -> CGFloat { ((span - bar) * CGFloat(i) / CGFloat(max(n - 1, 1))).rounded() }

struct MusicBars: View {
    let playing: Bool
    let levels: AudioLevels
    /// 화면에 실제로 보이는지(가려지거나 화면이 꺼지면 멈춘다)
    var onScreen = true
    /// 앨범 커버 색조
    var tint: Color = .white
    /// 막대가 놓이는 정사각 영역의 한 변(pt, 앨범 커버와 같은 크기). 막대 묶음은 영역 가운데에 놓이고 세로 가운데를 기준으로 위아래로 자란다.
    var box: CGFloat = 28
    /// 노치: 막대 6개가 영역을 왼쪽 끝부터 오른쪽 끝까지 채워 커버와 폭이 같다(2027-01-02 상우님과 시안으로 정함)
    var fills = false
    /// 막대 폭, 묶음 폭, 최대 높이는 모두 영역 크기에 비례한다(2026-12-07). 예전에는 폭 2.4pt, 높이 16pt로 고정이고
    /// 막대가 영역 끝에서 끝까지 퍼져서, 노치(28pt)에서는 넓게 퍼져 커버보다 커 보이고 아일랜드(16pt)에서는 촘촘하고
    /// 높이가 영역을 꽉 채워 서로 달라 보였다. 이제 두 곳 모두 같은 비율이고 커버보다 작은 묶음이다.
    /// 막대 폭(영역의 7%)과 막대 사이 간격(막대 폭의 1.4배). 다섯 막대 묶음 폭은 영역의 약 74%.
    private var barWidth: CGFloat { box * 0.07 }
    private let gapRatio: CGFloat = 1.4
    /// 막대가 가장 클 때의 높이(영역의 60%)
    private var barMaxHeight: CGFloat { box * 0.6 }
    @Environment(\.displayScale) private var scale

    /// i번째 막대의 높이 비율(0~1). 소리를 받으면 대역 세기, 못 받으면 재생 중일 때만 임의로 움직인다.
    private func level(_ i: Int, live: Bool, t: Double) -> Double {
        if live {
            guard fills else { return 0.18 + 0.82 * Double(levels.values[i]) }
            // 대역은 다섯 개라, 여섯 막대에는 이웃한 두 대역 사이 값을 쓴다
            let p = Double(i) * 4 / 5, a = min(Int(p), 3), f = p - Double(a)
            return 0.18 + 0.82 * (Double(levels.values[a]) * (1 - f) + Double(levels.values[a + 1]) * f)
        }
        guard playing else { return 0.25 }
        let phase = t * (2.1 + Double(i) * 0.65) + Double(i) * 1.3
        return 0.3 + 0.7 * abs(sin(phase))
    }

    /// 막대마다 두께가 달라 보이지 않도록, 폭과 가로 위치를 화면 픽셀 단위로 맞춰 직접 그린다.
    /// (2.4pt처럼 픽셀과 안 맞는 폭을 그대로 쓰면 막대마다 픽셀 경계에 걸치는 정도가 달라 두께가 달라 보였다.)
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !playing || !onScreen)) { ctx in
            let t = waveTime(ctx.date)
            let live = levels.live
            let values: [Double] = (0..<(fills ? 6 : 5)).map { level($0, live: live, t: t) }
            Canvas { gc, size in
                let s = max(scale, 1)
                let wPx = max(1, (barWidth * s).rounded())              // 막대 폭(픽셀, 정수)
                let gapPx = max(1, (wPx * gapRatio).rounded())          // 막대 사이 간격(픽셀, 정수: 모든 간격이 같게)
                let spanPx = wPx * 5 + gapPx * 4
                let leftPx = ((size.width * s - spanPx) / 2).rounded()  // 묶음을 영역 가운데에
                for (i, v) in values.enumerated() {
                    let xPx = fills ? waveBarX(i, of: values.count, bar: wPx, span: size.width * s) : leftPx + (wPx + gapPx) * CGFloat(i)   // 막대 왼쪽 위치(픽셀, 정수)
                    let h = barMaxHeight * CGFloat(v)
                    let rect = CGRect(x: xPx / s, y: (size.height - h) / 2, width: wPx / s, height: h)
                    gc.fill(Path(roundedRect: rect, cornerRadius: wPx / s / 2), with: .color(tint))
                }
            }
            .frame(width: box, height: box)
        }
    }
}

/// 애플 인텔리전스 Siri 느낌의 파형. 덩어리 세 겹을 가로로 나눠 왼쪽은 낮은음, 가운데는 중간음, 오른쪽은 높은음에
/// 맞춰 부풀린다. 겹은 빛을 더하듯(plusL) 겹친다.
///
/// SwiftUI(Canvas + TimelineView)로 그리면 프레임마다 노치 창 전체를 다시 배치·렌더링해 CPU를 많이 썼다.
/// 그래서 Core Animation 레이어 세 개(CAShapeLayer)를 직접 두고, 디스플레이 링크(초당 15번)로 모양만 바꾼다.
/// SwiftUI는 색조나 재생 상태가 바뀔 때만 관여하고, 위치·투명도 전환은 그대로 SwiftUI가 맡는다.
struct SiriWave: NSViewRepresentable {
    let playing: Bool
    let levels: AudioLevels
    /// 화면에 실제로 보이는지(가려지거나 화면이 꺼지면 멈춘다)
    var onScreen = true
    var tint: Color = .white
    var box: CGFloat = 28

    func makeNSView(context: Context) -> WaveLayerView { WaveLayerView(levels: levels) }

    func updateNSView(_ v: WaveLayerView, context: Context) {
        v.colors = Self.palette(tint)
        v.playing = playing
        v.running = playing && onScreen
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: WaveLayerView, context: Context) -> CGSize? {
        CGSize(width: box, height: box)
    }

    /// 세 겹 모두 앨범 커버 색조(tint)의 색상 그대로 쓰고, 채도만 조금씩 달리해 겹을 구분한다.
    /// 밝기도 커버 색조의 밝기를 쓴다(예전에는 1로 올려서 어두운 커버도 연한 색이 나왔다).
    /// 커버가 무채색이면 밝은 회색(밝기 0.6)으로 맞춘다. 세 겹이 빛을 더하며 겹쳐도 흰색으로 날아가지 않게 낮춘 값이다.
    static func palette(_ tint: Color) -> [NSColor] {
        let ns = NSColor(tint).usingColorSpace(.sRGB) ?? .white
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getHue(&h, saturation: &sat, brightness: &b, alpha: &a)
        if sat < 0.15 { return Array(repeating: NSColor(white: 0.6, alpha: 1), count: 3) }
        return [1.0, 0.7, 0.85].map { k in
            NSColor(hue: h, saturation: min(0.9, sat * CGFloat(k)), brightness: b, alpha: 1)
        }
    }
}

/// SiriWave의 실제 그리기. 레이어 세 개의 path만 바꾸므로 창의 다른 부분은 다시 그리지 않는다.
final class WaveLayerView: NSView {
    /// 덩어리 한 겹: 가로 중심(0~1), 퍼짐 폭, 일렁임 주기 수·속도·시작 위상
    private struct Blob {
        let center: Double; let spread: Double
        let cycles: Double; let speed: Double; let offset: Double
    }
    private let blobs = [
        Blob(center: 0.22, spread: 0.20, cycles: 1.2, speed: 3.0, offset: 0.0),    // 왼쪽: 낮은음
        Blob(center: 0.50, spread: 0.20, cycles: 1.6, speed: -4.2, offset: 1.9),   // 가운데: 중간음
        Blob(center: 0.78, spread: 0.20, cycles: 2.0, speed: 5.4, offset: 3.7),    // 오른쪽: 높은음
    ]
    /// 채움 불투명도. 흐림 번짐 겹을 뺀 만큼 0.5 → 0.7로 올렸다.
    private let fillAlpha: CGFloat = 0.7
    private let levels: AudioLevels
    private var shapes: [CAShapeLayer] = []
    private var link: CADisplayLink?

    var colors: [NSColor] = [] {
        didSet { if colors != oldValue { applyColors() } }
    }
    var playing = false
    /// 디스플레이 링크를 돌릴지(재생 중이고 화면에 보일 때)
    var running = false {
        didSet {
            guard running != oldValue else { return }
            link?.isPaused = !running
            if !running { render() }   // 멈추면 마지막(평평한) 모양으로 한 번 그려 둔다
        }
    }

    init(levels: AudioLevels) {
        self.levels = levels
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        for _ in blobs {
            let s = CAShapeLayer()
            s.compositingFilter = "plusL"    // 빛을 더하듯 겹친다(SwiftUI의 plusLighter)
            s.actions = ["path": NSNull(), "fillColor": NSNull(), "bounds": NSNull(), "position": NSNull()]
            layer?.addSublayer(s)
            shapes.append(s)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 마우스는 아래 SwiftUI(인라인 누르기)로 넘긴다
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate(); link = nil
        guard let window else { return }
        for s in shapes { s.contentsScale = window.backingScaleFactor }
        let l = displayLink(target: self, selector: #selector(tick))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 15, preferred: 15)
        l.isPaused = !running
        l.add(to: .main, forMode: .common)
        link = l
        render()
    }

    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for s in shapes { s.frame = bounds }
        CATransaction.commit()
        render()
    }

    @objc private func tick() { render() }

    private func applyColors() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (i, s) in shapes.enumerated() where i < colors.count {
            s.fillColor = colors[i].withAlphaComponent(fillAlpha).cgColor
        }
        CATransaction.commit()
    }

    private func render() {
        let paths = currentPaths(in: bounds.size, t: waveTime(Date()))
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (i, s) in shapes.enumerated() { s.path = paths[i] }
        CATransaction.commit()
    }

    /// 데모 스냅샷(cacheDisplay)은 레이어를 찍지 못해, 화면이 아닌 곳에 그릴 때만 같은 모양을 직접 그린다.
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current, !ctx.isDrawingToScreen else { return }
        let cg = ctx.cgContext
        cg.setBlendMode(.plusLighter)
        let paths = currentPaths(in: bounds.size, t: waveTime(Date()))
        for (i, p) in paths.enumerated() where i < colors.count {
            cg.addPath(p)
            cg.setFillColor(colors[i].withAlphaComponent(fillAlpha).cgColor)
            cg.fillPath()
        }
    }

    private func currentPaths(in size: CGSize, t: Double) -> [CGPath] {
        let amps = amplitudes(t)
        let mid = size.height / 2, maxA = size.height * 0.46
        return blobs.enumerated().map { i, b in path(b, width: size.width, mid: mid, amp: maxA * CGFloat(amps[i]), t: t) }
    }

    /// 세 겹(낮은음·중간음·높은음)의 세기(0~1). 소리를 받으면 대역 세기, 못 받으면 재생 중일 때만 임의로 움직인다.
    /// 멈추면 거의 평평하게.
    private func amplitudes(_ t: Double) -> [Double] {
        if levels.live {
            let v = levels.values.map(Double.init)
            let bands = [(v[0] + v[1]) / 2, v[2], (v[3] + v[4]) / 2]
            return bands.map { 0.06 + 0.94 * $0 }
        }
        guard playing else { return [0.07, 0.06, 0.05] }
        return (0..<3).map { i in 0.35 + 0.5 * abs(sin(t * (1.3 + Double(i) * 0.7) + Double(i))) }
    }

    /// 자기 구역 가운데가 볼록한 덩어리를 위아래 대칭으로 그린다.
    /// 높이 = 세기 × 가우스 모양(구역 중심) × 양 끝 가늘게(sin^0.6) × 살짝 일렁임(0.8~1.0)
    private func path(_ l: Blob, width: CGFloat, mid: CGFloat, amp: CGFloat, t: Double) -> CGPath {
        let steps = 44
        func h(_ k: Int) -> CGFloat {
            let u = Double(k) / Double(steps)
            let g = exp(-pow((u - l.center) / l.spread, 2))
            let edge = pow(sin(Double.pi * u), 0.6)
            let wobble = 0.9 + 0.1 * sin(2 * Double.pi * l.cycles * u + t * l.speed + l.offset)
            return amp * CGFloat(g * edge * wobble)
        }
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: mid))
        for k in 0...steps { p.addLine(to: CGPoint(x: width * CGFloat(k) / CGFloat(steps), y: mid - h(k))) }
        for k in stride(from: steps, through: 0, by: -1) {
            p.addLine(to: CGPoint(x: width * CGFloat(k) / CGFloat(steps), y: mid + h(k)))
        }
        p.closeSubpath()
        return p
    }
}

/// 볼륨·밝기 막대
/// 한/A 세그먼트 탭(캡슐 바탕 + 원형 선택). 흰 원(고른 쪽)이 좌우로 미끄러지고 글자 색이 함께 바뀐다.
/// 상태(@State) 없이 고른 글자만 보고 그린다. 원의 이동은 글자를 바꾸는 쪽의 애니메이션을 그대로 따른다:
/// 노치가 펼쳐질 때도, 떠 있는 동안 바뀔 때도 컨트롤러의 미끄러짐 곡선(NotchController.inputSlide)으로 움직인다.
/// 뷰는 늘 그려 두고 마지막 글자를 기억하므로, 다시 뜰 때 이전 글자 자리에서 새 글자 자리로 미끄러진다.
/// 칸은 켜 둔 입력 소스의 글자들이다(영/일이면 A | あ). 칸이 없으면(다섯 개 이상, 같은 글자가 겹침)
/// 지금 글자를 흰 원에 넣고 옆에 입력 소스 이름을 쓴다(InputSourceWatcher).
struct InputSegments: View {
    let selected: String
    var options = ["한", "A"]   // 번역 안 함: 입력 소스 글자
    var name = ""
    let segment: CGFloat
    let height: CGFloat
    private let inset: CGFloat = 2

    /// 아직 입력 소스를 받기 전("")에도 같은 뷰를 유지하려고 0(첫 칸)으로 둔다
    private var target: Int? { selected.isEmpty ? 0 : options.firstIndex(of: selected) }
    private var font: Font { .system(size: max(9, height * 0.46), weight: .semibold) }   // 칸 높이에 맞춘 글자 크기(28pt 칸이면 13pt)

    var body: some View {
        if options.isEmpty {
            // 지금 글자(흰 원)와 입력 소스 이름. 폭은 NotchModel.inputBlock과 같다.
            HStack(spacing: height * 0.2) {
                Text(selected)
                    .font(font)
                    .foregroundStyle(Color.black)
                    .frame(width: height - inset * 2, height: height - inset * 2)
                    .background(Circle().fill(Color.white))
                Text(name)
                    .font(font)
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: min(textWidth(name, .systemFont(ofSize: max(9, height * 0.46), weight: .semibold)),
                                      InlineMetrics.inputNameMax), alignment: .leading)
            }
            .padding(.leading, inset)
            .padding(.trailing, height * 0.3 + inset)
            .frame(height: height)
            .background(Capsule().fill(Color.white.opacity(0.14)))
            .drawingGroup()
        } else if let target {
            let idx = target
            ZStack(alignment: .leading) {
                // 바깥은 캡슐, 고른 칸은 원(캡슐 안쪽에 inset만큼 띄운 지름 height - 2·inset)
                Capsule().fill(Color.white.opacity(0.14))
                Circle().fill(Color.white)
                    .frame(width: height - inset * 2, height: height - inset * 2)
                    .offset(x: (segment - (height - inset * 2)) / 2 + CGFloat(idx) * segment)
                HStack(spacing: 0) {
                    ForEach(options.indices, id: \.self) { i in
                        Text(options[i])
                            .font(font)
                            .foregroundStyle(i == idx ? Color.black : Color.white.opacity(0.55))
                            .frame(width: segment, height: height)
                    }
                }
            }
            .frame(width: segment * CGFloat(options.count), height: height)
            // 캡슐·원·글자를 한 장으로 그린다. 따로 두면 노치가 펼쳐지고 접히는 동안 글자와 도형이 서로 다른 자리에서
            // 출발해 따로 움직였다. 한 장으로 묶으면 안쪽 배치는 고정되고(원 이동만 안에서 그려진다) 전체가 하나로 움직인다.
            .drawingGroup()
        } else {
            Text(selected)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: height, height: height)
        }
    }
}

struct LevelBar: View {
    let level: CGFloat
    var color: Color = .white
    /// 음소거처럼 값은 그대로 두고 꺼진 상태를 보일 때 채움을 흐리게 한다
    var dimmed = false

    var body: some View {
        // 재생바처럼 채운 부분(색)과 남은 부분(회색)을 틈을 두고 떨어진 캡슐 두 개로 그린다: <---> <----->
        // 두 캡슐 모두 막대 높이(동그라미)보다 좁아지지 않는다.
        // 최소(0)면 회색 캡슐 하나, 최대(1)면 색 캡슐 하나만 꽉 차게 남는다(틈도 없앤다).
        GeometryReader { g in
            let h = g.size.height, gap: CGFloat = 3
            let atMin = level <= 0, atMax = level >= 1
            let avail = max(g.size.width - gap, h * 2)
            let mid = h + max(0, min(1, level)) * (avail - h * 2)
            let filled: CGFloat = atMin ? 0 : (atMax ? g.size.width : mid)
            let rest: CGFloat = atMax ? 0 : (atMin ? g.size.width : avail - mid)
            HStack(spacing: atMin || atMax ? 0 : gap) {
                Capsule().fill(color)
                    .frame(width: filled)
                    .opacity(dimmed ? 0.3 : 1)
                Capsule().fill(Color.white.opacity(0.2))
                    .frame(width: rest)
            }
        }
        .frame(height: 5)
    }
}

/// 막대 채움 폭. 채움이 막대 높이보다 좁아지면 캡슐이 아니라 찌그러진 모양이 되므로,
/// 최소 폭을 막대 높이(동그라미)로 두고 나머지 길이를 비율만큼 늘린다.
func capsuleFill(_ fraction: CGFloat, width: CGFloat, height: CGFloat) -> CGFloat {
    let f = max(0, min(1, fraction))
    return height + f * max(0, width - height)
}

/// 앨범 커버의 대표 색조. 24×24로 줄인 뒤, 색상(hue)을 15도 단위 24칸으로 나눠 채도×밝기²만큼 무게를 실어 합하고,
/// 가장 무거운 칸(이웃 칸과 함께 본 값)을 고른다. 그 칸 근처(±20도) 픽셀들로만 색상·채도·밝기를 평균한다.
/// 여러 색을 통째로 평균하면 커버에 없는 색이 나와서(예: 남색 + 초록 → 청록) 가장 많이 쓰인 색을 고르는 방식이다.
/// 밝기를 제곱으로 반영하는 건, 눈에는 검정으로 보이는 아주 어두운 색(예: 짙은 청회색 옷)이 채도만 높다고 대표색이 되지
/// 않게 하려는 것이다. 고른 색이 그래도 어둡거나 흐리면 무채색(흰색)으로 처리한다.
/// 커버의 실제 느낌을 살리려고 밝기는 그대로 두되, 검은 배경에서 보이도록 최소 0.55까지만 올린다.
/// 무채색 커버이거나 커버가 없으면 흰색.
func artworkTint(_ image: NSImage?) -> Color {
    guard let image else { return .white }
    let side = 24
    var rect = NSRect(origin: .zero, size: image.size)
    guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil),
          let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let data = ctx.data else { return .white }
    ctx.interpolationQuality = .medium
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
    let px = data.bindMemory(to: UInt8.self, capacity: side * side * 4)

    var pixels: [(h: Double, s: Double, v: Double, w: Double)] = []
    var bins = [Double](repeating: 0, count: 24)
    for i in 0..<(side * side) {
        let c = NSColor(srgbRed: CGFloat(px[i * 4]) / 255, green: CGFloat(px[i * 4 + 1]) / 255,
                        blue: CGFloat(px[i * 4 + 2]) / 255, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        let w = Double(s * v * v)   // 선명하고 밝은 색일수록 크게(어두운 색은 작게)
        pixels.append((Double(h), Double(s), Double(v), w))
        bins[Int(h * 24) % 24] += w
    }
    let total = bins.reduce(0, +)
    guard total > 6 else { return .white }   // 선명한 픽셀이 거의 없으면 무채색으로 본다
    // 이웃 칸과 함께 본 무게가 가장 큰 칸
    let smoothed: [Double] = (0..<24).map { i in
        let left = bins[(i + 23) % 24], right = bins[(i + 1) % 24]
        return left + bins[i] + right
    }
    let best = smoothed.indices.max { smoothed[$0] < smoothed[$1] } ?? 0
    let center = (Double(best) + 0.5) / 24
    var hx = 0.0, hy = 0.0, wSum = 0.0, sSum = 0.0, vSum = 0.0
    for p in pixels {
        var d = abs(p.h - center)
        d = min(d, 1 - d)
        guard d <= 20.0 / 360 else { continue }
        hx += cos(p.h * 2 * .pi) * p.w
        hy += sin(p.h * 2 * .pi) * p.w
        wSum += p.w
        sSum += p.s * p.w
        vSum += p.v * p.w
    }
    guard wSum > 0 else { return .white }
    // 고른 색이 어둡거나(눈에는 검정으로 보임) 흐리면 무채색으로 본다. 면적이 작아도 선명하고 밝은 색(예: 어두운
    // 커버 위의 빨간 글씨)은 그 색을 쓴다. 실측: 회색·검정 옷 커버는 청회색 밝기 0.27 → 무채색,
    // 어두운 초록 바탕에 빨간 글씨 커버는 빨강 밝기 0.49·채도 0.71 → 빨강.
    let avgS = sSum / wSum, avgV = vSum / wSum
    guard avgV >= 0.35, avgS >= 0.25 else { return .white }
    var hue = atan2(hy, hx) / (2 * .pi)
    if hue < 0 { hue += 1 }
    let sat = min(0.85, avgS * 1.05)
    let bri = max(0.55, avgV)
    return Color(hue: hue, saturation: sat, brightness: bri)
}

/// 2배 화면 기준으로 픽셀 경계(0.5pt)에 맞춘다.
func pixelRound(_ v: CGFloat, scale: CGFloat = 2) -> CGFloat { (v * scale).rounded() / scale }

/// 한 줄 글자의 폭. 올림한 뒤 1pt를 더해 반올림 오차로 "…"가 붙지 않게 한다(폭 계산과 배치가 같은 값을 쓴다).
func textWidth(_ s: String, _ font: NSFont) -> CGFloat {
    ceil((s as NSString).size(withAttributes: [.font: font]).width) + 1
}

/// 폭 안에서 줄을 바꿔 그린 글자의 높이
func textHeight(_ s: String, _ font: NSFont, width: CGFloat) -> CGFloat {
    let p = NSMutableParagraphStyle()
    p.lineBreakStrategy = .standard   // SwiftUI Text와 같은 줄 바꿈(한글은 낱말 단위)
    return ceil((s as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin],
                                             attributes: [.font: font, .paragraphStyle: p]).height)
}

func timeText(_ s: Double) -> String {
    guard s.isFinite, s >= 0 else { return "0:00" }
    let t = Int(s)
    return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
}

func agoText(_ d: Date) -> String {
    let s = Int(Date().timeIntervalSince(d))
    if s < 60 { return String(localized: "방금") }
    if s < 3600 { return String(localized: "\(s / 60)분 전") }
    if s < 86400 { return String(localized: "\(s / 3600)시간 전") }
    return String(localized: "\(s / 86400)일 전")
}
