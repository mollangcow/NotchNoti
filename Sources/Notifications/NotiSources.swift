// NotiSources.swift: 어느 앱의 알림을 노치에 띄울지와, 배너의 앱 이름으로 앱(번들 ID)을 알아보기

import Cocoa

// MARK: - 받을 앱

/// 알림을 받을 앱을 정하는 곳. 카카오톡과 디스코드(고정 대상)는 늘 알아보고, "모든 앱 알림"을 켜면 그 밖의 앱도 받는다.
/// 시스템 알림(Apple 앱의 알림. 메시지, Mail, FaceTime은 빼고)은 놓치면 곤란한 것(배터리, 캘린더, 미리 알림)이 많아
/// 원래 배너를 그대로 둔다(2026-12-21 상우님 결정).
enum NotiSources {
    /// 메신저처럼 쓰는 Apple 앱. 시스템 알림으로 보지 않고 그 밖의 앱처럼 받는다.
    static let appleMessengers: Set<String> = ["com.apple.mobilesms", "com.apple.mail", "com.apple.facetime"]

    static func isSystem(_ bundle: String) -> Bool {
        let b = bundle.lowercased()
        return b.hasPrefix("com.apple.") && !appleMessengers.contains(b)
    }

    /// 고정 대상(카카오톡, 디스코드, 개발용 --target-bundle)인지
    static func isFixed(_ bundle: String) -> Bool {
        let b = bundle.lowercased()
        return targets.contains { !$0.bundleID.isEmpty && $0.bundleID.lowercased() == b }
    }

    static var allAppsOn: Bool { AppSettings.isOn(.notiAllApps, default: false) }

    /// 설정에서 끈 그 밖의 앱(번들 ID 소문자). UserDefaults에서 읽으므로 어느 스레드에서 불러도 된다.
    static var disabledApps: Set<String> {
        Set((UserDefaults.standard.stringArray(forKey: SettingKey.notiDisabledApps.rawValue) ?? []).map { $0.lowercased() })
    }

    /// 조용한 앱(번들 ID 소문자): 알림 센터 목록 맨 아래에 흐린 한 줄로 접어 둔다(2026-12-21 상우님 요청, 시놀로지 파일 갱신 알림).
    /// 노치 인라인과 원래 배너는 다른 알림과 같은 규칙을 따른다.
    static var quietApps: Set<String> {
        Set((UserDefaults.standard.stringArray(forKey: SettingKey.notiQuietApps.rawValue) ?? []).map { $0.lowercased() })
    }
    static func isQuiet(_ bundle: String) -> Bool { quietApps.contains(bundle.lowercased()) }

    /// 이 앱의 알림을 노치에 띄울지
    static func accepts(_ bundle: String) -> Bool {
        let b = bundle.lowercased()
        switch AppSettings.appKey(b) {
        case "kakao": return AppSettings.isOn(.kakaoOn)
        case "discord": return AppSettings.isOn(.discordOn)
        default: break
        }
        if b.isEmpty || isFixed(b) { return true }   // 개발용 --target(번들 ID 없음), --target-bundle
        return allAppsOn && !isSystem(b) && !disabledApps.contains(b)
    }

    /// 배너 설명(맨 앞이 앱 이름)으로 앱을 알아본다. 고정 대상을 먼저 보고, 모든 앱 알림이 켜져 있으면 앱 이름 목록에서 찾는다.
    /// axQueue에서 부른다.
    static func resolve(_ desc: String) -> (name: String, bundleID: String)? {
        if let (t, name) = matchTarget(desc) { return (name, t.bundleID) }
        guard allAppsOn else { return nil }
        return AppNameIndex.shared.match(desc)
    }

    /// 알림이 온 그 밖의 앱을 설정의 앱 목록에 더한다(시스템 알림, 고정 대상은 빼고)
    static func noteSeen(_ bundle: String) {
        guard !bundle.isEmpty, !isSystem(bundle), !isFixed(bundle), AppSettings.appKey(bundle) == "other" else { return }
        DispatchQueue.main.async { AppSettings.shared.addSeenApp(bundle) }
    }

    /// 화면에 보일 앱 이름(macOS 언어로, 배너와 같게). 앱을 못 찾으면 번들 ID.
    static func displayName(_ bundle: String) -> String {
        if let cached = nameCache.object(forKey: bundle.lowercased() as NSString) { return cached as String }
        let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
            .flatMap { AppNameIndex.names(of: $0).first } ?? bundle
        nameCache.setObject(name as NSString, forKey: bundle.lowercased() as NSString)
        return name
    }
    /// 설정에 보일 앱 이름: 카카오톡과 디스코드는 깔려 있지 않아도 이름으로 보인다
    static func settingsName(_ bundle: String) -> String {
        switch AppSettings.appKey(bundle) {
        case "kakao": return String(localized: "카카오톡")
        case "discord": return String(localized: "디스코드")
        default: return displayName(bundle)
        }
    }
    private static let nameCache = NSCache<NSString, NSString>()

    /// 앱의 실제 번들 ID(알림 기록에는 소문자로 남는다). 못 찾으면 받은 그대로.
    /// 다른 앱 안에 든 도우미가 보낸 알림은 바깥 앱으로 본다(Chrome 웹 알림은 Chrome 안의
    /// "Google Chrome Helper (Aperitif Alerts).app", com.google.Chrome.framework.AlertNotificationService로 남는다).
    static func canonicalID(_ bundle: String) -> String {
        if let cached = idCache.object(forKey: bundle.lowercased() as NSString) { return cached as String }
        let id = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
            .flatMap { Bundle(url: outermostApp($0))?.bundleIdentifier } ?? bundle
        idCache.setObject(id as NSString, forKey: bundle.lowercased() as NSString)
        return id
    }
    private static let idCache = NSCache<NSString, NSString>()

    /// 경로에서 가장 바깥 .app(…/Google Chrome.app/Contents/…/Helper.app → …/Google Chrome.app)
    static func outermostApp(_ url: URL) -> URL {
        guard let r = url.path.range(of: ".app/") else { return url }
        return URL(fileURLWithPath: String(url.path[..<r.lowerBound]) + ".app")
    }
}

// MARK: - 앱 이름 목록

/// 앱 이름 → 번들 ID. 배너에는 번들 ID가 없고 설명 맨 앞에 macOS 언어로 된 앱 이름만 붙어 온다.
/// NotchNoti의 언어를 macOS와 다르게 골랐을 수 있어, 앱 이름은 이 프로세스 언어가 아니라 macOS 언어로 읽는다
/// (InfoPlist.loctable, <언어>.lproj/InfoPlist.strings). "Visual Studio Code"처럼 띄어쓰기가 든 이름이 있어
/// 맞는 이름 가운데 가장 긴 것을 고른다.
/// 설치된 앱 목록은 처음 쓸 때와, 모르는 이름이 오면 1분에 한 번까지 다른 스레드에서 다시 만든다.
/// 실행 중인 앱은 그때그때 더하므로 설치 폴더 밖의 앱도 알아본다.
final class AppNameIndex {
    static let shared = AppNameIndex()

    private let lock = NSLock()
    /// 번들 ID 소문자 → (번들 ID, 이름들)
    private var entries: [String: (bundle: String, names: [String])] = [:]
    private var builtAt: Date?
    private var building = false
    private let buildQueue = DispatchQueue(label: "notchnoti.appnames", qos: .utility)

    /// 앱 이름 목록을 미리 만들어 둔다(모든 앱 알림을 켤 때, 앱을 켤 때)
    func warm() { rebuildIfStale(force: builtAt == nil) }

    func match(_ desc: String) -> (name: String, bundleID: String)? {
        addRunning()
        if let m = best(desc) { return m }
        rebuildIfStale(force: false)
        return nil
    }

    private func best(_ desc: String) -> (name: String, bundleID: String)? {
        lock.lock(); let all = Array(entries.values); lock.unlock()
        return Self.longestMatch(desc, in: all)
    }

    /// 진단: 알아보지 못한 배너 설명 안 어디에 아는 앱 이름이 있는지(글자 위치). 내용은 남기지 않고 앱 이름과 위치만.
    func locate(_ desc: String) -> String {
        lock.lock(); let all = Array(entries.values); lock.unlock()
        var hits: [(Int, String)] = []
        for e in all {
            for name in e.names where name.count >= 2 {
                if let r = desc.range(of: name) { hits.append((desc.distance(from: desc.startIndex, to: r.lowerBound), "\(name)(\(e.bundle))")) }
            }
        }
        return hits.isEmpty ? "아는 앱 이름 없음" : hits.sorted { $0.0 < $1.0 }.prefix(3).map { "\($0.0)번째 글자: \($0.1)" }.joined(separator: ", ")   // 번역 안 함: 진단 로그
    }

    /// 설명이 그 이름으로 시작하는 앱 가운데 가장 긴 이름(자체 점검에서도 부른다)
    static func longestMatch(_ desc: String, in all: [(bundle: String, names: [String])]) -> (name: String, bundleID: String)? {
        var found: (name: String, bundleID: String)?
        for e in all {
            for name in e.names where name.count >= 2 && name.count > (found?.name.count ?? 0) && desc.hasPrefix(name) {
                // 이름 바로 뒤가 글자나 숫자면 더 긴 다른 이름의 앞부분이다("Mail"과 "Mailspring")
                if let c = desc.dropFirst(name.count).first, c.isLetter || c.isNumber { continue }
                found = (name, e.bundle)
            }
        }
        return found
    }

    /// 실행 중인 앱 가운데 목록에 없는 것을 더한다(앱 하나씩이라 빠르다)
    private func addRunning() {
        let me = Bundle.main.bundleIdentifier?.lowercased()
        for app in NSWorkspace.shared.runningApplications {
            guard let id = app.bundleIdentifier, id.lowercased() != me, let url = app.bundleURL, Self.isStandaloneApp(url) else { continue }
            lock.lock(); let known = entries[id.lowercased()] != nil; lock.unlock()
            guard !known else { continue }
            var names = Self.names(of: url)
            if let n = app.localizedName { names.append(n) }
            lock.lock(); entries[id.lowercased()] = (id, Self.unique(names)); lock.unlock()
        }
    }

    /// 독립된 앱인지. 앱 안에 든 확장 프로그램(.appex)이나 도우미 앱(…/Contents/… 안의 .app)은 그 앱과 이름이 같을 수 있어 뺀다
    /// (2026-12-21: 메시지 앱의 확장 프로그램 com.apple.messages.AssistantExtension도 이름이 "메시지"라 메시지 배너를
    /// 그쪽으로 알아보고 시스템 알림으로 걸렀다).
    static func isStandaloneApp(_ url: URL) -> Bool {
        url.pathExtension == "app" && !url.deletingLastPathComponent().path.contains("/Contents")
    }

    private func rebuildIfStale(force: Bool) {
        lock.lock()
        let stale = force || builtAt.map { Date().timeIntervalSince($0) > 60 } ?? true
        guard stale, !building else { lock.unlock(); return }
        building = true
        lock.unlock()
        buildQueue.async { [self] in
            let start = Date()
            var found: [String: (bundle: String, names: [String])] = [:]
            for url in Self.installedApps() {
                guard let id = Bundle(url: url)?.bundleIdentifier, found[id.lowercased()] == nil else { continue }
                found[id.lowercased()] = (id, Self.names(of: url))
            }
            lock.lock()
            for (k, v) in found { entries[k] = v }
            builtAt = Date(); building = false
            lock.unlock()
            log("앱 이름 목록: 앱 \(found.count)개 (\(String(format: "%.2f", Date().timeIntervalSince(start)))초)")
        }
    }

    /// 앱이 깔리는 폴더와 그 한 단계 아래 폴더의 .app
    private static func installedApps() -> [URL] {
        let fm = FileManager.default
        let roots = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
                     NSHomeDirectory() + "/Applications"]
        var out: [URL] = []
        for root in roots {
            for name in (try? fm.contentsOfDirectory(atPath: root)) ?? [] {
                let url = URL(fileURLWithPath: root).appendingPathComponent(name)
                if name.hasSuffix(".app") { out.append(url); continue }
                guard !name.hasPrefix("."), (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
                for sub in (try? fm.contentsOfDirectory(atPath: url.path)) ?? [] where sub.hasSuffix(".app") {
                    out.append(url.appendingPathComponent(sub))
                }
            }
        }
        return out
    }

    /// macOS 언어(전역 설정의 AppleLanguages. 이 앱에서 고른 언어가 아니라)의 앞 두 개와 그 줄임꼴(ko-KR → ko_KR, ko)
    static var systemLanguages: [String] {
        let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String]
        return (global ?? Locale.preferredLanguages).prefix(2).flatMap { lang -> [String] in
            let under = lang.replacingOccurrences(of: "-", with: "_")
            let parts = under.split(separator: "_")
            // zh-Hans-KR 같은 꼴은 zh_CN(간체 표 이름), zh-Hans도 함께 본다
            var out = [lang, under, String(parts.first ?? "")]
            if lang.hasPrefix("zh-Hans") { out += ["zh_CN", "zh-Hans"] }
            if lang.hasPrefix("zh-Hant") { out += ["zh_TW", "zh-Hant"] }
            return out
        }
    }

    /// 앱의 이름들. 맨 앞이 macOS 언어로 된 이름(있으면)이고, 그다음 기본 이름, 파일 이름.
    static func names(of url: URL) -> [String] {
        let res = url.appendingPathComponent("Contents/Resources")
        let table = NSDictionary(contentsOf: res.appendingPathComponent("InfoPlist.loctable")) as? [String: Any]
        var out: [String] = []
        let keys = ["CFBundleDisplayName", "CFBundleName"]
        for lang in systemLanguages {
            let d = (table?[lang] as? [String: Any])
                ?? (NSDictionary(contentsOf: res.appendingPathComponent("\(lang).lproj/InfoPlist.strings")) as? [String: Any])
            for k in keys { if let v = d?[k] as? String { out.append(v) } }
        }
        let info = Bundle(url: url)?.infoDictionary
        for k in keys { if let v = info?[k] as? String { out.append(v) } }
        out.append(url.deletingPathExtension().lastPathComponent)
        return unique(out)
    }

    private static func unique(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.map(clean).filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
