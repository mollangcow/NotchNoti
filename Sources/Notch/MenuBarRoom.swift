// MenuBarRoom.swift: 아일랜드가 메뉴 막대 아이콘과 겹치지 않게 하는 자리 계산(2026-12-29 상우님 요청).
//
// 아일랜드의 오른쪽 끝은 첫 메뉴 막대 아이콘 앞(gap)을 넘지 않고, 더 넓은 자리가 필요하면 왼쪽으로 늘어난다.
// 왼쪽의 앱 메뉴에도 닿으면 폭을 줄인다(글자는 "…"나 흐린 끝으로 줄고, 날짜와 시간은 자리가 날 때까지 숨긴다).
// 모든 표시가 NotchModel의 inlineWidth와 shapeShift 두 값으로 이 규칙을 따른다. 실제 노치는 옮기지
// 않고, 옆 칸이 막히면 양쪽을 접으며(NotchModel.sidesBlocked), 타이머 알약을 둘 자리를 본다(NotchModel.timerPlace).

import Cocoa

/// 아일랜드가 쓸 수 있는 자리: 화면 가운데에서 왼쪽(앱 메뉴 뒤)과 오른쪽(첫 아이콘 앞)까지의 거리
struct BarRoom: Equatable {
    /// 아이콘, 앱 메뉴와 아일랜드 사이 간격
    static let gap: CGFloat = 6
    var left: CGFloat
    var right: CGFloat

    /// 폭 width인 모양(오른쪽에 side만큼 사이드 캡슐이 붙음)을 놓을 자리. minimum보다 좁히지 않는다.
    /// shift: 화면 가운데에서 옮기는 양(왼쪽이 −), fits: minimum으로 줄여도 양쪽에 닿지 않는지
    func place(_ width: CGFloat, side: CGFloat = 0, minimum: CGFloat) -> (width: CGFloat, shift: CGFloat, fits: Bool) {
        guard width / 2 + side > right else { return (width, 0, true) }
        let total = (left + right - side).rounded(.down)
        let w = max(min(width, minimum), min(width, total))
        return (w, (right - side - w / 2).rounded(.down), w <= total)
    }
}

/// 메뉴 막대에서 이미 쓰는 폭: 왼쪽 끝에서 앱 메뉴 끝까지, 첫 아이콘에서 오른쪽 끝까지.
/// 아이콘과 메뉴의 자리는 메뉴 막대가 활성인 화면의 것만 읽히므로, 다른 화면도 양 끝에서 같은 거리로 본다.
struct MenuBarUse: Equatable {
    var menus: CGFloat = 0
    var icons: CGFloat = 0

    func room(screenWidth w: CGFloat) -> BarRoom {
        BarRoom(left: w / 2 - menus - BarRoom.gap, right: w / 2 - icons - BarRoom.gap)
    }

    /// 읽은 자리에서 계산한다(좌표는 모두 손쉬운 사용 좌표). 아이콘을 하나도 못 읽으면(메뉴 막대가 가려짐) nil.
    static func measure(items: [CGRect], menuEnd: CGRect?, screens: [CGRect], last: MenuBarUse?) -> MenuBarUse? {
        func inBar(_ r: CGRect, _ s: CGRect) -> Bool {
            r.midX >= s.minX && r.midX <= s.maxX && r.minY >= s.minY - 1 && r.maxY <= s.minY + 60
        }
        // 아이콘을 숨기는 앱은 아주 넓은 빈 아이콘으로 다른 아이콘을 화면 밖으로 민다. 그런 것은 뺀다.
        let icons = items.filter { $0.width > 0 && $0.width < 400 && $0.height > 0 }
        guard let screen = screens.max(by: { a, b in icons.filter { inBar($0, a) }.count < icons.filter { inBar($0, b) }.count })
        else { return nil }
        // 오른쪽 끝부터 이어진 아이콘만 센다(멀리 떨어진 것은 밀려난 아이콘이다)
        var edge = screen.maxX
        var found = false
        for r in icons.filter({ inBar($0, screen) }).sorted(by: { $0.maxX > $1.maxX }) {
            guard edge - r.maxX < 150 else { break }
            edge = min(edge, r.minX)
            found = true
        }
        guard found else { return nil }
        let menus = menuEnd.flatMap { inBar($0, screen) ? $0.maxX - screen.minX : nil } ?? last?.menus ?? 0
        return MenuBarUse(menus: menus, icons: screen.maxX - edge)
    }
}

/// 메뉴 막대 아이콘과 앱 메뉴의 자리를 손쉬운 사용으로 읽어, 바뀌면 알린다. 앱마다 물어보므로 메인 스레드 밖에서 읽는다.
final class MenuBarWatcher {
    var onChange: (MenuBarUse) -> Void = { _ in }
    private(set) var use: MenuBarUse?
    private let queue = DispatchQueue(label: "notchnoti.menubar", qos: .utility)
    private var busy = false
    /// 아이콘을 둔 앱. 모든 앱에 물으면 오래 걸려서(120개에 2.5초), 평소에는 이 앱들과 새로 켜진 앱에만 묻는다.
    private var owners: Set<pid_t> = []
    private var asked: Set<pid_t> = []
    private var scannedAt = Date.distantPast

    func check() {
        guard !busy, AXIsProcessTrusted() else { return }
        // 화면에 나오지 않는 보조 프로세스는 아이콘이 없다(시스템 아이콘을 그리는 MenuBarAgent만 예외)
        let pids = Set(NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy != .prohibited || $0.bundleIdentifier == "com.apple.MenuBarAgent"
        }.map(\.processIdentifier).filter { $0 > 0 })
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let screens = NSScreen.screens.map(\.frame)
        guard let primary = screens.first else { return }
        let ax = screens.map { CGRect(x: $0.minX, y: primary.height - $0.maxY, width: $0.width, height: $0.height) }
        // 켜진 뒤 늦게 아이콘을 만드는 앱도 있어 1분마다 모두 다시 묻는다
        if Date().timeIntervalSince(scannedAt) > 60 { asked = []; scannedAt = Date() }
        owners.formIntersection(pids)
        let ask = owners.union(pids.subtracting(asked))
        asked = pids
        let last = use
        busy = true
        queue.async { [weak self] in
            var items: [CGRect] = [], found: Set<pid_t> = []
            for pid in ask {
                let app = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(app, 0.2)
                guard let bar = attr(app, "AXExtrasMenuBar"), CFGetTypeID(bar) == AXUIElementGetTypeID() else { continue }
                found.insert(pid)
                items += children(bar as! AXUIElement).compactMap { frame($0) }
            }
            var end: CGRect?
            if let front {
                let app = AXUIElementCreateApplication(front)
                AXUIElementSetMessagingTimeout(app, 0.2)
                if let bar = attr(app, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() {
                    end = children(bar as! AXUIElement).last.flatMap { frame($0) }
                }
            }
            let next = MenuBarUse.measure(items: items, menuEnd: end, screens: ax, last: last)
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                self.owners = found
                guard let next, next != self.use else { return }
                self.use = next
                self.onChange(next)
            }
        }
    }
}
