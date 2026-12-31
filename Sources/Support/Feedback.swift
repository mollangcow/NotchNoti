// Feedback.swift: 피드백 보내기. 브라우저에서 구글 설문을 열고, 앱 버전, macOS 버전, 언어만 미리 채운다.
// 설문 주소는 build.sh의 NNFeedbackFormURL에 둔다(구글 설문의 "미리 채워진 링크": 앱 정보 자리에 APPINFO, 종류에 "버그 제보").
// 주소가 비어 있으면 GitHub 새 이슈를 연다.

import Cocoa

enum Feedback {
    static func open() {
        let form = Bundle.main.infoDictionary?["NNFeedbackFormURL"] as? String ?? ""
        guard let url = url(form: form, info: info) else { return }
        log("피드백: \(form.isEmpty ? "GitHub 이슈" : "설문") 열기")
        NSWorkspace.shared.open(url)
    }

    /// "NotchNoti 1.40, macOS 27.3, ko"
    static var info: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let app = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        return "NotchNoti \(app), macOS \(v.majorVersion).\(v.minorVersion), \(AppLanguage.code)"
    }

    /// 설문의 앱 정보만 채운다. 종류는 사용자가 고르게 비운다.
    static func url(form: String, info: String) -> URL? {
        guard !form.isEmpty else {
            var c = URLComponents(string: "https://github.com/mollangcow/NotchNoti/issues/new")
            c?.queryItems = [URLQueryItem(name: "body", value: "\n\n---\n\(info)")]
            return c?.url
        }
        guard var c = URLComponents(string: form), c.scheme == "https", c.host == "docs.google.com" else { return nil }
        // 구글이 만든 주소는 빈칸을 +로 적는다
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%20")
        c.queryItems = c.queryItems?.compactMap { q in
            if q.name.hasPrefix("entry."), q.value != "APPINFO" { return nil }
            return q.value == "APPINFO" ? URLQueryItem(name: q.name, value: info) : q
        }
        return c.url
    }
}
