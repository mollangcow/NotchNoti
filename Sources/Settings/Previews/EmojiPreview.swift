// EmojiPreview.swift: 설정 → 이모지의 미리보기

import SwiftUI

/// 미리보기 비율(PreviewStage.swift)
private let k = NP.k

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
