// MusicPreview.swift: 설정 → 지금 재생 중의 미리보기

import SwiftUI

/// 미리보기 비율(PreviewStage.swift)
private let k = NP.k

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
                                MusicBars(playing: true, levels: levels, tint: tint, box: NP.art, fills: true)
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
