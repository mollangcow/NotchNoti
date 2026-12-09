// AppLanguage.swift: 앱이 쓰는 언어. 따로 고르는 곳 없이 시스템 설정을 따른다(2026-12-09 상우님).
//
// 번역 방식: 코드의 한국어 문구를 그대로 키로 쓴다(Text("…"), String(localized: "…")).
// 언어별 표는 Resources/Localization/<언어>.lproj/Localizable.strings에 두고, 한국어 표는 비워 둔다(키가 그대로 보인다).
// 시스템 언어 목록에서 앱이 지원하는 첫 언어를 고르고, 하나도 없으면 개발 언어인 영어로 보인다(build.sh의
// CFBundleDevelopmentRegion). 앱만 다른 언어로 쓰려면 시스템 설정 → 일반 → 언어 및 지역 → 앱별 설정에서 고른다.
// 빠진 번역은 tools/check-strings.swift(자체 점검 2단계)가 찾는다.

import AppKit

enum AppLanguage {
    /// 앱이 쓰는 언어 코드(ko, en …)
    static let code: String = Bundle.main.preferredLocalizations.first ?? "en"
    static let locale = Locale(identifier: code)

    /// 설정에 보일 언어 이름(그 언어로 쓴 이름: 한국어, English)
    static var name: String {
        (locale.localizedString(forIdentifier: code) ?? code).capitalized(with: locale)
    }

    /// 시스템 설정의 언어 및 지역 화면(앱별 언어를 여기서 고른다)
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension")!

    /// 앱 언어로 쓰는 날짜, 시간 형식. template은 들어갈 항목만 적고(MMMdE: 월, 일, 요일) 순서와 꾸밈은 언어가 정한다.
    /// 한국어는 "12월 30일 (월)", "오후 10:10", 영어는 "Mon, Dec 30", "10:10 PM".
    static func formatter(template: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.setLocalizedDateFormatFromTemplate(template)
        return f
    }

    /// 시스템 이모지 이름표(CoreEmoji)의 언어 폴더 이름
    static var emojiFolder: String {
        switch code {
        case "zh-Hans": return "zh_CN"
        case "zh-Hant": return "zh_TW"
        default: return code
        }
    }
}
