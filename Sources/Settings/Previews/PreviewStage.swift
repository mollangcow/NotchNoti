// PreviewStage.swift: 설정 창의 움직이는 미리보기가 함께 쓰는 화면, 노치, 장면 시계. 2026-12-07 사용자 요청.
//
// 맥북 화면 윗부분(베젤, 바탕화면, 메뉴 막대)에 노치가 붙은 모습으로 보인다(2026-12-07 사용자 요청: 아일랜드 대신 노치 디자인, 베젤).
// 크기는 실제 노치 화면(노치 220×38pt, 인라인 칸, 대시보드 480pt)을 k배로 줄인 값이다. 곡선은 노치와 같은 ease-out(inlineAnim).
// 몇 초마다 다음 장면으로 넘어가며 반복 재생한다(누르는 상호작용은 없다).

import SwiftUI

private let k = NP.k

/// 노치 미리보기 치수(실제 값 × k). 실제 값은 NotchModel(hasNotch)과 FormStyle.notch와 같다.
enum NP {
    /// 미리보기 비율: 실제 노치 화면(pt)을 이만큼 줄여 그린다(설정 창 폭에 맞게).
    /// scaleEffect로 줄이지 않고 값마다 곱한다(파형은 AppKit 뷰라 scaleEffect로는 줄지 않는다).
    static let k: CGFloat = 0.75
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
struct Bezel<Content: View>: View {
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
struct Notch<Content: View>: View {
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
struct Inline<L: View, R: View>: View {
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
struct Stage<Content: View>: View {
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
struct SceneClock: ViewModifier {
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
func appArt(_ image: NSImage) -> some View {
    Image(nsImage: image)
        .resizable()
        .frame(width: NP.art * 1.24, height: NP.art * 1.24)
        .frame(width: NP.art, height: NP.art)
        .clipShape(RoundedRectangle(cornerRadius: NP.art * 0.23, style: .continuous))
}
