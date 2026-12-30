// NotchController+Output.swift: 노치 제어 중 소리 출력 기기 메뉴

import Cocoa
import SwiftUI
import Combine
import CoreAudio

extension NotchController {
    // MARK: 소리 출력 기기


    func refreshOutputs() {
        let list = AudioOutput.devices(), cur = AudioOutput.current()
        if list != model.outputs || cur != model.outputID {
            withAnimation(easeOutAnim(0.2)) {
                model.outputs = list
                model.outputID = cur
            }
            log("소리 출력: 기기 \(list.count)개, 지금 \(list.first { $0.id == cur }?.kind ?? "없음")")
        }
    }

    /// 음악 카드의 출력 기기 버튼: 기기 목록 메뉴(지금 기기에 체크), 아래에 사운드 설정 열기
    func showOutputMenu() {
        guard let view = panel.contentView else { return }
        refreshOutputs()
        let menu = NSMenu()
        menuTargets = []
        func add(_ title: String, symbol: String, on: Bool = false, _ run: @escaping () -> Void) {
            let target = MenuAction(run)
            menuTargets.append(target)
            let item = NSMenuItem(title: title, action: #selector(MenuAction.fire), keyEquivalent: "")
            item.target = target
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.state = on ? .on : .off
            menu.addItem(item)
        }
        let header = NSMenuItem(title: String(localized: "소리 출력"), action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for d in model.outputs {
            add(d.name, symbol: d.symbol, on: d.id == model.outputID) { [weak self] in
                if AudioOutput.select(d) { self?.refreshOutputs() }
            }
        }
        menu.addItem(.separator())
        // 아직 연결하지 않은 AirPlay 기기(홈팟 등)는 CoreAudio 목록에 없다. 시스템 출력 선택 창(AVRoutePickerView)은
        // 앱 안 재생기 소리만 옮겨 Mac 출력이 넘어가지 않았고(2026-12-07 사용자 확인), AirPlay 기기의 데이터 소스도
        // macOS 27에서는 읽히지 않는다. 그래서 홈팟을 고를 수 있는 시스템 설정의 사운드 화면을 연다.
        add(String(localized: "사운드 설정 열기…"), symbol: "gearshape") {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") { NSWorkspace.shared.open(url) }
            log("소리 출력: 시스템 설정의 사운드 열기")
        }
        let at = view.convert(panel.mouseLocationOutsideOfEventStream, from: nil)
        outputMenuOpen = true
        menu.popUp(positioning: nil, at: at, in: view)   // 메뉴가 닫힐 때까지 여기서 기다린다
        outputMenuOpen = false
        checkMouse()   // 메뉴를 닫은 자리가 모양 밖이면 이제 닫는다
    }
}
