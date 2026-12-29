// OSDPreview.swift: 설정 → 시스템 OSD의 미리보기

import SwiftUI

/// 미리보기 비율(PreviewStage.swift)
private let k = NP.k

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
