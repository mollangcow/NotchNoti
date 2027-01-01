// ClipboardPanel.swift: 노치·아일랜드 대시보드 자리에 여는 클립보드 패널.
// 구조: 검색창, 플랫 분류 바([전체][고정] | [텍스트, 이미지, 링크, 파일]), 날짜별 개별 카드 목록.
// 클릭 포커스 없이 호버(및 키보드 ↑↓)로 활성 항목을 표시하고, 이미지와 2줄 초과 텍스트·링크는 누르면
// 해당 영역에서 단일 Animatable 진행도로 노치 안 전체 미리보기까지 자연스럽게 커진다.

import Cocoa
import SwiftUI

/// 목록 안 히어로 시작 영역(이미지 썸네일 또는 2줄 초과 텍스트·링크 복사 칸)의 패널 기준 좌표
private final class HeroFrameBox {
    var frames: [UUID: CGRect] = [:]
}

private struct ClipboardHeroFramesKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct ClipboardPanelView: View {
    @ObservedObject var model: NotchModel
    var onAction: (ClipboardAction) -> Void

    @FocusState private var searchFocused: Bool
    @Namespace private var tabNS
    @Environment(\.cardRadius) private var cardRadius
    @State private var copiedResetWork: DispatchWorkItem?
    @State private var savedResetWork: DispatchWorkItem?

    // 히어로 미리보기 상태(단일 Animatable 진행도 heroProgress: 0 카드 안 원래 영역 → 1 전체 미리보기)
    @State private var heroFrames = HeroFrameBox()
    @State private var heroEntry: ClipboardEntry?
    @State private var heroImage: NSImage?
    @State private var heroSourceRect: CGRect?
    @State private var heroProgress: CGFloat = 0
    @State private var heroSettled = false
    @State private var heroGen = 0
    @State private var moreAbove = false
    @State private var moreBelow = false

    private struct ScrollEdges: Equatable { var above: Bool; var below: Bool }

    private var filtered: [ClipboardEntry] { model.filteredClipboard }
    private var sections: [ClipboardDaySection] { model.clipboardSections }
    private var searching: Bool { !model.clipboardQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var panelContentHeight: CGFloat { model.clipboardContentHeight }

    var body: some View {
        ZStack(alignment: .top) {
            // 1. 기본 목록(480pt 고정 폭으로 가운데 유지, 투명도만 줄여 원래 좌표와 스크롤 자리를 그대로 지킨다)
            VStack(alignment: .leading, spacing: DashboardLook.cardGap) {
                searchBar
                filterBar
                if model.clipboardCanClear {
                    HStack {
                        Spacer()
                        ClipboardClearButton(title: model.clipboardClearLabel) {
                            withAnimation(groupAnim) {
                                onAction(.clear(model.clipboardKind, pinOnly: model.clipboardPinOnly))
                            }
                        }
                    }
                    .frame(height: 20)
                    .transition(.opacity)
                }
                listArea
            }
            .padding(.horizontal, model.dashPadH)
            .padding(.top, model.dashPadTop)
            .padding(.bottom, model.dashPadH)
            .frame(width: model.dashboardWidth, alignment: .top)
            .coordinateSpace(name: "clipboardList")
            .onPreferenceChange(ClipboardHeroFramesKey.self) { heroFrames.frames = $0 }
            .animation(easeOutAnim(0.16), value: model.clipboardCanClear)
            .opacity(Double(1 - heroProgress))
            .allowsHitTesting(model.clipboardPreviewID == nil)

            // 2. 히어로 전체 미리보기(이미지: 안 1 동적 폭·높이 확장 + 8pt 동심원 여백, 텍스트·링크: 기존 카드 내 전체 스크롤)
            if let entry = heroEntry {
                let isImage = entry.kind == .image
                let baseW = model.dashboardWidth
                let baseH = model.clipboardPanelHeight
                let sourceCorner = DashboardLook.innerRadius(cardRadius)

                let imgMetrics: NotchModel.ImageHeroMetrics? = isImage ? model.imageHeroMetrics(for: entry) : nil
                let targetPanelW = imgMetrics?.panelSize.width ?? baseW
                let targetPanelH = imgMetrics?.panelSize.height ?? baseH

                let outerBox: CGRect = {
                    if isImage { return CGRect(origin: .zero, size: CGSize(width: targetPanelW, height: targetPanelH)) }
                    let contentW = baseW - model.dashPadH * 2
                    let boxH = max(160, panelContentHeight - DashboardLook.roundButton - DashboardLook.cardGap)
                    return CGRect(x: model.dashPadH, y: model.dashPadTop, width: contentW, height: boxH)
                }()

                let targetSize: CGSize = {
                    if let m = imgMetrics { return m.imageSize }
                    return outerBox.insetBy(dx: DashboardLook.cardInset, dy: DashboardLook.cardInset).size
                }()

                let targetMidY: CGFloat = {
                    if let m = imgMetrics {
                        let pad: CGFloat = 8, topPad: CGFloat = 2, barGap: CGFloat = 6, barH = DashboardLook.roundButton
                        let availH = max(120, m.panelSize.height - topPad - barGap - barH - pad)
                        return topPad + availH / 2
                    }
                    return outerBox.insetBy(dx: DashboardLook.cardInset, dy: DashboardLook.cardInset).midY
                }()

                let targetCorner: CGFloat = isImage ? min(20, max(10, model.style.dashboardRadius - 8)) : sourceCorner
                let fallbackRect = isImage
                    ? CGRect(x: baseW / 2 - 66, y: targetMidY - 38, width: 132, height: 76)
                    : CGRect(x: outerBox.minX + DashboardLook.cardInset, y: outerBox.minY + 48,
                             width: max(120, targetSize.width - 40), height: 48)
                let sourceRect = heroSourceRect ?? fallbackRect

                let barW = isImage ? max(200, targetPanelW - 32) : outerBox.width
                let barY = isImage ? (targetPanelH - 8 - DashboardLook.roundButton) : (outerBox.maxY + DashboardLook.cardGap)

                ZStack(alignment: .top) {
                    // 1. 모핑 뷰(닫기 클릭은 NotchController의 AppKit 모니터가 애니메이션 중에도 직접 처리)
                    ClipboardHeroOverlay(
                        progress: heroProgress,
                        settled: heroSettled,
                        entry: entry,
                        image: heroImage,
                        basePanelSize: CGSize(width: baseW, height: baseH),
                        targetPanelSize: CGSize(width: targetPanelW, height: targetPanelH),
                        outerBox: outerBox,
                        sourceRect: sourceRect,
                        targetSize: targetSize,
                        targetMidY: targetMidY,
                        hasSource: heroSourceRect != nil,
                        scrollable: imgMetrics?.scrollable ?? false,
                        scrollContentHeight: imgMetrics?.scrollContentHeight ?? targetSize.height,
                        cardRadius: cardRadius,
                        sourceCorner: sourceCorner,
                        targetCorner: targetCorner,
                        onDragStart: { onAction(.dragging(true)) }
                    )
                    .allowsHitTesting(heroSettled)

                    // 2. 하단 정보·액션 바도 Animatable 바깥에 두어 확대 중에도 복사·저장·고정·삭제가 바로 눌린다
                    ClipboardHeroBottomBar(
                        entry: entry,
                        copied: model.clipboardCopiedID == entry.id,
                        saved: model.clipboardSavedID == entry.id,
                        width: barW,
                        onCopy: { triggerCopy(entry.id) },
                        onSave: isImage ? { triggerSave(entry.id) } : nil,
                        onPin: { withAnimation(groupAnim) { onAction(.togglePin(entry.id)) } },
                        onDelete: {
                            heroGen &+= 1
                            var tr = Transaction(); tr.disablesAnimations = true
                            withTransaction(tr) {
                                heroEntry = nil
                                heroImage = nil
                                heroSourceRect = nil
                                heroSettled = false
                                heroProgress = 0
                            }
                            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.25 * animScale)) {
                                model.clipboardHeroExpanded = false
                                model.clipboardHeroEntry = nil
                                model.clipboardPreviewID = nil
                            }
                            withAnimation(groupAnim) { onAction(.delete(entry.id)) }
                        }
                    )
                    .equatable()
                    .offset(y: barY)
                    .opacity(model.clipboardHeroExpanded ? 1 : 0)
                    .animation(model.clipboardHeroExpanded ? easeOutAnim(0.2).delay(0.1 * animScale) : easeOutAnim(0.12),
                               value: model.clipboardHeroExpanded)
                }
                .allowsHitTesting(model.clipboardPreviewID != nil)
                .transition(.identity)
            }
        }
        .focusEffectDisabled(true)
        .onAppear {
            model.syncClipboardSelection()
        }
        .onChange(of: model.clipboardFocusSearchTick) { _, _ in
            if model.clipboardMode { searchFocused = true }
        }
        .onChange(of: model.clipboardQuery) { _, _ in
            withAnimation(easeOutAnim(0.18)) { model.rebuildClipboardCache() }
        }
        .onChange(of: model.clipboardItems) { _, items in
            if let cur = heroEntry, let updated = items.first(where: { $0.id == cur.id }) {
                heroEntry = updated
            }
        }
        .onChange(of: model.clipboardPreviewID) { _, newID in
            syncHero(to: newID)
        }
    }

    // MARK: - 히어로 확대·축소 제어

    private func syncHero(to id: UUID?) {
        heroGen &+= 1
        let gen = heroGen

        if let id, let entry = model.clipboardItems.first(where: { $0.id == id && ClipboardLogic.isExpandable($0) }) {
            let finishExpand = {
                guard heroGen == gen, heroEntry?.id == entry.id else { return }
                var tr = Transaction(); tr.disablesAnimations = true
                withTransaction(tr) { heroSettled = true }
                guard entry.kind == .image else { return }
                DispatchQueue.global(qos: .userInitiated).async {
                    let full = ClipboardFeature.sharedStore.image(for: entry)
                    DispatchQueue.main.async {
                        guard heroGen == gen, heroEntry?.id == entry.id, let full else { return }
                        var tr = Transaction(); tr.disablesAnimations = true
                        withTransaction(tr) { heroImage = full }
                    }
                }
            }

            if heroEntry != nil && heroProgress > 0.5 {
                let initial = entry.kind == .image ? ClipboardFeature.sharedStore.cachedThumb(for: entry) : nil
                var tr = Transaction(); tr.disablesAnimations = true
                withTransaction(tr) {
                    heroSourceRect = heroFrames.frames[entry.id]
                    heroSettled = false
                }
                DispatchQueue.main.async {
                    guard heroGen == gen else { return }
                    withAnimation(easeOutAnim(0.24)) {
                        heroEntry = entry
                        heroImage = initial
                        model.clipboardHeroEntry = entry
                        model.clipboardHeroExpanded = true
                    } completion: {
                        finishExpand()
                    }
                }
            } else {
                let captured = heroFrames.frames[entry.id]
                let initial = entry.kind == .image ? ClipboardFeature.sharedStore.cachedThumb(for: entry) : nil
                var tr = Transaction(); tr.disablesAnimations = true
                withTransaction(tr) {
                    heroSourceRect = captured
                    heroImage = initial
                    heroEntry = entry
                    heroSettled = false
                    heroProgress = 0
                    model.clipboardHeroEntry = entry
                    model.clipboardHeroExpanded = false
                }
                DispatchQueue.main.async {
                    guard heroGen == gen, heroEntry?.id == entry.id else { return }
                    withAnimation(model.style.dashAnim) {
                        heroProgress = 1
                        model.clipboardHeroExpanded = true
                    } completion: {
                        finishExpand()
                    }
                }
            }
        } else if let cur = heroEntry {
            // 고정 480pt 목록 좌표계(clipboardList)에서 최신 시작 좌표를 읽으므로 노치가 넓어진 상태에서도 어긋나지 않는다
            if let fresh = heroFrames.frames[cur.id] { heroSourceRect = fresh }
            let startCollapse = {
                guard heroGen == gen else { return }
                let duration = 0.3 * animScale
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: duration)) {
                    heroProgress = 0
                    model.clipboardHeroExpanded = false
                } completion: {
                    guard heroGen == gen, model.clipboardPreviewID == nil else { return }
                    var tr = Transaction(); tr.disablesAnimations = true
                    withTransaction(tr) {
                        heroEntry = nil
                        heroImage = nil
                        heroSourceRect = nil
                        heroSettled = false
                        model.clipboardHeroEntry = nil
                    }
                }
            }
            let needsScrollTeardown = heroSettled && (cur.kind != .image || model.imageHeroMetrics(for: cur).scrollable)
            if needsScrollTeardown {
                // 텍스트·초장문 스크롤 미리보기의 NSScrollView 해제를 별도 비애니메이션 틱으로 먼저 끝낸 뒤
                // 다음 프레임에서 축소 애니메이션을 시작해 첫 프레임 끊김과 중도 절단을 없앤다
                var tr = Transaction(); tr.disablesAnimations = true
                withTransaction(tr) { heroSettled = false }
                DispatchQueue.main.async { startCollapse() }
            } else {
                startCollapse()
            }
        }
    }

    // MARK: - 검색창 (EmojiPanel과 동일)

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: DashboardLook.headerSize, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.5))
            TextField("", text: $model.clipboardQuery, prompt: Text("검색").foregroundStyle(Color.white.opacity(0.4)))
                .textFieldStyle(.plain)
                .font(.system(size: DashboardLook.bodySize))
                .foregroundStyle(Color.white)
                .focused($searchFocused)
            if searching {
                Button {
                    withAnimation(easeOutAnim(0.18)) { model.clipboardQuery = "" }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: DashboardLook.headerSize))
                        .foregroundStyle(Color.white.opacity(0.45))
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(Capsule().fill(DashboardLook.searchFill))
        .animation(easeOutAnim(0.15), value: searching)
    }

    // MARK: - 플랫 분류 바 (EmojiPanel 방식)

    private var filterBar: some View {
        HStack(spacing: 2) {
            let isAll = model.clipboardKind == nil
            Button { chooseKind(nil) } label: {
                Text("전체")
                    .font(.system(size: DashboardLook.headerSize, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(isAll ? 1 : 0.45))
                    .lineLimit(1).fixedSize()
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background {
                        if isAll {
                            Capsule().fill(DashboardLook.tabFill)
                                .matchedGeometryEffect(id: "clipTab", in: tabNS)
                        }
                    }
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            let pinOn = model.clipboardPinOnly
            Button {
                withAnimation(easeOutAnim(0.2)) {
                    model.clipboardPinOnly.toggle()
                    model.syncClipboardSelection()
                }
            } label: {
                Image(systemName: pinOn ? "pin.fill" : "pin")
                    .font(.system(size: DashboardLook.headerSize, weight: .semibold))
                    .foregroundStyle(pinOn ? TimerLook.tint : Color.white.opacity(0.45))
                    .frame(width: 34, height: 28)
                    .background {
                        if pinOn { Capsule().fill(TimerLook.tint.opacity(0.2)) }
                    }
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("고정된 항목만 보기"))

            Rectangle()
                .fill(Color.white.opacity(0.12))
                .frame(width: 1, height: 14)
                .padding(.horizontal, 4)

            ForEach(ClipboardKind.allCases) { kind in
                let on = model.clipboardKind == kind
                Button { chooseKind(kind) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: kind.symbol)
                            .font(.system(size: DashboardLook.bodySize, weight: .semibold))
                        if on {
                            Text(verbatim: kind.label)
                                .font(.system(size: DashboardLook.headerSize, weight: .semibold))
                                .lineLimit(1).fixedSize()
                        }
                    }
                    .foregroundStyle(Color.white.opacity(on ? 1 : 0.45))
                    .padding(.horizontal, on ? 12 : 0)
                    .frame(maxWidth: on ? nil : .infinity)
                    .frame(height: 28)
                    .background {
                        if on {
                            Capsule().fill(DashboardLook.tabFill)
                                .matchedGeometryEffect(id: "clipTab", in: tabNS)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: kind.label))
            }
        }
    }

    private func chooseKind(_ kind: ClipboardKind?) {
        guard kind != model.clipboardKind else { return }
        let order = ClipboardLogic.tabOrder
        let from = order.firstIndex(of: model.clipboardKind) ?? 0
        let to = order.firstIndex(of: kind) ?? 0
        model.clipboardTabForward = to >= from
        DispatchQueue.main.async {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32 * animScale)) {
                model.clipboardKind = kind
                model.syncClipboardSelection()
            }
        }
    }

    // MARK: - 날짜별 목록

    private var listArea: some View {
        let tabKey = model.clipboardKind?.rawValue ?? "all"
        let clearRowH: CGFloat = model.clipboardCanClear ? 20 + DashboardLook.cardGap : 0
        let maxH = max(120, panelContentHeight - 28 - 28 - 20 - clearRowH)
        return ZStack {
            Group {
                if sections.isEmpty {
                    Text(emptyMessage)
                        .font(.system(size: DashboardLook.headerSize))
                        .foregroundStyle(Color.white.opacity(0.5))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(alignment: .leading, spacing: DashboardLook.cardGap) {
                                ForEach(sections) { section in
                                    Text(verbatim: section.title)
                                        .font(.system(size: DashboardLook.captionSize, weight: .semibold))
                                        .foregroundStyle(Color.white.opacity(0.45))
                                        .padding(.leading, 4)
                                        .padding(.top, section.id == sections.first?.id ? 0 : 4)
                                        .id("hdr-" + section.id)
                                        .transition(.opacity)
                                    ForEach(section.items) { entry in
                                        ClipboardCardRow(
                                            entry: entry,
                                            expandable: model.clipboardExpandableIDs.contains(entry.id),
                                            highlighted: model.clipboardSelectedID == entry.id,
                                            copied: model.clipboardCopiedID == entry.id,
                                            saved: model.clipboardSavedID == entry.id,
                                            isNew: ClipboardLogic.isNew(entry, seenAt: model.clipboardSeenAt),
                                            hideHeroSource: heroEntry?.id == entry.id,
                                            onHoverChange: { hovering in
                                                if hovering {
                                                    model.clipboardSelectedID = entry.id
                                                } else if model.clipboardSelectedID == entry.id {
                                                    model.clipboardSelectedID = nil
                                                }
                                            },
                                            onPreview: { model.openClipboardPreviewFromCard(entry.id) },
                                            onCopy: { triggerCopy(entry.id) },
                                            onSave: { triggerSave(entry.id) },
                                            onPin: { withAnimation(groupAnim) { onAction(.togglePin(entry.id)) } },
                                            onDelete: { withAnimation(groupAnim) { onAction(.delete(entry.id)) } },
                                            onDragStart: { onAction(.dragging(true)) }
                                        )
                                        .id(entry.id)
                                        .transition(.asymmetric(
                                            insertion: .opacity.combined(with: .move(edge: .top)),
                                            removal: .opacity.animation(.easeIn(duration: 0.14 * animScale))))
                                    }
                                }
                            }
                            .animation(groupAnim, value: filtered.map(\.id))
                            .animation(easeOutAnim(0.18), value: model.clipboardPinOnly)
                            .animation(easeOutAnim(0.18), value: model.clipboardQuery)
                        }
                        .scrollContentBackground(.hidden)
                        .onScrollGeometryChange(for: ScrollEdges.self) { g in
                            ScrollEdges(above: g.contentOffset.y > 2,
                                        below: g.contentOffset.y + g.containerSize.height < g.contentSize.height - 2)
                        } action: { _, e in
                            withAnimation(easeOutAnim(0.15)) { moreAbove = e.above; moreBelow = e.below }
                        }
                        .overlay {
                            VStack(spacing: 0) {
                                LinearGradient(colors: [Color.black.opacity(0.95), Color.black.opacity(0)],
                                               startPoint: .top, endPoint: .bottom)
                                    .frame(height: 18)
                                    .opacity(moreAbove ? 1 : 0)
                                Spacer(minLength: 0)
                                LinearGradient(colors: [Color.black.opacity(0.95), Color.black.opacity(0)],
                                               startPoint: .bottom, endPoint: .top)
                                    .frame(height: 28)
                                    .opacity(moreBelow ? 1 : 0)
                            }
                            .allowsHitTesting(false)
                        }
                        .onChange(of: model.clipboardScrollTick) { _, _ in
                            guard let id = model.clipboardSelectedID else { return }
                            withAnimation(easeOutAnim(0.16)) { proxy.scrollTo(id, anchor: .center) }
                        }
                    }
                    .transition(.opacity)
                }
            }
            .animation(easeOutAnim(0.18), value: sections.isEmpty)
            .id(tabKey)
            .transition(.asymmetric(
                insertion: .move(edge: model.clipboardTabForward ? .trailing : .leading).combined(with: .opacity),
                removal: .move(edge: model.clipboardTabForward ? .leading : .trailing).combined(with: .opacity)))
        }
        .frame(height: maxH)
        .clipped()
    }

    private var emptyMessage: String {
        if searching { return String(localized: "검색 결과 없음") }
        if model.clipboardPinOnly { return String(localized: "고정된 항목 없음") }
        return String(localized: "복사한 항목 없음")
    }

    private func triggerCopy(_ id: UUID) {
        onAction(.copy(id))
        withAnimation(easeOutAnim(0.15)) { model.clipboardCopiedID = id }
        copiedResetWork?.cancel()
        let work = DispatchWorkItem {
            withAnimation(easeOutAnim(0.18)) {
                if model.clipboardCopiedID == id { model.clipboardCopiedID = nil }
            }
        }
        copiedResetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    private func triggerSave(_ id: UUID) {
        onAction(.save(id))
        withAnimation(easeOutAnim(0.15)) { model.clipboardSavedID = id }
        savedResetWork?.cancel()
        let work = DispatchWorkItem {
            withAnimation(easeOutAnim(0.18)) {
                if model.clipboardSavedID == id { model.clipboardSavedID = nil }
            }
        }
        savedResetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }
}

// MARK: - 단일 Animatable 진행도 히어로 오버레이 (이미지 안 1 동적 확장 & 2줄 초과 텍스트·링크 공통)

private struct ClipboardHeroOverlay: View, Animatable {
    var progress: CGFloat
    let settled: Bool
    let entry: ClipboardEntry
    let image: NSImage?
    let basePanelSize: CGSize
    let targetPanelSize: CGSize
    let outerBox: CGRect
    let sourceRect: CGRect
    let targetSize: CGSize
    let targetMidY: CGFloat
    let hasSource: Bool
    let scrollable: Bool
    let scrollContentHeight: CGFloat
    let cardRadius: CGFloat
    let sourceCorner: CGFloat
    let targetCorner: CGFloat
    let onDragStart: () -> Void

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }

    var body: some View {
        let p = max(0, min(1, progress))
        let isImage = entry.kind == .image
        let curPanelW = lerp(basePanelSize.width, targetPanelSize.width, p)
        let curPanelH = lerp(basePanelSize.height, targetPanelSize.height, p)
        let w = lerp(sourceRect.width, targetSize.width, p)
        let h = lerp(sourceRect.height, targetSize.height, p)
        let srcOffsetX = sourceRect.midX - basePanelSize.width / 2
        let offsetX = lerp(srcOffsetX, 0, p)
        let cy = lerp(sourceRect.midY, targetMidY, p)
        let corner = lerp(sourceCorner, targetCorner, p)

        ZStack(alignment: .top) {
            // 텍스트·링크 미리보기 배경 상자(이미지는 회색 외곽 박스 없이 검정 노치 바탕 그대로)
            if !isImage {
                RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                    .fill(DashboardLook.listCard)
                    .frame(width: outerBox.width, height: outerBox.height)
                    .offset(y: outerBox.minY)
                    .opacity(Double(p))
                    .allowsHitTesting(false)
            }

            if isImage {
                imageHero(w: w, h: h, offsetX: offsetX, cy: cy, corner: corner, p: p)
            } else {
                textHero(w: w, h: h, offsetX: offsetX, cy: cy, corner: corner, p: p)
            }
        }
        .frame(width: curPanelW, height: curPanelH, alignment: .top)
    }

    private func imageHero(w: CGFloat, h: CGFloat, offsetX: CGFloat, cy: CGFloat, corner: CGFloat, p: CGFloat) -> some View {
        let fillScale = max(w / max(targetSize.width, 1), h / max(targetSize.height, 1))
        return ZStack(alignment: scrollable ? .top : .center) {
            Color(white: 0.08)
            if let image {
                if scrollable && settled {
                    ScrollView(.vertical, showsIndicators: false) {
                        Image(nsImage: image)
                            .resizable()
                            .frame(width: targetSize.width, height: scrollContentHeight)
                    }
                    .scrollContentBackground(.hidden)
                    .transition(.identity)
                } else if scrollable {
                    Image(nsImage: image)
                        .resizable()
                        .frame(width: targetSize.width, height: scrollContentHeight)
                        .scaleEffect(w / max(targetSize.width, 1), anchor: .top)
                } else {
                    Image(nsImage: image)
                        .resizable()
                        .frame(width: targetSize.width, height: targetSize.height)
                        .scaleEffect(fillScale)
                }
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 24))
                    .foregroundStyle(Color.white.opacity(0.3))
            }
        }
        .frame(width: w, height: h, alignment: scrollable ? .top : .center)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(DashboardLook.artworkStroke, lineWidth: 0.5)
        )
        .opacity(hasSource ? 1 : Double(p))
        .offset(x: offsetX, y: cy - h / 2)
        .contentShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .onDrag {
            onDragStart()
            return clipboardDragProvider(for: entry)
        } preview: {
            ClipboardImageThumb(entry: entry, radius: sourceCorner)
        }
        .allowsHitTesting(settled)
    }

    /// 2줄 초과 텍스트·링크 히어로:
    /// - 시작(p=0)은 카드 안 `innerContentBox`와 픽셀 단위로 같은 2줄 미리보기(`HeroPreviewText`)를 보이고,
    ///   열리고 닫히는 도중(p 0.12~0.50) 전체 본문(`HeroFullText`)으로 부드럽게 교차 전환해 복귀 시 튐을 없앤다.
    /// - 두 텍스트 레이어를 Equatable 뷰로 분리해 매 프레임 CoreText 재조판을 막고,
    ///   확대가 완전히 끝난 뒤(settled)에만 ScrollView를 얹는다.
    private func textHero(w: CGFloat, h: CGFloat, offsetX: CGFloat, cy: CGFloat, corner: CGFloat, p: CGFloat) -> some View {
        let textMix = Double(max(0, min(1, (p - 0.12) / 0.38)))
        let isTextKind = entry.kind == .text
        let fullText = entry.text ?? entry.previewText

        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(Color.black.opacity(0.28))

            // 카드 안 2줄 미리보기와 완전히 같은 레이아웃(p=0에서 1:1 일치)
            HeroPreviewText(
                entryID: entry.id,
                previewText: entry.previewText,
                isTextKind: isTextKind,
                width: sourceRect.width
            )
            .equatable()
            .opacity(1 - textMix)

            // 전체 본문(모핑 중엔 정적 Equatable 뷰로만 클립해 재조판 없음)
            HeroFullText(
                entryID: entry.id,
                text: String(fullText.prefix(2400)),
                isTextKind: isTextKind,
                width: targetSize.width,
                height: targetSize.height
            )
            .equatable()
            .opacity(settled ? 0 : textMix)

            // 확대가 끝난 뒤에만 스크롤 허용(전환 중엔 존재하지 않아 깜빡임·끊김 없음)
            if settled {
                ScrollView(.vertical, showsIndicators: false) {
                    Text(verbatim: fullText)
                        .font(.system(size: DashboardLook.bodySize, weight: isTextKind ? .regular : .medium))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(width: targetSize.width, alignment: .topLeading)
                }
                .scrollContentBackground(.hidden)
                .transition(.identity)
            }
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .opacity(hasSource ? 1 : Double(p))
        .offset(x: offsetX, y: cy - h / 2)
        .allowsHitTesting(settled)
    }
}

private struct HeroPreviewText: View, Equatable {
    let entryID: UUID
    let previewText: String
    let isTextKind: Bool
    let width: CGFloat

    var body: some View {
        Text(verbatim: previewText)
            .font(.system(size: DashboardLook.bodySize, weight: isTextKind ? .regular : .medium))
            .foregroundStyle(Color.white.opacity(0.9))
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(width: width, alignment: .topLeading)
    }
}

private struct HeroFullText: View, Equatable {
    let entryID: UUID
    let text: String
    let isTextKind: Bool
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: DashboardLook.bodySize, weight: isTextKind ? .regular : .medium))
            .foregroundStyle(Color.white.opacity(0.92))
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(width: width, height: height, alignment: .topLeading)
            .clipped()
    }
}

private struct ClipboardHeroBottomBar: View, Equatable {
    let entry: ClipboardEntry
    let copied: Bool
    let saved: Bool
    let width: CGFloat
    let onCopy: () -> Void
    let onSave: (() -> Void)?
    let onPin: () -> Void
    let onDelete: () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.entry == rhs.entry && lhs.copied == rhs.copied && lhs.saved == rhs.saved
            && lhs.width == rhs.width && (lhs.onSave != nil) == (rhs.onSave != nil)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            HStack(spacing: 6) {
                if entry.kind != .image, let b = entry.sourceBundle, !b.isEmpty {
                    Image(nsImage: appIcon(b)).resizable().frame(width: 16, height: 16)
                } else {
                    Image(systemName: entry.kind.symbol)
                        .font(.system(size: DashboardLook.headerSize, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .frame(width: 16, height: 16)
                }
                Text(verbatim: entry.kind == .image ? entry.imageTitle : (entry.sourceApp ?? entry.kind.label))
                    .font(.system(size: DashboardLook.bodySize, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                Text(verbatim: "\(ClipboardLogic.timeString(entry.date))   \(ClipboardLogic.byteString(entry.byteSize))")
                    .font(.system(size: DashboardLook.captionSize))
                    .foregroundStyle(Color.white.opacity(0.45))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            ClipboardSecondaryButtons(pinned: entry.pinned, onPin: onPin, onDelete: onDelete)
            HStack(spacing: 4) {
                if let onSave {
                    ClipboardSaveButton(saved: saved, action: onSave)
                }
                ClipboardCopyButton(copied: copied, action: onCopy)
            }
        }
        .frame(width: width, height: DashboardLook.roundButton)
    }
}

// MARK: - 카드 한 개 (클릭 포커스 없이 호버만 인식, 동심원 여백 8pt: 안쪽 반지름 = cardRadius - 8)

private struct ClipboardCardRow: View {
    let entry: ClipboardEntry
    let expandable: Bool
    let highlighted: Bool
    let copied: Bool
    let saved: Bool
    let isNew: Bool
    let hideHeroSource: Bool
    let onHoverChange: (Bool) -> Void
    let onPreview: () -> Void
    let onCopy: () -> Void
    let onSave: () -> Void
    let onPin: () -> Void
    let onDelete: () -> Void
    let onDragStart: () -> Void
    @Environment(\.cardRadius) private var cardRadius
    @State private var hoverInner = false

    private var innerR: CGFloat { DashboardLook.innerRadius(cardRadius) }
    private var metaLine: String {
        "\(ClipboardLogic.timeString(entry.date))   \(ClipboardLogic.byteString(entry.byteSize))"
    }

    /// 시각과 용량 줄. 새로 복사한 항목은 시각 앞에 파란 점을 찍는다.
    private var metaRow: some View {
        HStack(spacing: 5) {
            if isNew {
                Circle().fill(DashboardLook.newDot)
                    .frame(width: DashboardLook.newDotSize, height: DashboardLook.newDotSize)
                    .accessibilityLabel(Text("새로 복사됨"))
            }
            Text(verbatim: metaLine)
                .font(.system(size: DashboardLook.captionSize))
                .foregroundStyle(Color.white.opacity(0.45))
                .lineLimit(1)
        }
    }

    var body: some View {
        Group {
            if entry.kind == .image {
                imageBody
            } else {
                contentBody
            }
        }
        .padding(DashboardLook.cardInset)
        .background(
            RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                .fill(highlighted ? Color(white: 0.16) : DashboardLook.listCard)
        )
        .contentShape(RoundedRectangle(cornerRadius: cardRadius, style: .continuous))
        .onHover { h in
            withAnimation(easeOutAnim(0.15)) { onHoverChange(h) }
        }
    }

    private var imageBody: some View {
        HStack(alignment: .center, spacing: DashboardLook.itemGap) {
            ClipboardImageThumb(entry: entry, radius: innerR)
                .opacity(hideHeroSource ? 0 : 1)
                .background(GeometryReader { g in
                    Color.clear.preference(key: ClipboardHeroFramesKey.self,
                                           value: [entry.id: g.frame(in: .named("clipboardList"))])
                })
                .contentShape(RoundedRectangle(cornerRadius: innerR, style: .continuous))
                .onTapGesture { onPreview() }
                .onDrag {
                    onDragStart()
                    return clipboardDragProvider(for: entry)
                } preview: {
                    ClipboardImageThumb(entry: entry, radius: innerR)
                }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: "photo")
                        .font(.system(size: DashboardLook.headerSize, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .frame(width: 16, height: 16)
                    Text(verbatim: entry.imageTitle)
                        .font(.system(size: DashboardLook.titleSize, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                }
                if !entry.resolutionText.isEmpty {
                    Text(verbatim: entry.resolutionText)
                        .font(.system(size: DashboardLook.headerSize))
                        .foregroundStyle(Color.white.opacity(0.6))
                }
                Spacer(minLength: 0)
                metaRow
            }
            .padding(.vertical, 2)
            .frame(height: 76, alignment: .topLeading)
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 0) {
                HStack(spacing: 4) {
                    ClipboardSaveButton(saved: saved, action: onSave)
                    ClipboardCopyButton(copied: copied, action: onCopy)
                }
                Spacer(minLength: 0)
                ClipboardSecondaryButtons(pinned: entry.pinned, onPin: onPin, onDelete: onDelete)
            }
            .frame(height: 76)
        }
    }

    private var contentBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                // 종류별 심볼은 복사 내용 박스 바깥 좌측에 분리해 둔다
                Image(systemName: entry.kind.symbol)
                    .font(.system(size: DashboardLook.bodySize, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .frame(width: 22, height: DashboardLook.roundButton)
                if entry.kind == .file {
                    innerContentBox
                        .onDrag {
                            onDragStart()
                            return clipboardDragProvider(for: entry)
                        }
                } else if expandable {
                    innerContentBox
                        .opacity(hideHeroSource ? 0 : 1)
                        .background(GeometryReader { g in
                            Color.clear.preference(key: ClipboardHeroFramesKey.self,
                                                   value: [entry.id: g.frame(in: .named("clipboardList"))])
                        })
                        .contentShape(RoundedRectangle(cornerRadius: innerR, style: .continuous))
                        .onHover { h in withAnimation(easeOutAnim(0.12)) { hoverInner = h } }
                        .onTapGesture { onPreview() }
                } else {
                    innerContentBox
                }
                ClipboardCopyButton(copied: copied, action: onCopy)
            }
            HStack(alignment: .bottom) {
                metaRow
                Spacer()
                ClipboardSecondaryButtons(pinned: entry.pinned, onPin: onPin, onDelete: onDelete)
            }
            .padding(.leading, 4)
        }
    }

    /// 텍스트·링크·파일의 복사 내용 영역(심볼 없이 내용만, 카드와 동심원: cardRadius − 8)
    private var innerContentBox: some View {
        HStack(alignment: entry.kind == .file ? .center : .top, spacing: 8) {
            Text(verbatim: entry.previewText)
                .font(.system(size: DashboardLook.bodySize, weight: entry.kind == .text ? .regular : .medium))
                .foregroundStyle(Color.white.opacity(0.9))
                .lineLimit(entry.kind == .file ? 1 : 2)
                .fixedSize(horizontal: false, vertical: true)
            if entry.kind == .file, entry.extraFileCount > 0 {
                Text(verbatim: "+\(entry.extraFileCount)")
                    .font(.system(size: DashboardLook.captionSize, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: DashboardLook.roundButton, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: innerR, style: .continuous).fill(Color.black.opacity(hoverInner ? 0.38 : 0.28)))
    }
}

// MARK: - 썸네일, 드래그, 버튼

private func clipboardDragProvider(for entry: ClipboardEntry) -> NSItemProvider {
    if let url = ClipboardFeature.sharedStore.dragURL(for: entry) {
        return NSItemProvider(contentsOf: url) ?? NSItemProvider(object: url as NSURL)
    }
    if entry.kind == .image, let img = ClipboardFeature.sharedStore.image(for: entry) {
        return NSItemProvider(object: img)
    }
    return NSItemProvider()
}

private struct ClipboardImageThumb: View {
    let entry: ClipboardEntry
    let radius: CGFloat
    @State private var thumb: NSImage?

    var body: some View {
        let shown = thumb ?? ClipboardFeature.sharedStore.cachedThumb(for: entry)
        ZStack {
            Color(white: 0.08)
            if let img = shown {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 18))
                    .foregroundStyle(Color.white.opacity(0.3))
            }
        }
        .frame(width: 132, height: 76)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(DashboardLook.artworkStroke, lineWidth: 0.5))
        .onAppear {
            guard shown == nil else { return }
            ClipboardFeature.sharedStore.loadThumb(for: entry) { img in thumb = img }
        }
    }
}

/// 우상단 이미지 저장 버튼(32×32, 복사 버튼 좌측): 평소엔 배경 없이 기호만, 마우스를 올리면 원형 배경
private struct ClipboardSaveButton: View {
    let saved: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: saved ? "checkmark" : "square.and.arrow.down")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(saved ? TimerLook.tint : Color.white.opacity(hovering ? 1 : 0.72))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: DashboardLook.roundButton, height: DashboardLook.roundButton)
                .contentShape(Circle())
        }
        .buttonStyle(ControlButtonStyle(hovering: hovering))
        .accessibilityLabel(Text("저장"))
        .onHover { h in withAnimation(easeOutAnim(0.15)) { hovering = h } }
    }
}

/// 우상단 복사 버튼(32×32): 평소엔 배경 없이 기호만, 마우스를 올리면 원형 배경(ControlButtonStyle 동일)
private struct ClipboardCopyButton: View {
    let copied: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: copied ? "checkmark" : "square.on.square")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(copied ? TimerLook.tint : Color.white.opacity(hovering ? 1 : 0.72))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: DashboardLook.roundButton, height: DashboardLook.roundButton)
                .contentShape(Circle())
        }
        .buttonStyle(ControlButtonStyle(hovering: hovering))
        .accessibilityLabel(Text("복사"))
        .onHover { h in withAnimation(easeOutAnim(0.15)) { hovering = h } }
    }
}

/// 클립보드 위쪽 줄 오른쪽 끝의 닫기(×) 버튼(제어 센터 버튼과 같은 크기·호버 원형 배경)
struct ClipboardCloseButton: View {
    let size: CGFloat
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(hovering ? 1 : 0.72))
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(ControlButtonStyle(hovering: hovering))
        .accessibilityLabel(Text("닫기"))
        .onHover { h in withAnimation(easeOutAnim(0.15)) { hovering = h } }
    }
}

/// 클립보드 탭 메뉴 아래의 탭별 지우기 버튼(ClearAllButton과 같은 CapsuleHoverStyle)
struct ClipboardClearButton: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: DashboardLook.captionSize, weight: .medium))
                .foregroundStyle(Color.white.opacity(hovering ? 0.95 : 0.7))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .contentShape(Capsule())
        }
        .buttonStyle(CapsuleHoverStyle(hovering: hovering))
        .onHover { h in withAnimation(easeOutAnim(0.15)) { hovering = h } }
    }
}

/// 우하단 고정(핀)과 삭제(×) 버튼: 평소엔 배경 없이 기호만, 마우스를 올리면 원형 배경
private struct ClipboardSecondaryButtons: View {
    let pinned: Bool
    let onPin: () -> Void
    let onDelete: () -> Void
    @State private var hoverPin = false
    @State private var hoverDelete = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onPin) {
                Image(systemName: pinned ? "pin.fill" : "pin")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(pinned ? TimerLook.tint : Color.white.opacity(hoverPin ? 0.9 : 0.4))
                    .frame(width: 22, height: 22)
                    .contentShape(Circle())
            }
            .buttonStyle(ControlButtonStyle(hovering: hoverPin))
            .accessibilityLabel(Text(pinned ? "고정 해제" : "고정"))
            .onHover { h in withAnimation(easeOutAnim(0.15)) { hoverPin = h } }

            Button(action: onDelete) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.white.opacity(hoverDelete ? 0.95 : 0.45))
                    .frame(width: 22, height: 22)
                    .contentShape(Circle())
            }
            .buttonStyle(ControlButtonStyle(hovering: hoverDelete))
            .accessibilityLabel(Text("삭제"))
            .onHover { h in withAnimation(easeOutAnim(0.15)) { hoverDelete = h } }
        }
    }
}
