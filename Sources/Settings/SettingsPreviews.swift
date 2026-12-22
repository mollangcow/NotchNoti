// SettingsPreviews.swift: 설정 창의 움직이는 미리보기(알림, 음악, 시스템 OSD, 이모지). 2026-12-07 사용자 요청.
//
// 맥북 화면 윗부분(베젤, 바탕화면, 메뉴 막대)에 노치가 붙은 모습으로 보인다(2026-12-07 사용자 요청: 아일랜드 대신 노치 디자인, 베젤).
// 크기는 실제 노치 화면(노치 220×38pt, 인라인 칸, 대시보드 480pt)을 k배로 줄인 값이다. 곡선은 노치와 같은 ease-out(inlineAnim).
// 몇 초마다 다음 장면으로 넘어가며 반복 재생한다(누르는 상호작용은 없다).

import SwiftUI

/// 미리보기 비율: 실제 노치 화면(pt)을 이만큼 줄여 그린다(설정 창 폭에 맞게).
/// scaleEffect로 줄이지 않고 값마다 곱한다(파형은 AppKit 뷰라 scaleEffect로는 줄지 않는다).
private let k: CGFloat = 0.75

/// 노치 미리보기 치수(실제 값 × k). 실제 값은 NotchModel(hasNotch)과 FormStyle.notch와 같다.
private enum NP {
    /// 보이는 화면 폭(베젤 안쪽)과 베젤 두께
    static let screenW: CGFloat = 600 * k
    static let bezel: CGFloat = 10 * k
    /// 실제 노치(내장 화면: 220×38)
    static let notchW: CGFloat = 220 * k
    static let notchH: CGFloat = 38 * k
    /// 인라인 칸(커버, 아이콘, 파형) 크기와 바깥 여백, 칸 사이 간격, 글자 크기
    static let art: CGFloat = 28 * k
    static let margin: CGFloat = 10 * k
    static let gap: CGFloat = 8 * k
    static let text: CGFloat = 12 * k
    static let icon: CGFloat = 13 * k
    /// 모서리: 인라인(아래 14, 귀 8), 접힘(아래 10, 귀 6), 대시보드(아래 32, 귀 10, 안쪽 여백 18)
    static let inlineRadius: CGFloat = 14 * k, inlineEar: CGFloat = 8 * k
    static let idleRadius: CGFloat = 10 * k, idleEar: CGFloat = 6 * k
    static let dashW: CGFloat = 480 * k, dashRadius: CGFloat = 32 * k, dashEar: CGFloat = 10 * k, dashPad: CGFloat = 18 * k
    /// 커버 모서리: 노치 아래 모서리와 동심원(반지름 − 여백)
    static var artCorner: CGFloat { inlineRadius - margin }
    /// 양쪽 칸 폭: 음악(커버 한 칸), 곡 정보와 볼륨·밝기(대시보드 폭), 입력 소스(한/A 두 칸)
    static let musicWing: CGFloat = (10 + 28 + 8) * k
    static let wideWing: CGFloat = (480 - 220) / 2 * k
    static let inputWing: CGFloat = (10 + 28 * 2 + 8) * k
}

// MARK: - 화면과 노치

/// 맥북 화면 윗부분: 베젤(검은 테두리와 알루미늄 가장자리), 바탕화면, 메뉴 막대.
/// content는 화면 윗변 가운데에 붙는다. 아래쪽은 흐려지며 끝나 화면 일부를 잘라 보인 것처럼 보인다.
private struct Bezel<Content: View>: View {
    /// 보이는 화면 높이(메뉴 막대 포함)
    let height: CGFloat
    /// 메뉴 막대 높이(노치 화면은 노치 높이, 외장 모니터는 더 낮다)
    var barHeight: CGFloat = NP.notchH
    @ViewBuilder let content: Content

    var body: some View {
        let outer = UnevenRoundedRectangle(topLeadingRadius: 22 * k, topTrailingRadius: 22 * k, style: .continuous)
        let h = height + NP.bezel
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.30, green: 0.36, blue: 0.74), Color(red: 0.58, green: 0.42, blue: 0.74),
                                    Color(red: 0.93, green: 0.58, blue: 0.55)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            menuBar
            content
        }
        .frame(width: NP.screenW, height: height, alignment: .top)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 12 * k, topTrailingRadius: 12 * k, style: .continuous))
        .padding([.top, .horizontal], NP.bezel)
        .frame(height: h, alignment: .top)
        .background(outer.fill(Color(white: 0.06)))
        .overlay(outer.strokeBorder(Color(white: 0.62), lineWidth: 1))
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: max(0, 1 - 18 / h)),
                                     .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
    }

    private var menuBar: some View {
        HStack(spacing: 10 * k) {
            Image(systemName: "apple.logo")
            Spacer()
            Image(systemName: "wifi")
            Text(Date.now, format: .dateTime.hour().minute())
        }
        .font(.system(size: 13 * k, weight: .medium))
        .foregroundStyle(Color.white)
        .padding(.horizontal, 16 * k)
        .frame(height: barHeight)
        .background(Color.white.opacity(0.14))
    }
}

/// 노치 모양(위쪽 오목한 귀, 아래 둥근 모서리). width는 귀를 뺀 안쪽 폭, height가 없으면 내용 높이를 따른다.
/// 내용은 위에 붙인다(펼치는 중에 큰 내용이 위에서 아래로 드러나게).
private struct Notch<Content: View>: View {
    let width: CGFloat
    var height: CGFloat?
    let radius: CGFloat
    let ear: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        let shape = NotchShape(top: ear, bottom: radius)
        content
            .frame(width: width, alignment: .top)
            .frame(height: height, alignment: .top)
            .padding(.horizontal, NotchShape.earWidth(ear))
            .background(shape.fill(Color.black))
            .clipShape(shape)
    }
}

/// 인라인 노치: 실제 노치 양옆으로 wing만큼 늘어난 칸에 왼쪽, 오른쪽 내용을 둔다(가운데는 카메라 자리라 비운다).
/// wing이 0이면 접힌 노치다. 각 칸은 폭 밖을 잘라, 늘어나는 동안 내용이 노치 가운데로 넘어가 보이지 않게 한다.
private struct Inline<L: View, R: View>: View {
    let wing: CGFloat
    @ViewBuilder let left: L
    @ViewBuilder let right: R

    var body: some View {
        let open = wing > 0
        Notch(width: NP.notchW + wing * 2, height: NP.notchH,
              radius: open ? NP.inlineRadius : NP.idleRadius, ear: open ? NP.inlineEar : NP.idleEar) {
            HStack(spacing: 0) {
                left.frame(width: wing, height: NP.art, alignment: .leading).clipped()
                Color.clear.frame(width: NP.notchW, height: NP.art)
                right.frame(width: wing, height: NP.art, alignment: .trailing).clipped()
            }
        }
    }
}

/// 미리보기 무대: 가운데에 놓고, 필요하면 아래에 작은 설명. 미리보기는 저절로 반복 재생만 한다
/// (2026-12-07 상우님: 누르면 값이 바뀌는 등의 상호작용은 필요 없음).
private struct Stage<Content: View>: View {
    var caption: String? = nil
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 6) {
            content.frame(maxWidth: .infinity)
            if let caption { Text(caption).font(.caption2).foregroundStyle(.tertiary) }
        }
        .padding(.vertical, 4)
    }
}

/// 장면을 차례로 넘기는 시계. delays[i]초 동안 장면 i를 보인 뒤 다음 장면으로 넘어간다.
private struct SceneClock: ViewModifier {
    @Binding var scene: Int
    let count: Int
    let delays: [Double]
    /// 바뀌면 처음부터 다시 센다(설정 바뀜)
    let restart: Int
    func body(content: Content) -> some View {
        content.task(id: restart) {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(delays[min(scene, delays.count - 1)]))
                if Task.isCancelled { break }
                withAnimation(inlineAnim) { scene = (scene + 1) % count }
            }
        }
    }
}

/// 앱 아이콘을 노치 칸 크기로(아이콘 그림의 빈 테두리를 잘라 칸을 꽉 채운다)
private func appArt(_ image: NSImage) -> some View {
    Image(nsImage: image)
        .resizable()
        .frame(width: NP.art * 1.24, height: NP.art * 1.24)
        .frame(width: NP.art, height: NP.art)
        .clipShape(RoundedRectangle(cornerRadius: NP.art * 0.23, style: .continuous))
}

// MARK: - 알림

/// 알림 미리보기: 같은 알림이 미리보기(노치 인라인)와 알림 센터(펼친 노치 안 카드)에 어떻게 보이는지 위아래로 보인다.
/// 몇 초마다 새 알림이 와서 두 곳이 함께 바뀌고, 알림 센터 카드에는 쌓인 알림 층이 생긴다.
/// 보낸 사람, 메시지, 비공개 적용 범위 설정을 그대로 따른다(NotiPrivacy와 같은 규칙: 미리보기는 늘 가리고,
/// 알림 센터는 범위가 "미리보기와 알림 센터"일 때만 가린다). 인라인 폭은 실제와 같이 두 규격(NotiSize) 중 맞는 것.
struct NotiPreview: View {
    let app: PreviewApp
    let sender: SenderMode
    let message: MessageMode
    let scope: MaskScope
    /// 지금까지 온 알림 수 - 1(보이는 알림은 samples[index % 개수])
    @State private var index = 0
    @State private var restart = 0

    private var samples: [(name: String, text: String)] {
        switch app {
        case .kakao, .other:   // 그 밖의 앱은 메시지 앱을 예로 든다
            return [(String(localized: "홍길동"), String(localized: "내일 봐요")), (String(localized: "김민지"), String(localized: "사진 보냈어요")), (String(localized: "이준호"), String(localized: "좋아요!"))]
        case .discord:
            return [(String(localized: "친구 (#일반)"), String(localized: "안녕")), (String(localized: "동료 (#공지)"), String(localized: "회의 10분 뒤")), (String(localized: "친구 (#일반)"), String(localized: "곧 들어갈게"))]
        }
    }
    private var bundleID: String {
        switch app {
        case .kakao: return "com.kakao.KakaoTalkMac"
        case .discord: return "com.hnc.Discord"
        case .other: return "com.apple.MobileSMS"
        }
    }
    private var appName: String {
        switch app {
        case .kakao: return String(localized: "카카오톡")
        case .discord: return "Discord"
        case .other: return NotiSources.displayName(bundleID)
        }
    }
    private var icon: NSImage { appIcon(bundleID) }
    private var masking: Bool { sender == .hidden || message == .hide }
    private var dashMasked: Bool { masking && scope == .all }

    var body: some View {
        let sample = samples[index % samples.count]
        Stage {
            VStack(spacing: 12) {
                place(String(localized: "미리보기"), masked: masking) {
                    Bezel(height: NP.notchH + 22 * k) { inline(sample) }
                }
                place(String(localized: "알림 센터"), masked: dashMasked) {
                    Bezel(height: 196 * k) { dashboard(sample) }
                }
            }
        }
        .task(id: restart) {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.8))
                if Task.isCancelled { break }
                arrive()
            }
        }
        .animation(inlineAnim, value: sender)
        .animation(inlineAnim, value: message)
        .animation(inlineAnim, value: scope)
    }

    private func arrive() { withAnimation(inlineAnim) { index += 1 } }

    /// 한 곳(미리보기, 알림 센터)의 이름표와 그 모습. 가리는 곳에는 자물쇠와 "비공개"를 붙인다.
    private func place<C: View>(_ title: String, masked: Bool, @ViewBuilder _ content: () -> C) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 4) {
                Text(title)
                if masked {
                    Label("비공개", systemImage: "lock.fill").labelStyle(.titleAndIcon)
                        .foregroundStyle(.orange)
                        .transition(.opacity)
                }
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            content()
        }
    }

    /// 인라인 칸 폭: 실제와 같은 계산(왼쪽: 여백 + 아이콘 + 간격 + 보낸 사람 + 간격, 오른쪽: 간격 + 본문 + 여백)으로 고른 규격
    private func wing(name: String?, text: String) -> CGFloat {
        let left = 10 + 28 + 8 + (name.map { textWidth($0, .systemFont(ofSize: 12, weight: .semibold)) } ?? 0) + 8
        let right = 8 + textWidth(text, .systemFont(ofSize: 12)) + 10
        return NotiSize.fit(max(left, right), by: { $0.notchWing }).notchWing * k
    }

    /// 미리보기: 노치 인라인(왼쪽 아이콘과 보낸 사람, 오른쪽 본문)
    private func inline(_ sample: (name: String, text: String)) -> some View {
        let name = sender == .full ? sample.name : nil
        let text = message == .show ? sample.text : String(localized: "새로운 메시지")
        return Inline(wing: wing(name: name, text: text)) {
            HStack(spacing: NP.gap) {
                appArt(icon)
                if let name {
                    Text(name).font(.system(size: NP.text, weight: .semibold)).lineLimit(1)
                        .id(index).transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 4)), removal: .opacity))
                }
            }
            .foregroundStyle(Color.white)
            .padding(.leading, NP.margin)
        } right: {
            Text(text).font(.system(size: NP.text)).foregroundStyle(Color.white.opacity(0.85)).lineLimit(1)
                .padding(.trailing, NP.margin)
                .id(index).transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 4)), removal: .opacity))
        }
    }

    /// 알림 센터: 펼친 노치(대시보드) 안의 앱 카드. 실제 NotificationGroupCard를 k배로 줄인 모양.
    /// 노치 아래 모서리 32 = 카드 14 + 여백 18(동심원).
    private func dashboard(_ sample: (name: String, text: String)) -> some View {
        let title = dashMasked && sender == .hidden ? appName : sample.name
        let text = dashMasked && message == .hide ? String(localized: "새로운 메시지") : sample.text
        let stacked = index > 0
        return Notch(width: NP.dashW, radius: NP.dashRadius, ear: NP.dashEar) {
            VStack(alignment: .leading, spacing: 0) {
                // 위쪽 줄(노치 높이): 왼쪽 날짜
                Text(NotchView.dateFormatter.string(from: Date()))
                    .font(.system(size: 13 * k, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.75))
                    .frame(height: NP.art)
                    .padding(.leading, NP.dashPad)
                    .frame(height: NP.notchH, alignment: .top)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6 * k) {
                        Image(nsImage: icon).resizable().frame(width: 16 * k, height: 16 * k)
                        Text(appName).font(.system(size: 12 * k, weight: .semibold)).foregroundStyle(Color.white.opacity(0.7))
                        Spacer()
                        if stacked {
                            Image(systemName: "chevron.down").font(.system(size: 11 * k, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.5))
                        }
                    }
                    .padding(.horizontal, 12 * k)
                    .padding(.top, 10 * k)
                    .padding(.bottom, 2 * k)
                    HStack(alignment: .top, spacing: 12 * k) {
                        ZStack {
                            Circle().fill(Color(white: 0.28))
                            Image(systemName: "person.fill").font(.system(size: 15 * k)).foregroundStyle(Color.white.opacity(0.7))
                        }
                        .frame(width: 34 * k, height: 34 * k)
                        VStack(alignment: .leading, spacing: 3 * k) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(title).font(.system(size: 14 * k, weight: .semibold)).lineLimit(1)
                                Spacer(minLength: 6 * k)
                                Text("지금").font(.system(size: 11 * k)).foregroundStyle(Color.white.opacity(0.45))
                            }
                            Text(text).font(.system(size: 13 * k)).foregroundStyle(Color.white.opacity(0.8)).lineLimit(1)
                        }
                    }
                    .foregroundStyle(Color.white)
                    .padding(12 * k)
                    .id(index)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: -6 * k)), removal: .opacity))
                }
                .background(RoundedRectangle(cornerRadius: 14 * k, style: .continuous).fill(Color(white: 0.12)))
                // 알림이 더 쌓이면 카드 아래로 겹친 얇은 층이 보인다
                .background(alignment: .bottom) {
                    if stacked {
                        RoundedRectangle(cornerRadius: 12 * k, style: .continuous)
                            .fill(Color(white: 0.07))
                            .frame(height: 20 * k)
                            .padding(.horizontal, 10 * k)
                            .offset(y: 7 * k)
                            .transition(.opacity)
                    }
                }
                .padding(.top, 8 * k)
                .padding(.horizontal, NP.dashPad)
                .padding(.bottom, NP.dashPad + 7 * k)
            }
        }
    }
}

// MARK: - 음악

/// 음악 미리보기: 커버와 파형이 뜬 음악 인라인 → 곡이 바뀌어 칸이 넓어지며 제목과 가수 → 다시 좁아짐.
/// 파형 모양 설정을 그대로 쓴다.
struct WavePreview: View {
    let style: String
    private let levels = AudioLevels()
    @State private var scene = 0
    @State private var restart = 0
    /// 지금 곡(곡 정보가 뜰 때마다 바뀐다)
    @State private var track = 0
    private let titles = [(String(localized: "밤편지"), String(localized: "아이유")), (String(localized: "다음 곡 제목"), String(localized: "다른 가수"))]
    private let covers = [Color(red: 0.93, green: 0.27, blue: 0.36), Color(red: 0.2, green: 0.5, blue: 0.95)]

    var body: some View {
        let info = scene == 1
        let tint = covers[track]
        let (title, artist) = titles[track]
        Stage {
            Bezel(height: NP.notchH + 22 * k) {
                Inline(wing: info ? NP.wideWing : NP.musicWing) {
                    HStack(spacing: NP.gap) {
                        ZStack {
                            tint
                            Image(systemName: "music.note").font(.system(size: 12 * k, weight: .bold)).foregroundStyle(Color.white)
                        }
                        .frame(width: NP.art, height: NP.art)
                        .clipShape(RoundedRectangle(cornerRadius: NP.artCorner, style: .continuous))
                        Text(title).font(.system(size: NP.text, weight: .semibold)).foregroundStyle(Color.white).lineLimit(1)
                            .contentTransition(.identity)
                            .opacity(info ? 1 : 0)
                            // 접힐 때는 칸이 줄며 글자가 잘려 나가므로 먼저 빠르게 사라진다
                            .animation(info ? .easeOut(duration: 0.3).delay(0.1) : .easeOut(duration: 0.12), value: info)
                    }
                    .padding(.leading, NP.margin)
                } right: {
                    HStack(spacing: NP.gap) {
                        Text(artist).font(.system(size: NP.text)).foregroundStyle(Color.white.opacity(0.7)).lineLimit(1)
                            .contentTransition(.identity)
                            .opacity(info ? 1 : 0)
                            .animation(info ? .easeOut(duration: 0.3).delay(0.1) : .easeOut(duration: 0.12), value: info)
                        Group {
                            if style == "bars" {
                                MusicBars(playing: true, levels: levels, tint: tint, box: NP.art)
                            } else {
                                SiriWave(playing: true, levels: levels, tint: tint, box: NP.art)
                            }
                        }
                        .frame(width: NP.art, height: NP.art)
                    }
                    .padding(.trailing, NP.margin)
                }
            }
        }
        .modifier(SceneClock(scene: Binding(get: { scene }, set: { new in
            if new == 1 { track = (track + 1) % titles.count }   // 곡 정보가 뜰 때 새 곡으로 바뀐다
            scene = new
        }), count: 2, delays: [2.2, 2.4], restart: restart))
    }


}

// MARK: - 시스템 OSD

/// 시스템 OSD 미리보기 하나(볼륨, 밝기, 입력 소스, 집중 모드 각각). 설정의 켜기 항목마다 따로 둔다.
/// 노치 왼쪽 칸에 아이콘, 오른쪽 칸에 값. 값이 몇 초마다 바뀌었다 돌아온다. 꺼 둔 표시는 흐리게 보인다.
struct OSDPreview: View {
    enum Kind { case volume, brightness, input, focus }
    let kind: Kind
    let on: Bool
    @State private var step = 0
    @State private var restart = 0
    private let change = Animation.timingCurve(0.33, 1, 0.68, 1, duration: 0.35)

    var body: some View {
        Stage {
            Bezel(height: NP.notchH + 22 * k) {
                Inline(wing: wing) {
                    left.frame(width: NP.art, height: NP.art).padding(.leading, NP.margin)
                } right: {
                    right
                }
            }
        }
        .opacity(on ? 1 : 0.4)
        .task(id: restart) {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.4))
                if Task.isCancelled { break }
                flip()
            }
        }
    }

    private func flip() { withAnimation(change) { step = 1 - step } }

    private var wing: CGFloat {
        switch kind {
        case .volume, .brightness: return NP.wideWing
        case .input: return NP.inputWing
        case .focus: return NP.musicWing
        }
    }

    @ViewBuilder
    private var left: some View {
        switch kind {
        case .volume:
            Image(systemName: "speaker.wave.3.fill", variableValue: step == 0 ? 0.35 : 0.8)
                .symbolVariableValueMode(.draw)
                .font(.system(size: NP.icon, weight: .semibold)).foregroundStyle(Color.white)
        case .brightness:
            Image(systemName: step == 0 ? "sun.min.fill" : "sun.max.fill")
                .contentTransition(.symbolEffect(.replace))
                .font(.system(size: NP.icon, weight: .semibold)).foregroundStyle(Color.white)
        case .input:
            Image(systemName: "globe").font(.system(size: NP.icon, weight: .semibold)).foregroundStyle(Color.white)
        case .focus:
            Image(systemName: "moon.fill").font(.system(size: NP.icon, weight: .semibold))
                .foregroundStyle(step == 1 ? Color(red: 0.369, green: 0.361, blue: 0.902) : Color.white.opacity(0.45))
        }
    }

    @ViewBuilder
    private var right: some View {
        switch kind {
        case .volume, .brightness:
            let vol = kind == .volume
            LevelBar(level: vol ? (step == 0 ? 0.35 : 0.8) : (step == 0 ? 0.4 : 0.85),
                     color: vol ? Color(red: 0.392, green: 0.824, blue: 1) : Color(red: 1, green: 0.839, blue: 0.039))
                .frame(width: 102 * k)
                .padding(.trailing, 20 * k)
        case .input:
            InputSegments(selected: step == 0 ? "한" : "A", segment: NP.art, height: NP.art)   // 번역 안 함: 입력 소스 글자
                .padding(.trailing, NP.margin)
        case .focus:
            Text(step == 1 ? "켬" : "끔").font(.system(size: 13 * k, weight: .semibold))
                .foregroundStyle(Color.white.opacity(step == 1 ? 1 : 0.6))
                .contentTransition(.opacity)
                .frame(width: NP.art, height: NP.art)
                .padding(.trailing, NP.margin)
        }
    }
}

// MARK: - 이모지

/// 이모지 패널 미리보기: 화면 아래 입력창에 글을 쓰다 fn 키를 누르면 → 노치가 이모지 패널로 펼쳐지고
/// → 이모지 위를 지나며 위쪽 줄에 이름이 뜨고 → 하나를 고르면 패널이 접히며 입력창에 들어간다.
/// 패널은 실제 EmojiPickerView(검색, 분류 탭, 12칸 이모지)를 k배로 줄이고 3줄만 보인다.
struct EmojiPreview: View {
    let on: Bool
    /// 처음 여는 탭(설정): 그 탭을 고른 모습과 그 탭의 이모지로 보인다. 최근 사용이 비어 있으면 첫 분류 이모지로 채운다.
    var firstTab = "people"
    @State private var open = false
    @State private var pressed = false
    @State private var hover: Int?
    @State private var picked: String?
    @State private var restart = 0

    private let columns = 12, rows = 3
    private let cell: CGFloat = 36 * k
    /// 지나가는 칸 차례(마지막 칸을 고른다)
    private let path = [1, 2, 14, 15]
    /// 펼친 패널 높이: 위쪽 줄(노치 높이) + 8 + 검색 28 + 10 + 탭 28 + 10 + 칸 3줄 + 14
    private var panelH: CGFloat { NP.notchH + (8 + 28 + 10 + 28 + 10 + 14) * k + cell * CGFloat(rows) }
    /// 첫 분류의 앞쪽 이모지. 🫡는 macOS 27.0.1의 Apple Color Emoji 글꼴 그림 자체가 오른쪽(얼굴)이 잘려 있어
    /// (CoreText로 160pt에 그려도 잘림) 미리보기에서는 뺀다.
    private var grid: [String] {
        let list = firstTab == "recents" ? EmojiData.recents : (EmojiData.categories.first { $0.id == firstTab }?.emojis ?? [])
        let source = list.isEmpty ? (EmojiData.categories.first?.emojis ?? []) : list
        return Array(source.filter { $0 != "🫡" }.prefix(columns * rows))
    }
    /// 고른 탭의 자리(0: 최근 사용, 1부터 분류)
    private var tabIndex: Int {
        firstTab == "recents" ? 0 : (EmojiData.categories.firstIndex { $0.id == firstTab }.map { $0 + 1 } ?? 1)
    }
    private var tabs: [String] { ["clock"] + EmojiData.categories.map(\.symbol) }

    var body: some View {
        Stage {
            VStack(spacing: 10) {
                Bezel(height: panelH + 18 * k) {
                    // 아래쪽에 글을 쓰는 입력창(펼친 패널이 그 위를 덮는다), 위에 노치
                    ZStack(alignment: .top) {
                        field.frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 12 * k)
                        Notch(width: open ? NP.dashW : NP.notchW, height: open ? panelH : NP.notchH,
                              radius: open ? NP.dashRadius : NP.idleRadius, ear: open ? NP.dashEar : NP.idleEar) {
                            panel.frame(width: NP.dashW, height: panelH, alignment: .top)
                                .opacity(open ? 1 : 0)
                                .animation(open ? .easeOut(duration: 0.25).delay(0.1) : .easeOut(duration: 0.1), value: open)
                        }
                    }
                }
                fnKey
            }
        }
        .opacity(on ? 1 : 0.4)
        .task(id: restart) { await play() }
    }

    /// 한 바퀴: 1초 쉬고 fn 누름 → 펼침 → 칸 위를 지나감 → 고르고 접힘 → 2초 뒤 입력창을 비우고 다시
    private func play() async {
        func wait(_ s: Double) async -> Bool {
            try? await Task.sleep(for: .seconds(s))
            return !Task.isCancelled
        }
        withAnimation(inlineAnim) { open = false; hover = nil; picked = nil }
        while !Task.isCancelled {
            guard await wait(0.9) else { return }
            withAnimation(.easeOut(duration: 0.1)) { pressed = true }
            guard await wait(0.18) else { return }
            withAnimation(.easeOut(duration: 0.15)) { pressed = false }
            withAnimation(inlineAnim) { open = true }
            guard await wait(0.55) else { return }
            for i in path {
                withAnimation(.easeOut(duration: 0.12)) { hover = i }
                guard await wait(0.38) else { return }
            }
            withAnimation(inlineAnim) { open = false; picked = grid.indices.contains(path.last!) ? grid[path.last!] : nil }
            hover = nil
            guard await wait(2.2) else { return }
            withAnimation(.easeOut(duration: 0.2)) { picked = nil }
        }
    }

    /// 화면 아래쪽의 메시지 입력창
    private var field: some View {
        HStack(spacing: 1) {
            Text("점심 먹자 ").font(.system(size: 13 * k))
            if let picked {
                Text(picked).font(.system(size: 14 * k)).transition(.scale(scale: 0.5).combined(with: .opacity))
            }
            Rectangle().fill(Color.accentColor).frame(width: 1.2, height: 15 * k)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.black.opacity(0.85))
        .padding(.horizontal, 10 * k)
        .frame(width: 240 * k, height: 30 * k)
        .background(RoundedRectangle(cornerRadius: 8 * k, style: .continuous).fill(Color.white.opacity(0.92)))
        .shadow(color: .black.opacity(0.15), radius: 4 * k, y: 2 * k)
    }

    /// 화면 아래 키보드의 fn 키(누를 때 눌린 모습)
    private var fnKey: some View {
        HStack(spacing: 3) {
            Image(systemName: "globe").font(.system(size: 8, weight: .semibold))
            Text("fn").font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(pressed ? Color.white : Color.primary.opacity(0.7))
        .frame(width: 36, height: 26)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(pressed ? Color.accentColor : Color.primary.opacity(0.08)))
        .scaleEffect(pressed ? 0.92 : 1)
    }

    /// 펼친 이모지 패널: 위쪽 줄(노치 왼쪽)에 이름, 검색, 분류 탭(첫 분류 선택), 이모지 칸
    private var panel: some View {
        let name = hover.flatMap { grid.indices.contains($0) ? EmojiData.name(grid[$0]) : nil }
        return VStack(alignment: .leading, spacing: 0) {
            // 실제처럼 이름은 노치(카메라) 왼쪽 자리에만 쓴다
            Text(name ?? String(localized: "이모지"))
                .font(.system(size: 13 * k, weight: .semibold))
                .foregroundStyle(Color.white.opacity(name == nil ? 0.6 : 0.9))
                .lineLimit(1)
                .contentTransition(.identity)   // 이름이 바뀔 때 앞뒤 이름이 겹쳐 보이지 않게 바로 바꾼다
                .frame(width: (NP.dashW - NP.notchW) / 2 - NP.dashPad - 8 * k, height: NP.art, alignment: .leading)
                .padding(.leading, NP.dashPad)
                .frame(height: NP.notchH, alignment: .top)
            VStack(spacing: 10 * k) {
                HStack(spacing: 6 * k) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12 * k, weight: .semibold))
                    Text("검색").font(.system(size: 13 * k))
                    Spacer()
                }
                .foregroundStyle(Color.white.opacity(0.45))
                .padding(.horizontal, 10 * k)
                .frame(height: 28 * k)
                .background(Capsule().fill(Color.white.opacity(0.1)))
                HStack(spacing: 2 * k) {
                    ForEach(Array(tabs.enumerated()), id: \.offset) { i, sym in
                        Image(systemName: sym)
                            .font(.system(size: 13 * k, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(i == tabIndex ? 1 : 0.45))
                            .frame(width: 44 * k, height: 28 * k)
                            .background { if i == tabIndex { Capsule().fill(Color.white.opacity(0.16)) } }
                    }
                }
                .frame(maxWidth: .infinity)
                VStack(spacing: 0) {
                    ForEach(0..<rows, id: \.self) { r in
                        HStack(spacing: 0) {
                            ForEach(0..<columns, id: \.self) { c in
                                let i = r * columns + c
                                Text(grid.indices.contains(i) ? grid[i] : "")
                                    .font(.system(size: 22 * k))
                                    .frame(width: cell, height: cell)
                                    .background(RoundedRectangle(cornerRadius: 8 * k, style: .continuous)
                                        .fill(Color.white.opacity(hover == i ? 0.16 : 0)))
                            }
                        }
                    }
                }
            }
            .padding(.top, 8 * k)
            .padding(.horizontal, NP.dashPad)
        }
    }
}

// MARK: - 디스플레이: 알림 센터 열기

/// 알림 센터 여는 방법 미리보기: 마우스 커서가 노치로 올라간다.
/// 마우스 오버면 올리자마자 알림 센터가 펼쳐지고, 클릭이면 올려도 그대로 있다가 눌러야 펼쳐진다. 커서가 벗어나면 닫힌다.
struct OpenModePreview: View {
    /// "hover" 또는 "click"
    let mode: String
    @State private var open = false
    @State private var cursor = CGPoint.zero
    @State private var pressed = false
    @State private var ripple = false
    @State private var restart = 0

    private var click: Bool { mode == "click" }
    /// 펼친 알림 센터 높이: 위쪽 줄(노치 높이) + 8 + 카드 + 아래 여백 18
    private var dashH: CGFloat { NP.notchH + (8 + 86 + 18) * k }
    private var start: CGPoint { CGPoint(x: NP.screenW * 0.72, y: dashH + 34 * k) }
    private var target: CGPoint { CGPoint(x: NP.screenW / 2 + 30 * k, y: NP.notchH * 0.55) }

    var body: some View {
        Stage(caption: click ? String(localized: "올려도 그대로, 눌러야 열림") : String(localized: "마우스를 올리면 바로 열림")) {
            Bezel(height: dashH + 56 * k) {
                ZStack(alignment: .top) {
                    Notch(width: open ? NP.dashW : NP.notchW, height: open ? dashH : NP.notchH,
                          radius: open ? NP.dashRadius : NP.idleRadius, ear: open ? NP.dashEar : NP.idleEar) {
                        panel.frame(width: NP.dashW, height: dashH, alignment: .top)
                            .opacity(open ? 1 : 0)
                            .animation(open ? .easeOut(duration: 0.25).delay(0.1) : .easeOut(duration: 0.1), value: open)
                    }
                    // 누를 때 퍼지는 원
                    Circle().stroke(Color.white.opacity(ripple ? 0 : 0.9), lineWidth: 2)
                        .frame(width: ripple ? 34 : 6, height: ripple ? 34 : 6)
                        .position(cursor)
                        .opacity(click ? 1 : 0)
                    Image(systemName: "cursorarrow")
                        .font(.system(size: 17))
                        .foregroundStyle(Color.black)
                        .shadow(color: .white, radius: 0.6)
                        .shadow(color: .white, radius: 0.6)
                        .scaleEffect(pressed ? 0.82 : 1, anchor: .topLeading)
                        // 화살표 끝이 cursor 자리에 오게
                        .position(x: cursor.x + 5, y: cursor.y + 8)
                }
                .frame(width: NP.screenW, height: dashH + 56 * k, alignment: .top)
            }
        }
        .task(id: "\(restart)-\(mode)") { await play() }
    }

    private func play() async {
        func wait(_ s: Double) async -> Bool {
            try? await Task.sleep(for: .seconds(s))
            return !Task.isCancelled
        }
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { open = false; cursor = start; pressed = false; ripple = false }
        while !Task.isCancelled {
            guard await wait(0.6) else { return }
            withAnimation(.easeInOut(duration: 0.7)) { cursor = target }
            guard await wait(0.8) else { return }
            if click {
                // 올려 둔 채로는 열리지 않는다
                guard await wait(0.7) else { return }
                withAnimation(.easeOut(duration: 0.08)) { pressed = true }
                withTransaction(t) { ripple = false }
                withAnimation(.easeOut(duration: 0.45)) { ripple = true }
                guard await wait(0.12) else { return }
                withAnimation(.easeOut(duration: 0.12)) { pressed = false }
            } else {
                guard await wait(0.15) else { return }
            }
            withAnimation(dashAnim) { open = true }
            guard await wait(1.9) else { return }
            withAnimation(.easeInOut(duration: 0.6)) { cursor = start }
            guard await wait(0.35) else { return }
            withAnimation(dashAnim) { open = false }
            guard await wait(1.0) else { return }
            withTransaction(t) { ripple = false }
        }
    }

    /// 펼친 알림 센터: 왼쪽 위 날짜, 알림 카드 하나(실제 카드를 k배로 줄인 모양)
    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(NotchView.dateFormatter.string(from: Date()))
                .font(.system(size: 13 * k, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.75))
                .frame(height: NP.art)
                .padding(.leading, NP.dashPad)
                .frame(height: NP.notchH, alignment: .top)
            HStack(alignment: .top, spacing: 12 * k) {
                appArt(appIcon("com.kakao.KakaoTalkMac"))
                VStack(alignment: .leading, spacing: 3 * k) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("홍길동").font(.system(size: 14 * k, weight: .semibold))
                        Spacer()
                        Text("지금").font(.system(size: 11 * k)).foregroundStyle(Color.white.opacity(0.45))
                    }
                    Text("내일 봐요").font(.system(size: 13 * k)).foregroundStyle(Color.white.opacity(0.8))
                }
            }
            .foregroundStyle(Color.white)
            .padding(12 * k)
            .frame(height: 86 * k, alignment: .center)
            .background(RoundedRectangle(cornerRadius: 14 * k, style: .continuous).fill(Color(white: 0.12)))
            .padding(.top, 8 * k)
            .padding(.horizontal, NP.dashPad)
        }
    }
}

// MARK: - 디스플레이: 표시 화면

/// 표시 화면 미리보기: 맥북(내장 화면)과 외장 모니터를 나란히 그리고, NotchNoti가 뜨는 화면에만
/// 노치(내장) 또는 아일랜드(외장)가 음악을 띄운 모습으로 보인다. 선택이면 고른 화면 하나만.
struct DisplayModePreview: View {
    let mode: DisplayMode
    /// 선택 모드에서 고른 화면이 내장 화면인지
    let selectedBuiltin: Bool

    var body: some View {
        let builtinOn = mode == .builtin || mode == .all || (mode == .selected && selectedBuiltin)
        let externalOn = mode == .all || (mode == .selected && !selectedBuiltin)
        HStack(alignment: .bottom, spacing: 26) {
            device(laptop: true, on: builtinOn)
            device(laptop: false, on: externalOn)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .animation(inlineAnim, value: mode)
        .animation(inlineAnim, value: selectedBuiltin)
    }

    private func device(laptop: Bool, on: Bool) -> some View {
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                screen(laptop: laptop, on: on)
                if laptop {
                    // 맥북 아랫면
                    UnevenRoundedRectangle(bottomLeadingRadius: 4, bottomTrailingRadius: 4, style: .continuous)
                        .fill(Color(white: 0.72))
                        .frame(width: 214, height: 6)
                } else {
                    // 모니터 받침대
                    Rectangle().fill(Color(white: 0.72)).frame(width: 26, height: 14)
                    Capsule().fill(Color(white: 0.66)).frame(width: 74, height: 4)
                }
            }
            HStack(spacing: 4) {
                Image(systemName: on ? "checkmark.circle.fill" : "minus.circle")
                    .foregroundStyle(on ? Color.green : Color.secondary)
                Text(laptop ? "내장 화면" : "외장 모니터")
                Text(on ? (laptop ? "노치" : "아일랜드") : "표시 안 함").foregroundStyle(.secondary)
            }
            .font(.caption)
        }
    }

    /// 화면 하나: 검은 베젤, 바탕화면, 메뉴 막대, (맥북) 실제 노치. 켜져 있으면 음악(커버와 파형)이 뜬 노치나 아일랜드.
    private func screen(laptop: Bool, on: Bool) -> some View {
        let w: CGFloat = laptop ? 190 : 200, h: CGFloat = laptop ? 118 : 120, bar: CGFloat = 9
        return ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.30, green: 0.36, blue: 0.74), Color(red: 0.58, green: 0.42, blue: 0.74),
                                    Color(red: 0.93, green: 0.58, blue: 0.55)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Color.white.opacity(0.14).frame(height: bar)
            if laptop {
                // 실제 노치(늘 있음). NotchNoti가 뜨면 양옆으로 늘어나 음악을 보인다.
                miniInline(width: on ? 78 : 30, height: bar + 1, on: on, island: false)
            } else if on {
                miniInline(width: 58, height: bar - 2, on: true, island: true).padding(.top, 1)
            }
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(white: 0.07)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color(white: 0.62), lineWidth: 1))
        .opacity(on ? 1 : 0.55)
    }

    /// 작은 노치(아래만 둥근) 또는 아일랜드(알약). 켜져 있으면 왼쪽 커버, 오른쪽 파형 막대.
    private func miniInline(width: CGFloat, height: CGFloat, on: Bool, island: Bool) -> some View {
        HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 1.5).fill(Color(red: 0.93, green: 0.27, blue: 0.36))
                .frame(width: height - 3, height: height - 3)
            Spacer(minLength: 0)
            HStack(spacing: 1) {
                ForEach([0.5, 0.9, 0.6, 0.8], id: \.self) { v in
                    Capsule().fill(Color(red: 0.93, green: 0.27, blue: 0.36)).frame(width: 1.2, height: (height - 3) * v)
                }
            }
        }
        .padding(.horizontal, island ? 3 : 4)
        .opacity(on ? 1 : 0)
        .frame(width: width, height: height)
        .background(island
                    ? AnyShape(Capsule()).fill(Color.black)
                    : AnyShape(UnevenRoundedRectangle(bottomLeadingRadius: 3, bottomTrailingRadius: 3, style: .continuous)).fill(Color.black))
    }
}

// MARK: - 디스플레이: 아일랜드 대기 표시

/// 아일랜드 대기 표시 미리보기: 노치 없는 외장 모니터의 메뉴 막대(30pt)에 보일 것이 없을 때의 알약.
/// 숨김이면 알약이 없고, 빈 알약, 날짜, 시간이면 실제 아일랜드 치수(알약 26pt, 폭은 가장 긴 글자 기준)를 k배로 줄여 그린다.
struct IdlePreview: View {
    let info: Island.IdleInfo
    var shape: Island.Shape = .capsule
    var clock: Island.ClockFormat = .h24

    var body: some View {
        let h = Island.height(menuBar: 30)
        let size = Island.textSize(height: h)
        // 실제 알약과 같게: 빈 알약은 고정 폭, 날짜와 시간은 지금 글자 + 양 끝 같은 여백
        let shown = info.text(at: Date(), clock: clock)
        let ink = Island.ink(shown, .monospacedDigitSystemFont(ofSize: size, weight: Island.textNSWeight))
        let w = shown.isEmpty ? Island.idleWidth(height: h) : ceil(ink.width) + Island.idleTextMargin(height: h) * 2
        let text = info == .date ? NotchView.dateFormatter.string(from: Date())
            : (info == .time ? NotchView.timeString(Date(), clock) : "")
        VStack(spacing: 6) {
            Bezel(height: 30 * k + 26 * k, barHeight: 30 * k) {
                ZStack {
                    if info != .hidden {
                        Text(text)
                            .font(.system(size: size * k, weight: Island.textWeight).monospacedDigit())
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                            .contentTransition(.identity)
                            .offset(x: (ink.advance / 2 - (ink.minX + ink.width / 2)) * k)   // 글자 모양을 가운데로(실제 알약과 같게)
                            .frame(width: w * k, height: h * k)
                            .background(NotchShape(top: 0, bottom: h * k / 2, island: true, circular: shape == .capsule).fill(Color.black.opacity(Island.fillOpacity)))
                            .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    }
                }
                .padding(.top, Island.topGap(menuBar: 30) * k)
            }
            Text(caption).font(.caption2).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)   // 줄 가운데에(다른 미리보기와 같게)
        .padding(.vertical, 4)
        .animation(inlineAnim, value: info)
        .animation(inlineAnim, value: shape)
        .animation(inlineAnim, value: clock)
    }

    private var caption: String {
        switch info {
        case .hidden: return String(localized: "보일 것이 없으면 알약도 숨김")
        case .empty: return String(localized: "작은 빈 알약")
        case .date: return String(localized: "오늘 날짜")
        case .time: return String(localized: "지금 시각, 매분 바뀜")
        }
    }
}
