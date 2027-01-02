// LevelInline.swift: 노치 화면(NotchView) 중 볼륨, 밝기, 입력 소스, 집중 모드

import Cocoa
import SwiftUI

extension NotchView {
    /// 볼륨·밝기 표시: 아이콘은 음악 커버·알림 아이콘과 같은 28pt 칸(노치 왼쪽 가장자리에서 inlineArtMargin),
    /// 막대는 노치 오른쪽 칸에서 노치 쪽 간격 musicInnerGap부터 오른쪽 여백 20pt까지, 높이는 아이콘 중심(위에서 14pt).
    /// 한/A 표시와 같은 이유로 늘 그려 두고 투명도만 바꿔, 노치가 넓어지는 동안 가장자리에 붙어 움직이게 한다.
    /// 볼륨과 밝기는 각각 따로 그려, 서로 바뀔 때는 막대가 이어 움직이지 않고 교차해 바뀐다.
    @ViewBuilder
    func inlineLevelHUD(_ kind: HUDKind, w: CGFloat) -> some View {
        let active = model.inline == .hud && model.hud.kind == kind
        let st = model.levelState(kind)
        // 대시보드가 열려 있으면 패널 폭이 그대로라 따라갈 가장자리가 없다. 그때는 처음부터 대시보드 폭 기준 최종 자리에
        // 두어(hudSpan), 뜰 때 안쪽(음악 인라인 폭 기준 자리)에서 바깥으로 미끄러지며 나타나지 않게 한다.
        let edge = model.hudEdge(in: w) + (model.dashboard ? 0 : model.metrics.levelIconExtra), bar = model.levelBar
        ZStack {
            // 음소거·해제나 볼륨 단계에 따라 아이콘이 바뀔 때 SF Symbols 교체 효과를 건다.
            // 애니메이션은 여기서 따로 걸지 않고 컨트롤러가 건다(따로 걸면 노치가 펼쳐지는 동안 자리가 어긋난다).
            // 볼륨은 물결 3개짜리 스피커 하나를 두고 볼륨만큼 물결을 그린다(variable draw). 예전처럼 물결 1·2·3개 아이콘을
            // 바꿔 끼우면 단계를 넘나들 때 아이콘 전체가 사라졌다 다시 생기는 것처럼 보였다.
            // 음소거·0일 때만 다른 아이콘(스피커에 사선)으로 바꿔 끼운다.
            Image(systemName: hudSymbol(st), variableValue: hudVariable(st))
                .symbolVariableValueMode(.draw)
                .font(.system(size: model.inlineIconSize, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: model.inlineArtSize, height: model.inlineArtSize)
                .padding(.leading, edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // 음소거하면 막대를 0으로 떨어뜨리지 않고 원래 볼륨 자리에서 흐리게 한다(볼륨 값은 유지된다는 뜻)
            // 막대 색: iOS 제어 센터처럼 밝기는 노랑(systemYellow 어두운 모드 #FFD60A), 볼륨은 하늘색(systemCyan 어두운 모드 #64D2FF)
            LevelBar(level: CGFloat(st.level),
                     color: kind == .brightness ? Color(red: 1, green: 0.839, blue: 0.039) : Color(red: 0.392, green: 0.824, blue: 1),
                     dimmed: st.muted)
                .frame(width: bar.width, height: model.inlineArtSize)
                .padding(.trailing, (w - model.hudSpan) / 2 + bar.trailing)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .foregroundStyle(Color.white)
        .padding(.top, model.dashHeaderShift)
        .opacity(active ? 1 : 0)
        .allowsHitTesting(false)
    }

    private func hudSymbol(_ st: HUDState) -> String {
        let l = st.level
        switch st.kind {
        case .brightness: return l < 0.4 ? "sun.min.fill" : "sun.max.fill"
        case .input: return "globe"
        case .focus: return st.symbol
        case .volume:
            if st.muted || l == 0 { return "speaker.slash.fill" }
            return "speaker.wave.3.fill"
        }
    }

    /// 물결을 얼마나 그릴지(0~1). 볼륨 아이콘에만 쓴다.
    private func hudVariable(_ st: HUDState) -> Double? {
        guard st.kind == .volume, !st.muted, st.level > 0 else { return nil }
        return Double(st.level)
    }

    /// 입력 소스(한/A) 표시: 지구본은 노치 왼쪽 가장자리, 한/A 탭은 오른쪽 가장자리에서 inlineArtMargin만큼 띄운다.
    /// 뜰 때마다 새로 끼워 넣으면 새 뷰는 처음부터 최종 자리에 놓여(노치가 넓어지는 동안 가장자리를 따라가지 않고
    /// 가려진 채 드러나고), 위아래 이동 전환 중에는 글자와 원이 어긋나 보였다. 그래서 늘 그려 두고 투명도만 바꾼다.
    /// 그러면 노치 폭이 바뀔 때 가장자리에 붙어 함께 움직인다.
    @ViewBuilder
    func inlineInputHUD(w: CGFloat) -> some View {
        let active = model.inline == .hud && model.hud.kind == .input
        // 대시보드가 열려 있으면 대시보드 폭 양 끝에 둔다(지구본은 왼쪽 끝, 한/A는 오른쪽 끝)
        let edge = model.hudEdge(in: w)
        ZStack {
            Image(systemName: "globe")
                .font(.system(size: model.inlineIconSize, weight: .semibold))
                .frame(width: model.inlineArtSize, height: model.inlineArtSize)
                .padding(.leading, edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            InputSegments(selected: model.inputGlyph, options: model.inputOptions, name: model.inputName,
                          segment: model.inputSegment, height: model.inlineArtSize)
                .padding(.trailing, edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .foregroundStyle(Color.white)
        .padding(.top, model.dashHeaderShift)
        // 뜰 때는 서서히 밝아지지 않고 처음부터 또렷하게, 사라질 때만 노치와 함께 흐려진다(자리와 원은 그대로 움직인다)
        .transaction { if active { $0.animation = nil } } body: { $0.opacity(active ? 1 : 0) }
        .allowsHitTesting(false)
    }

    /// 집중 모드(방해금지) 표시: 왼쪽은 그 모드의 아이콘(방해금지는 달), 오른쪽은 "켬"/"끔".
    /// 켜지면 아이콘이 집중 모드 색(인디고)으로, 꺼지면 흐린 흰색으로 바뀐다. 한/A 표시처럼 늘 그려 두고 투명도만 바꾼다.
    /// 대시보드가 열려 있으면 대시보드 폭 양 끝에 둔다.
    @ViewBuilder
    func inlineFocusHUD(w: CGFloat) -> some View {
        let active = model.inline == .hud && model.hud.kind == .focus
        let st = model.focusHUD
        let edge = model.hudEdge(in: w)
        let indigo = Color(red: 0.369, green: 0.361, blue: 0.902)   // systemIndigo 어두운 모드 #5E5CE6
        ZStack {
            Image(systemName: st.symbol.isEmpty ? "moon.fill" : st.symbol)
                .font(.system(size: model.inlineIconSize, weight: .semibold))
                .foregroundStyle(st.focusOn ? indigo : Color.white.opacity(0.45))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: model.inlineArtSize, height: model.inlineArtSize)
                .padding(.leading, edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Text(st.focusOn ? "켬" : "끔")
                .font(.system(size: model.inlineIconSize, weight: .semibold))
                .foregroundStyle(Color.white.opacity(st.focusOn ? 1 : 0.6))
                .contentTransition(.opacity)
                .frame(width: model.inlineArtSize, height: model.inlineArtSize)
                .padding(.trailing, edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .padding(.top, model.dashHeaderShift)
        .opacity(active ? 1 : 0)
        .allowsHitTesting(false)
    }
}
