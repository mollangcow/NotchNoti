// DisplayChoice.swift: 노치와 알림을 띄울 화면 고르기(설정값과 규칙)

import Cocoa

/// 화면마다 알림이 뜨는 방식(2026-12-29 상우님 요청)
enum NotiStyle: String, CaseIterable, Identifiable {
    /// inline: 노치 줄 한 줄, peek: 살짝 펼쳐 본문 두 줄까지, off: 띄우지 않고 알림 센터 목록에만
    case inline, peek, off
    var id: Self { self }
    var label: String {
        switch self {
        case .inline: return String(localized: "인라인")
        case .peek: return String(localized: "살짝 펼침")
        case .off: return String(localized: "끔")
        }
    }
}

// MARK: - 화면 정보

/// 노치를 띄울 화면(2026-12-29 상우님: 내장 화면은 늘 켜고, 외장 모니터는 하나씩 켜고 끈다)
struct DisplayChoice: Equatable {
    /// 연결한 적이 있는 외장 모니터의 켬/끔(화면 ID → 켬). 뽑았다 다시 꽂아도 그대로다.
    var external: [String: Bool] = [:]
    /// 처음 연결한 모니터에도 띄울지
    var newOn = false

    func isOn(_ id: String, builtin: Bool) -> Bool { builtin || (external[id] ?? newOn) }

    /// 노치를 띄울 화면 ID(내장 화면 먼저). 켠 화면이 하나도 없으면(맥북을 덮음, 내장 화면이 없는 맥) fallback 하나.
    func targets(_ screens: [(id: String, builtin: Bool)], fallback: String) -> [String] {
        let on = screens.filter { isOn($0.id, builtin: $0.builtin) }
        guard !on.isEmpty else { return [fallback] }
        return on.filter(\.builtin).map(\.id) + on.filter { !$0.builtin }.map(\.id)
    }

    /// 노치를 띄운 화면(shown) 가운데 알림을 띄울 화면(2026-12-29 상우님 요청). 고른 화면이 지금 하나도 없으면(모니터를 뽑음,
    /// 디스플레이 설정에서 끔) 알림을 놓치지 않게 첫 화면(내장 화면 먼저)에 띄운다.
    static func notiTargets(_ shown: [String], off: Set<String>) -> [String] {
        let on = shown.filter { !off.contains($0) }
        return on.isEmpty ? Array(shown.prefix(1)) : on
    }
    /// 화면 하나의 알림을 켜거나 끈 뒤의 끈 화면 목록. 지금 없는 화면의 선택은 그대로 둔다.
    static func notiOff(_ shown: [String], off: Set<String>, setting id: String, on: Bool) -> Set<String> {
        var chosen = Set(notiTargets(shown, off: off))
        if on { chosen.insert(id) } else { chosen.remove(id) }
        return off.subtracting(shown).union(Set(shown).subtracting(chosen))
    }

    /// 개발용 --display-mode <builtin|all>이 있으면 설정보다 우선한다. 데모와 점검은 사용자 설정과 연결된 모니터에 따라
    /// 달라지지 않게 늘 화면 하나에만 띄운다(2026-12-29: 모니터 세 대에 모두 떠 점검이 느리고 서로 겹쳤다).
    static let forced: DisplayChoice? = {
        switch LaunchOptions.displayMode.first {
        case "builtin": return DisplayChoice()
        case "all": return DisplayChoice(newOn: true)
        default: return demoMode ? DisplayChoice() : nil
        }
    }()
    static var current: DisplayChoice { forced ?? stored { UserDefaults.standard.object(forKey: $0) } }

    /// 저장된 값. 아직 없으면(v1.32까지에서 올라옴, 새로 설치) 예전 표시 방식(내장, 선택, 전체)에서 만든다.
    /// 예전 설정의 저장 이름은 여기에서만 쓴다.
    static func stored(_ read: (String) -> Any?) -> DisplayChoice {
        if let e = read(SettingKey.displayExternal.rawValue) as? [String: Bool] {
            return DisplayChoice(external: e, newOn: read(SettingKey.displayNewOn.rawValue) as? Bool ?? false)
        }
        switch read("display.mode") as? String {
        case "all": return DisplayChoice(newOn: true)
        case "selected":
            guard let id = read("display.screen") as? String, !id.isEmpty else { return DisplayChoice() }
            return DisplayChoice(external: [id: true])
        default: return DisplayChoice()
        }
    }
}
