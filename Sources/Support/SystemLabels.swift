// SystemLabels.swift: 다른 앱(macOS 알림 센터) 화면의 버튼 이름.
//
// 알림 배너의 닫기, 지우기 동작과 버튼 이름은 macOS 언어에 따라 다르다(닫기, Close, 閉じる, 关闭 …).
// 언어를 하나씩 적지 않고, 알림 센터 앱의 문구 표(Localizable.loctable)에서 모든 언어의 이름을 읽어 둔다
// (2026-12-10 일본어 단계에서 확인: 표의 Close, Dismiss, Clear 키). 표를 읽지 못하면 한국어와 영어 이름만 쓴다.

import Foundation

enum SystemLabels {
    /// 알림 배너의 닫기 동작, 닫기 버튼 이름(모든 언어)
    static let close: Set<String> = notificationCenter(["Close", "Dismiss"], fallback: ["닫기", "Close"])   // 번역 안 함: 알림 센터 버튼 이름 맞추기
    /// 알림 센터의 지우기 버튼 이름(모든 언어)
    static let clear: Set<String> = notificationCenter(["Clear"], fallback: ["지우기", "Clear"])   // 번역 안 함: 알림 센터 버튼 이름 맞추기

    private static let tablePath = "/System/Library/CoreServices/NotificationCenter.app/Contents/Resources/Localizable.loctable"

    private static func notificationCenter(_ keys: [String], fallback: Set<String>) -> Set<String> {
        guard let table = NSDictionary(contentsOfFile: tablePath) as? [String: Any] else { return fallback }
        var out = fallback
        for case let strings as [String: Any] in table.values {
            for k in keys { if let v = strings[k] as? String, !v.isEmpty { out.insert(v) } }
        }
        return out
    }
}
