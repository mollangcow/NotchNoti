// EmojiPanel.swift: fn 키로 여는 이모지 패널(EmojiPickerView, EmojiGrid). 이모지 목록은 EmojiData.swift.

import Cocoa
import SwiftUI
import Combine
import CoreAudio

// MARK: - 이모지 패널

/// fn 키로 여는 이모지 패널. 위에서부터 검색창, 분류 탭(최근 사용 + 8개 분류), 이모지 칸(12열, 5줄 보이고 스크롤).
/// 이모지를 누르면 지금 쓰고 있던 앱의 입력창에 들어간다. 마우스를 올린 이모지의 한국어 이름은 위쪽 줄(날짜 자리)에 보인다.
/// 탭을 바꾸면 이모지 칸이 탭 방향으로 밀려 바뀌고, 선택 표시(캡슐)도 따라 미끄러진다.
/// 칸 위·아래로 더 볼 이모지가 있으면 그쪽 가장자리에 그림자(검은 그라데이션)가 진다.
struct EmojiPickerView: View {
    @ObservedObject var model: NotchModel
    var onPick: (String) -> Void
    /// 처음 보이는 탭: 최근 사용 다음의 첫 분류(스마일리 및 사람). 2026-12-07 사용자 요청으로 최근 사용 대신 첫 분류.
    /// (--emoji-tab <id>: 데모 확인용으로 처음 탭을 고른다)
    /// (2026-12-07 상우님 요청으로 설정 → 이모지 → 처음 여는 탭에서 고른다. 기본은 얼굴(스마일리 및 사람), 최근 사용도 고를 수 있다)
    @State private var selected = LaunchOptions.emojiTab.first ?? EmojiData.firstTab
    /// 탭을 오른쪽으로 옮기는 중인지(이모지 칸이 밀려 나가는 방향)
    @State private var forward = true
    @FocusState private var searchFocused: Bool
    @Namespace private var tabNS
    private let cell: CGFloat = 36
    private let columns = 12
    private let rows = 5

    private var tabs: [(id: String, symbol: String)] {
        [("recents", "clock")] + EmojiData.categories.map { ($0.id, $0.symbol) }
    }
    private var searching: Bool { !model.emojiQuery.trimmingCharacters(in: .whitespaces).isEmpty }

    private func emojis(_ id: String) -> [String] {
        id == "recents" ? EmojiData.recents : (EmojiData.categories.first { $0.id == id }?.emojis ?? [])
    }

    var body: some View {
        VStack(spacing: 10) {
            searchBar
            tabBar
            ZStack {
                // 분류마다(검색 중이면 검색 결과) 다른 뷰로 두어, 바뀔 때 밀려 들어오고 나가게 한다
                let key = searching ? "search:" + model.emojiQuery : selected
                EmojiGrid(list: searching ? EmojiData.search(model.emojiQuery) : emojis(selected),
                          empty: searching ? String(localized: "검색 결과 없음") : String(localized: "최근 사용한 이모지 없음"),
                          cell: cell, columns: columns, rows: rows, model: model, onPick: onPick)
                    .id(key)
                    .transition(searching ? .opacity : .asymmetric(
                        insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
            }
            .frame(height: cell * CGFloat(rows))
            .clipped()
        }
        .padding(.horizontal, model.dashPadH)
        .padding(.top, model.dashPadTop)
        .padding(.bottom, 14)
        .onAppear {
            // 열리면 바로 검색어를 칠 수 있게 한다(패널이 키 창이 된 다음)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { searchFocused = true }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.5))
            TextField("", text: $model.emojiQuery, prompt: Text("검색").foregroundStyle(Color.white.opacity(0.4)))
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(Color.white)
                .focused($searchFocused)
            if searching {
                Button { model.emojiQuery = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.45))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(Capsule().fill(Color.white.opacity(0.1)))
        .animation(.easeOut(duration: 0.15), value: searching)
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { i, t in
                let on = !searching && selected == t.id
                Button { choose(t.id, index: i) } label: {
                    Image(systemName: t.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(on ? 1 : 0.45))
                        .frame(width: 44, height: 28)
                        .background {
                            if on {
                                Capsule().fill(Color.white.opacity(0.16))
                                    .matchedGeometryEffect(id: "tab", in: tabNS)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// 탭을 고르면: 검색어를 지우고, 먼저 방향을 정한 뒤(빠지는 칸이 그 방향을 쓰게) 다음 순간에 바꾼다
    private func choose(_ id: String, index: Int) {
        let from = tabs.firstIndex { $0.id == selected } ?? 0
        guard id != selected || searching else { return }
        forward = index >= from
        DispatchQueue.main.async {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32 * animScale)) {
                model.emojiQuery = ""
                selected = id
            }
        }
    }
}

/// 이모지 칸(스크롤). 위·아래로 더 볼 내용이 있으면 그쪽 가장자리에 그림자를 띄운다.
struct EmojiGrid: View {
    let list: [String]
    let empty: String
    let cell: CGFloat
    let columns: Int
    let rows: Int
    @ObservedObject var model: NotchModel
    var onPick: (String) -> Void
    @State private var hovered: String?
    @State private var moreAbove = false
    @State private var moreBelow = false

    private struct Edges: Equatable { var above: Bool; var below: Bool }

    var body: some View {
        if list.isEmpty {
            Text(empty)
                .font(.system(size: 12))
                .foregroundStyle(Color.white.opacity(0.5))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(cell), spacing: 0), count: columns), spacing: 0) {
                    ForEach(list, id: \.self) { e in
                        Text(e)
                            .font(.system(size: 22))   // 칸(36pt)에 넉넉한 크기. 🫡가 잘려 보이는 건 macOS 27.0.1 글꼴 그림 자체가 잘린 것(2026-12-07 확인)
                            .frame(width: cell, height: cell)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.white.opacity(hovered == e ? 0.16 : 0)))
                            .contentShape(Rectangle())
                            .onHover { inside in
                                if inside {
                                    hovered = e
                                    model.emojiHover = EmojiData.name(e) ?? ""
                                } else if hovered == e {
                                    hovered = nil
                                    model.emojiHover = ""
                                }
                            }
                            .onTapGesture { onPick(e) }
                    }
                }
                .padding(.horizontal, 4)   // 칸 밖으로 조금 튀어나오는 이모지(🫡 등)가 가장자리에서 잘리지 않게
            }
            // 처음엔 스크롤 변화가 없어 아래 알림이 오지 않으므로, 한 화면보다 많으면 아래 그림자를 먼저 켠다
            .onAppear {
                moreBelow = list.count > columns * rows
                if LaunchOptions.traceEmojiScroll { log("이모지 칸 나타남: \(list.count)개, 아래 그림자 \(moreBelow)") }
            }
            .onScrollGeometryChange(for: Edges.self) { g in
                Edges(above: g.contentOffset.y > 1,
                      below: g.contentOffset.y + g.containerSize.height < g.contentSize.height - 1)
            } action: { _, e in
                if LaunchOptions.traceEmojiScroll { log("이모지 스크롤: 위 \(e.above) 아래 \(e.below)") }
                withAnimation(.easeOut(duration: 0.15)) { moreAbove = e.above; moreBelow = e.below }
            }
            // 그림자는 스크롤 영역 위에 따로 겹친 층으로 그린다(스크롤 내용과 함께 움직이지 않게)
            .overlay {
                VStack(spacing: 0) {
                    edgeShade(top: true).opacity(moreAbove ? 1 : 0)
                    Spacer(minLength: 0)
                    edgeShade(top: false).opacity(moreBelow ? 1 : 0)
                }
                .allowsHitTesting(false)
            }
        }
    }

    /// 가장자리 그림자: 패널 바탕(검정)에서 투명으로 사라지는 띠
    private func edgeShade(top: Bool) -> some View {
        LinearGradient(colors: [Color.black.opacity(0.95), Color.black.opacity(0)],
                       startPoint: top ? .top : .bottom, endPoint: top ? .bottom : .top)
            .frame(height: 20)
            .allowsHitTesting(false)
    }
}
