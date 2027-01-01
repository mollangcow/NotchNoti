// NotchController+Clipboard.swift: 노치 제어 중 클립보드 패널(열고 닫기, 키보드 탐색, 드래그 유지)

import Cocoa
import SwiftUI

extension NotchController {
    // MARK: 클립보드 패널

    func updateClipboard(_ items: [ClipboardEntry]) {
        guard model.clipboardItems != items else { return }
        if model.clipboardMode {
            withAnimation(groupAnim) {
                model.clipboardItems = items
                model.syncClipboardSelection()
            }
        } else {
            model.clipboardItems = items
            model.syncClipboardSelection()
        }
    }

    func openClipboard() {
        guard !model.clipboardMode, !calculatorOpen else { return }
        openWork?.cancel(); closeWork?.cancel()
        if model.emojiMode { closeEmoji() }
        // 단축키로 연 알림 센터의 감시는 거둔다(Esc는 클립보드 패널이 직접 받는다)
        clipboardDirect = !model.dashboard
        endDashboardByKey()
        let needRebuild = !model.clipboardQuery.isEmpty || (model.clipboardSections.isEmpty && !model.clipboardItems.isEmpty)
        model.clipboardQuery = ""
        model.clipboardCopiedID = nil
        model.clipboardSavedID = nil
        model.clipboardPreviewID = nil
        model.clipboardPressInPreview = false
        model.clipboardHeroEntry = nil
        model.clipboardHeroExpanded = false
        model.clipboardSeenAt = AppSettings.clipboardSeenAt
        if needRebuild { model.rebuildClipboardCache() }
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            appBeforeEmoji = front
        }
        withAnimation(model.style.dashAnim) {
            model.controlCenterExpanded = false
            model.clipboardMode = true
            model.dashboard = true
        }
        // SwiftUI가 ClipboardPanelView를 마운트하고 하위 AppKit 뷰를 다크·투명 처리한 다음 틱에 키 창으로 전환한다
        // (마운트 전에 makeKey를 부르면 알림 센터 쪽 AppKit 뷰에 포커스·재그리기가 걸릴 수 있다)
        clipboardMakeKeyWork?.cancel()
        let keyWork = DispatchWorkItem { [weak self] in
            guard let self, self.model.clipboardMode else { return }
            (self.panel.contentView as? FirstMouseHostingView<NotchView>)?.sanitizeDarkSubtree()
            self.panel.allowKey = true
            self.panel.makeKey()
        }
        clipboardMakeKeyWork = keyWork
        DispatchQueue.main.async(execute: keyWork)
        installClipboardMonitors()
        log("클립보드 패널 열림(\(model.clipboardItems.count)개)")
    }

    /// backToDashboard: true면 알림 센터로 돌아가고, false면 패널 전체를 닫는다
    func closeClipboard(backToDashboard: Bool) {
        guard model.clipboardMode else { return }
        AppSettings.clipboardSeenAt = Date()
        removeClipboardMonitors()
        clipboardDragging = false
        clipboardCopiedWork?.cancel()
        clipboardMakeKeyWork?.cancel()
        clipboardMakeKeyWork = nil
        model.clipboardCopiedID = nil
        model.clipboardSavedID = nil
        model.clipboardPreviewID = nil
        if backToDashboard, !clipboardDirect {
            withAnimation(model.style.dashAnim) {
                model.clipboardHeroExpanded = false
                model.clipboardHeroEntry = nil
                model.clipboardMode = false
            }
        } else {
            withAnimation(model.style.dashCloseAnim) {
                model.clipboardHeroExpanded = false
                model.clipboardHeroEntry = nil
                model.dashboard = false
                model.clipboardMode = false
            }
            refresh()
        }
        // keyTrampoline 창 조작이 닫힘 애니메이션(dashAnim 0.42초) 도중에 끼어들지 않도록 완전히 끝난 뒤에 포커스를 돌려준다
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.46) { [weak self] in
            guard let self, !self.model.clipboardMode, !self.model.emojiMode else { return }
            self.releaseKey()
        }
    }

    func handleClipboard(_ action: ClipboardAction) {
        switch action {
        case .back:
            if model.clipboardPreviewID != nil {
                model.clipboardPreviewID = nil
            } else {
                closeClipboard(backToDashboard: true)
            }
        case .close:
            closeClipboard(backToDashboard: true)
        case .dragging(let on):
            setClipboardDragging(on)
        case .copy, .save, .togglePin, .delete, .clear:
            onEvent(.clipboard(action))
        }
    }

    private func setClipboardDragging(_ on: Bool) {
        clipboardDragging = on
        if let m = clipboardDragEndMonitor { NSEvent.removeMonitor(m); clipboardDragEndMonitor = nil }
        guard on else { return }
        clipboardDragEndMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
            guard let self else { return }
            self.clipboardDragging = false
            if let m = self.clipboardDragEndMonitor { NSEvent.removeMonitor(m); self.clipboardDragEndMonitor = nil }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.clipboardDragging else { return }
            self.clipboardDragging = false
            if let m = self.clipboardDragEndMonitor { NSEvent.removeMonitor(m); self.clipboardDragEndMonitor = nil }
        }
    }

    private func installClipboardMonitors() {
        removeClipboardMonitors()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, !self.clipboardDragging else { return }
            self.closeClipboard(backToDashboard: false)
        }
        clipboardKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] e in
            guard let self, self.model.clipboardMode, e.window === self.panel else { return e }
            return self.handleClipboardKey(e) ? nil : e
        }
        // 히어로 확대·축소 애니메이션 중이나 onDrag·ScrollView 위에서도 클릭이 씹히지 않도록 AppKit 이벤트로 직접 닫기를 처리한다
        clipboardClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] e in
            guard let self, self.model.clipboardMode, e.window === self.panel else { return e }
            self.handleHeroClick(e)
            return e
        }
    }

    private func removeClipboardMonitors() {
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m); outsideClickMonitor = nil }
        if let m = clipboardKeyMonitor { NSEvent.removeMonitor(m); clipboardKeyMonitor = nil }
        if let m = clipboardClickMonitor { NSEvent.removeMonitor(m); clipboardClickMonitor = nil }
        if let m = clipboardDragEndMonitor { NSEvent.removeMonitor(m); clipboardDragEndMonitor = nil }
        heroClickDown = nil
    }

    /// 히어로 미리보기 본문 영역 클릭 감지: 헤더와 하단 액션 바를 제외한 영역에서 8pt 이내로 눌렀다 떼면
    /// 애니메이션 진행 중이든 완료 후든 즉시 미리보기를 닫는다(드래그·버튼·스크롤은 그대로 통과).
    private func handleHeroClick(_ e: NSEvent) {
        if e.type == .leftMouseDown {
            model.clipboardPressInPreview = model.clipboardPreviewID != nil
            if let pid = model.clipboardPreviewID, isInHeroCloseZone(e.locationInWindow) {
                heroClickDown = (e.locationInWindow, pid)
            } else {
                heroClickDown = nil
            }
            return
        }
        guard e.type == .leftMouseUp, let down = heroClickDown else { return }
        heroClickDown = nil
        guard !clipboardDragging, model.clipboardPreviewID == down.previewID else { return }
        let up = e.locationInWindow
        guard hypot(up.x - down.point.x, up.y - down.point.y) <= 8 else { return }
        guard isInHeroCloseZone(up) else { return }
        model.clipboardPreviewID = nil
    }

    func isInHeroCloseZone(_ pt: NSPoint) -> Bool {
        guard let entry = model.clipboardPreviewEntry else { return false }
        let topY = panel.frame.height - model.shapeTopGap
        let headerBottomY = topY - (model.notch.height + model.dashHeaderExtra)
        guard pt.y < headerBottomY else { return false }   // 상단 헤더(< 클립보드, ×) 제외
        let barY: CGFloat
        if entry.kind == .image {
            let h = model.imageHeroMetrics(for: entry).panelSize.height
            barY = h - 8 - DashboardLook.roundButton
        } else {
            let boxH = max(160, model.clipboardContentHeight - DashboardLook.roundButton - DashboardLook.cardGap)
            barY = model.dashPadTop + boxH + DashboardLook.cardGap
        }
        let barTopY = headerBottomY - barY + 4
        let barBottomY = headerBottomY - (barY + DashboardLook.roundButton) - 8
        if pt.y >= barBottomY && pt.y <= barTopY { return false }   // 하단 복사·저장·고정·삭제 바 제외
        return true
    }

    /// 클립보드 패널 키보드 처리: ↑↓ 항목 이동, ←→(검색어 비었을 때)·Tab 탭 전환, Return·⌘C 복사, Esc 닫기.
    /// 이미지 전체 미리보기 중에는 Esc로 목록 복귀, ←→로 이전/다음 이미지, Return·⌘C로 복사한다.
    func handleClipboardKey(_ e: NSEvent) -> Bool {
        let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
        if let preview = model.clipboardPreviewEntry {
            switch e.keyCode {
            case 53, 49:   // Esc, Space: 미리보기 닫고 목록으로
                guard mods.isEmpty else { return false }
                model.clipboardPreviewID = nil
                return true
            case 123, 124:   // ←, →: 이전/다음 이미지
                guard mods.isEmpty else { return false }
                stepImagePreview(from: preview.id, delta: e.keyCode == 124 ? 1 : -1)
                return true
            case 36, 76:   // Return
                guard mods.isEmpty else { return false }
                return copyClipboardItem(preview.id)
            case 8:   // ⌘C
                guard mods == .command else { return false }
                return copyClipboardItem(preview.id)
            default:
                return false
            }
        }
        switch e.keyCode {
        case 126:   // ↑
            guard mods.isEmpty else { return false }
            withAnimation(easeOutAnim(0.14)) { model.moveClipboardSelection(-1) }
            return true
        case 125:   // ↓
            guard mods.isEmpty else { return false }
            withAnimation(easeOutAnim(0.14)) { model.moveClipboardSelection(1) }
            return true
        case 123, 124:   // ←, →
            guard mods.isEmpty, model.clipboardQuery.isEmpty else { return false }
            let delta = e.keyCode == 124 ? 1 : -1
            stepClipboardTabAnimated(delta)
            return true
        case 48:   // Tab / ⇧Tab
            guard mods.isEmpty || mods == .shift else { return false }
            stepClipboardTabAnimated(mods == .shift ? -1 : 1)
            return true
        case 49:   // Space: 검색어가 비어 있고 호버/선택된 항목이 미리보기 가능(이미지 또는 2줄 초과 텍스트·링크)하면 전체 미리보기
            guard mods.isEmpty, model.clipboardQuery.isEmpty,
                  let id = model.clipboardSelectedID,
                  let entry = model.filteredClipboard.first(where: { $0.id == id }),
                  ClipboardLogic.isExpandable(entry) else { return false }
            model.clipboardPreviewID = id
            return true
        case 36, 76:   // Return / Keypad Enter
            guard mods.isEmpty else { return false }
            return copySelectedClipboard()
        case 53:   // Esc
            if !model.clipboardQuery.isEmpty {
                withAnimation(easeOutAnim(0.18)) {
                    model.clipboardQuery = ""
                    model.rebuildClipboardCache()
                }
            } else {
                closeClipboard(backToDashboard: false)
            }
            return true
        case 3:   // ⌘F: 검색창에 포커스
            guard mods == .command else { return false }
            model.clipboardFocusSearchTick &+= 1
            return true
        case 8:   // C
            guard mods == .command else { return false }
            // 검색창에 드래그해 선택한 글자가 있으면 검색어 복사를 그대로 둔다
            if let tv = panel.firstResponder as? NSTextView, tv.selectedRange().length > 0 { return false }
            return copySelectedClipboard()
        default:
            return false
        }
    }

    private func stepImagePreview(from id: UUID, delta: Int) {
        let expandable = model.filteredClipboard.filter { ClipboardLogic.isExpandable($0) }
        guard let i = expandable.firstIndex(where: { $0.id == id }) else { return }
        let next = max(0, min(expandable.count - 1, i + delta))
        guard next != i else { return }
        let target = expandable[next].id
        model.clipboardPreviewID = target
        model.clipboardSelectedID = target
        model.clipboardScrollTick &+= 1
    }

    private func stepClipboardTabAnimated(_ delta: Int) {
        model.clipboardTabForward = delta >= 0
        DispatchQueue.main.async {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32 * animScale)) {
                self.model.stepClipboardTab(delta)
            }
        }
    }

    private func copySelectedClipboard() -> Bool {
        guard let id = model.clipboardSelectedID ?? model.filteredClipboard.first?.id else { return false }
        return copyClipboardItem(id)
    }

    private func copyClipboardItem(_ id: UUID) -> Bool {
        model.clipboardSelectedID = id
        onEvent(.clipboard(.copy(id)))
        withAnimation(easeOutAnim(0.15)) { model.clipboardCopiedID = id }
        clipboardCopiedWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            withAnimation(easeOutAnim(0.18)) {
                if self?.model.clipboardCopiedID == id { self?.model.clipboardCopiedID = nil }
            }
        }
        clipboardCopiedWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
        return true
    }
}
