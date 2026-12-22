// UpdateChecker.swift: 업데이트 확인과 설치

import Cocoa
import SwiftUI
import Combine
import ServiceManagement

// MARK: - 업데이트 확인과 설치

/// 새 버전이 있는지 확인하고, 있으면 내려받아 앱을 바꿔 끼운 뒤 다시 켠다.
/// 확인 주소는 Info.plist의 NNUpdateFeedURL(build.sh에서 넣는다). 응답은 두 가지 모양을 받는다:
/// - GitHub 최신 릴리스 API(https://api.github.com/repos/<계정>/<저장소>/releases/latest): tag_name, html_url, assets
/// - 직접 둔 JSON: {"version": "0.2", "url": "릴리스 페이지", "zip": "앱 zip 주소"}
/// 앱을 켜면 하루에 한 번 조용히 확인하고(새 버전이 있을 때만 묻는다), 메뉴나 설정에서 직접 확인할 수 있다.
///
/// 설치 순서: zip 내려받기 → 압축 풀기 → 확인(번들 ID가 같은지, 버전이 더 높은지, 서명이 깨지지 않았는지)
/// → 지금 앱 자리에 바꿔 끼우기 → 이 앱이 끝나면 새 앱 켜기. 하나라도 실패하면 지금 앱은 그대로 두고 릴리스 페이지를 연다.
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()
    @Published var checking = false
    @Published var installing = false
    /// 마지막 확인 결과나 설치 진행 상황(설정 창에 보인다)
    @Published var status = ""
    /// 내려받는 동안의 상태 글(뒤에 " 42%"처럼 진행률을 붙이고, 이 글로 시작하는 동안만 진행률을 고친다)
    private static let downloadingText = String(localized: "내려받는 중")

    struct Release {
        let version: String
        let page: URL?
        let zip: URL?
        /// 수정 사항(릴리스 노트 "수정 사항"의 짧은 요약). 없으면 빈 배열
        var notes: [String] = []
    }

    var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    /// 개발용 --update-feed <주소>가 있으면 그 주소를 쓴다(설치 확인용, file:// 허용)
    private var feedOverride: URL? { LaunchOptions.updateFeed.first.flatMap(URL.init(string:)) }
    private var feedURL: URL? {
        if let o = feedOverride { return o }
        guard let s = Bundle.main.infoDictionary?["NNUpdateFeedURL"] as? String, !s.isEmpty else { return nil }
        return URL(string: s)
    }
    private let lastCheckKey = "update.lastCheck"
    private var progressObservation: NSKeyValueObservation?

    /// 앱을 켤 때: 하루가 지났으면 조용히 확인한다(개발용 --update-now: 바로 확인하고 묻지 않고 설치)
    func checkDailyInBackground() {
        if LaunchOptions.updateNow {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.check(userInitiated: false, autoInstall: true) }
            return
        }
        let last = UserDefaults.standard.object(forKey: lastCheckKey) as? Date ?? .distantPast
        guard feedURL != nil, Date().timeIntervalSince(last) > 24 * 3600 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { self.check(userInitiated: false) }
    }

    func check(userInitiated: Bool, autoInstall: Bool = false) {
        guard !checking, !installing else { return }
        guard let url = feedURL else {
            status = String(localized: "업데이트 주소가 설정되지 않음")
            if userInitiated { alert(String(localized: "업데이트 주소가 설정되지 않았어요.")) }
            return
        }
        checking = true
        status = String(localized: "확인 중")
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("NotchNoti", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, error in
            DispatchQueue.main.async {
                self.checking = false
                UserDefaults.standard.set(Date(), forKey: self.lastCheckKey)
                guard error == nil, let data, let rel = Self.parse(data) else {
                    self.status = String(localized: "확인하지 못함")
                    log("업데이트 확인 실패: \(error?.localizedDescription ?? "응답을 읽지 못함")")
                    if userInitiated { self.alert(String(localized: "업데이트를 확인하지 못했어요.")) }
                    return
                }
                log("업데이트 확인: 지금 \(self.currentVersion), 최신 \(rel.version), zip \(rel.zip != nil)")
                guard Self.isNewer(rel.version, than: self.currentVersion) else {
                    self.status = String(localized: "최신 버전")
                    if userInitiated { self.alert(String(localized: "최신 버전이에요. (\(self.currentVersion))")) }
                    return
                }
                self.status = String(localized: "새 버전 \(rel.version) 있음")
                if autoInstall { self.install(rel); return }
                self.offer(rel)
            }
        }.resume()
    }

    /// 새 버전이 있다고 알리고, 설치할지 묻는다
    private func offer(_ rel: Release) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = String(localized: "새 업데이트가 있습니다.")
        a.informativeText = offerText(rel)
        // 첫 단추가 오른쪽(기본)에 놓인다: 취소 / 설치. 내려받을 앱 파일이 릴리스에 없으면 설치 대신 릴리스 페이지를 연다.
        a.addButton(withTitle: rel.zip != nil ? String(localized: "설치") : String(localized: "다운로드 페이지 열기"))
        a.addButton(withTitle: String(localized: "취소")).keyEquivalent = "\u{1b}"
        guard a.runModal() == .alertFirstButtonReturn else { return }
        if rel.zip != nil { install(rel) } else if let p = rel.page { NSWorkspace.shared.open(p) }
    }

    /// 업데이트 창 본문: 현재 버전과 최신 버전, 수정 사항(없으면 버전만)
    private func offerText(_ rel: Release) -> String {
        var lines = [String(localized: "버전"),
                     String(localized: "현재 버전 \(currentVersion)"),
                     String(localized: "최신 버전 \(rel.version)")]
        if !rel.notes.isEmpty { lines += ["", String(localized: "수정 사항")] + rel.notes.map { "- " + $0 } }
        return lines.joined(separator: "\n")
    }

    // MARK: 설치

    private func install(_ rel: Release) {
        guard let zip = rel.zip, allowed(zip) else { fail(String(localized: "내려받을 주소가 올바르지 않아요."), rel); return }
        // 바꿔 끼울 자리: 격리 실행 중이면 원래 자리, 아니면 지금 앱 자리
        let appURL = Self.installLocation()
        log("업데이트 설치: 앱 자리 \(Self.locationKind(appURL))")
        installing = true
        status = Self.downloadingText
        log("업데이트 설치: \(rel.version) 내려받기 시작")
        var req = URLRequest(url: zip, timeoutInterval: 60)
        req.setValue("NotchNoti", forHTTPHeaderField: "User-Agent")
        let task = URLSession.shared.downloadTask(with: req) { tmp, response, error in
            // 임시 파일은 이 블록이 끝나면 지워지므로 바로 옮겨 둔다
            var work: URL?
            var zipFile: URL?
            if let tmp, error == nil, (response as? HTTPURLResponse).map({ $0.statusCode == 200 }) ?? true {
                // 같은 볼륨의 임시 폴더(바꿔 끼우기가 빠르고 안전하다). 만들 수 없으면 일반 임시 폴더.
                work = (try? FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                     appropriateFor: appURL, create: true))
                    ?? {
                        let d = FileManager.default.temporaryDirectory.appendingPathComponent("NotchNotiUpdate-\(UUID().uuidString)")
                        return (try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)) != nil ? d : nil
                    }()
                if let work {
                    let dst = work.appendingPathComponent("update.zip")
                    if (try? FileManager.default.moveItem(at: tmp, to: dst)) != nil { zipFile = dst }
                }
            }
            DispatchQueue.main.async {
                self.progressObservation = nil
                guard let work, let zipFile else {
                    log("업데이트 설치: 내려받기 실패 \(error?.localizedDescription ?? "응답 오류")")
                    self.finishFailed(String(localized: "내려받지 못했어요."), rel, work); return
                }
                self.status = String(localized: "설치 중")
                DispatchQueue.global(qos: .userInitiated).async {
                    let result = Self.prepare(zipFile, in: work, expect: rel.version)
                    DispatchQueue.main.async {
                        switch result {
                        case .failure(let why):
                            log("업데이트 설치: 확인 실패 \(why.text)")
                            self.finishFailed(why.text, rel, work)
                        case .success(let newApp):
                            self.swapAndRelaunch(newApp, work: work, rel: rel)
                        }
                    }
                }
            }
        }
        progressObservation = task.progress.observe(\.fractionCompleted) { [weak self] p, _ in
            let pct = Int(p.fractionCompleted * 100)
            DispatchQueue.main.async {
                guard let self, self.installing, self.status.hasPrefix(Self.downloadingText) else { return }
                self.status = Self.downloadingText + " \(pct)%"
            }
        }
        task.resume()
    }

    struct Failure: Error { let text: String }

    /// 압축을 풀고 새 앱이 맞는지 확인한다(백그라운드)
    private static func prepare(_ zip: URL, in work: URL, expect version: String) -> Result<URL, Failure> {
        let out = work.appendingPathComponent("unzipped")
        guard run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path]) == 0 else { return .failure(Failure(text: String(localized: "압축을 풀지 못했어요."))) }
        let items = (try? FileManager.default.contentsOfDirectory(at: out, includingPropertiesForKeys: nil)) ?? []
        guard let app = items.first(where: { $0.pathExtension == "app" }),
              let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) else {
            return .failure(Failure(text: String(localized: "내려받은 파일에 앱이 없어요.")))
        }
        guard info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else {
            return .failure(Failure(text: String(localized: "내려받은 앱이 NotchNoti가 아니에요.")))
        }
        let v = info["CFBundleShortVersionString"] as? String ?? "0"
        guard v == version, isNewer(v, than: shared.currentVersion) else {
            return .failure(Failure(text: String(localized: "내려받은 앱의 버전(\(v))이 맞지 않아요.")))
        }
        // 새 버전이 이 Mac의 macOS에서 켜지는지(최소 버전을 올린 버전을 낮은 macOS에 설치하면 켜지지 않는다)
        if let need = info["LSMinimumSystemVersion"] as? String, !osSatisfies(need) {
            let os = ProcessInfo.processInfo.operatingSystemVersion
            return .failure(Failure(text: String(localized: "새 버전은 macOS \(need) 이상이 필요해요(이 Mac은 \(os.majorVersion).\(os.minorVersion)).")))
        }
        // 서명이 깨지지 않았는지(내려받는 동안 바뀌거나 망가지지 않았는지)
        guard run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]) == 0 else {
            return .failure(Failure(text: String(localized: "내려받은 앱의 서명을 확인하지 못했어요.")))
        }
        // 인터넷에서 받은 표시가 붙어 있으면 지운다(붙어 있으면 다시 켤 때 확인 창이 뜬다)
        _ = run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", app.path])
        return .success(app)
    }

    /// 지금 앱 자리에 새 앱을 넣고, 이 앱이 끝나면 새 앱을 켠다
    private func swapAndRelaunch(_ newApp: URL, work: URL, rel: Release) {
        let appURL = Self.installLocation()
        let fm = FileManager.default
        if fm.isWritableFile(atPath: appURL.deletingLastPathComponent().path), fm.isWritableFile(atPath: appURL.path) {
            do {
                // 같은 볼륨 안에서 바꿔 끼운다(이전 앱은 지워진다). 실행 중인 프로그램은 이미 메모리에 올라와 있어 계속 돈다.
                _ = try fm.replaceItemAt(appURL, withItemAt: newApp)
            } catch {
                log("업데이트 설치: 바꿔 끼우기 실패 \(error.localizedDescription)")
                finishFailed(String(localized: "앱을 바꿔 끼우지 못했어요."), rel, work); return
            }
        } else {
            // 앱이 있는 폴더에 쓸 수 없으면(응용 프로그램 폴더에 관리자만 쓸 수 있는 계정 등) macOS 관리자 암호 창을 띄워 바꿔 끼운다
            status = String(localized: "관리자 암호 기다리는 중")
            switch Self.adminReplace(newApp, at: appURL) {
            case .success: break
            case .failure(let why):
                log("업데이트 설치: 관리자 권한 바꿔 끼우기 실패 \(why.text)")
                finishFailed(why.text, rel, work); return
            }
        }
        try? FileManager.default.removeItem(at: work)
        log("업데이트 설치: \(rel.version) 설치 완료, 다시 켬")
        status = String(localized: "다시 켜는 중")
        guard Self.relaunch(appURL) else {
            installing = false
            alert(String(localized: "설치했어요. NotchNoti를 직접 다시 켜 주세요."))
            return
        }
    }

    /// 이 앱이 완전히 끝난 뒤 그 자리의 앱을 켜는 작은 셸을 띄우고(이 앱이 끝나도 남아 있다) 이 앱을 끝낸다
    @discardableResult
    static func relaunch(_ appURL: URL) -> Bool {
        let pid = ProcessInfo.processInfo.processIdentifier
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while /bin/kill -0 \(pid) 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$0\"", appURL.path]
        do { try p.run() } catch {
            log("다시 켜기 준비 실패 \(error.localizedDescription)")
            return false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
        return true
    }

    /// 바꿔 끼울 앱 자리. 내려받은 앱을 다운로드 폴더 등에서 바로 열면 macOS가 읽기 전용 임시 위치로 옮겨 실행하는데
    /// (격리 실행, App Translocation), 그때는 그 임시 위치가 아니라 원래 자리를 바꾼다.
    static func installLocation() -> URL {
        let url = Bundle.main.bundleURL
        guard url.path.contains("/AppTranslocation/"), let original = translocatedOriginal(url) else { return url }
        return original
    }

    /// 격리 실행 중인 앱의 원래 자리(Security 프레임워크의 SecTranslocateCreateOriginalPathForURL, 헤더에 없어 이름으로 찾는다)
    static func translocatedOriginal(_ url: URL) -> URL? {
        guard let h = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
              let sym = dlsym(h, "SecTranslocateCreateOriginalPathForURL") else { return nil }
        typealias Fn = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        let f = unsafeBitCast(sym, to: Fn.self)
        return f(url as CFURL, nil)?.takeRetainedValue() as URL?
    }

    /// 로그용 앱 자리 종류(경로에는 사용자 이름이 들어 있어 남기지 않는다)
    static func locationKind(_ target: URL) -> String {
        let fm = FileManager.default
        let translocated = Bundle.main.bundleURL.path.contains("/AppTranslocation/")
        let writable = fm.isWritableFile(atPath: target.deletingLastPathComponent().path) && fm.isWritableFile(atPath: target.path)
        let place = target.path.hasPrefix("/Applications/") ? "응용 프로그램 폴더" : "그 밖의 폴더"   // 번역 안 함: 로그용 앱 자리
        return "\(place), 격리 실행 \(translocated ? "예" : "아니오"), 쓰기 \(writable ? "가능" : "불가")"   // 번역 안 함: 로그용 앱 자리
    }

    /// 관리자 권한으로 앱을 바꿔 끼운다(macOS 암호 창). 새 앱을 옆에 복사한 뒤 이전 앱과 바꾸고, 소유자를 이 사용자로 돌려 둔다.
    static func adminReplace(_ newApp: URL, at target: URL) -> Result<Void, Failure> {
        func lit(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        let staging = target.path + ".update"
        let script = """
        set src to \(lit(newApp.path))
        set dst to \(lit(target.path))
        set stg to \(lit(staging))
        do shell script "/bin/rm -rf " & quoted form of stg & " && /usr/bin/ditto " & quoted form of src & " " & quoted form of stg & " && /usr/sbin/chown -R \(getuid()) " & quoted form of stg & " && /bin/rm -rf " & quoted form of dst & " && /bin/mv " & quoted form of stg & " " & quoted form of dst with administrator privileges
        """
        var err: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&err)
        guard let err else { return .success(()) }
        let code = (err[NSAppleScript.errorNumber] as? Int) ?? 0
        return .failure(Failure(text: code == -128 ? String(localized: "관리자 암호 입력을 취소했어요.") : String(localized: "관리자 권한으로 앱을 바꿔 끼우지 못했어요.")))
    }

    private func finishFailed(_ text: String, _ rel: Release, _ work: URL?) {
        if let work { try? FileManager.default.removeItem(at: work) }
        installing = false
        fail(text, rel)
    }

    /// 자동 설치에 실패하면 지금 앱은 그대로 두고, 릴리스 페이지에서 직접 받을 수 있게 안내한다
    private func fail(_ text: String, _ rel: Release) {
        status = String(localized: "설치하지 못함")
        if LaunchOptions.updateNow { log("업데이트 설치 실패: \(text)"); return }
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = String(localized: "업데이트를 설치하지 못했어요.")
        a.informativeText = text + String(localized: "\n릴리스 페이지에서 직접 받을 수 있어요.")
        a.addButton(withTitle: String(localized: "다운로드 페이지 열기"))
        a.addButton(withTitle: String(localized: "닫기"))
        if a.runModal() == .alertFirstButtonReturn, let p = rel.page { NSWorkspace.shared.open(p) }
    }

    /// 내려받을 주소는 GitHub(https)만 받는다. 개발용 --update-feed를 쓸 때만 내 Mac의 파일(file://)도 받는다.
    private func allowed(_ url: URL) -> Bool {
        if url.isFileURL { return feedOverride != nil }
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return host == "github.com" || host.hasSuffix(".githubusercontent.com")
    }

    @discardableResult
    private static func run(_ tool: String, _ arguments: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    // MARK: 응답 읽기

    private static func parse(_ data: Data) -> Release? {
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let tag = j["tag_name"] as? String {
            let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            // 릴리스 첨부 파일 중 NotchNoti로 시작하는 zip
            let assets = j["assets"] as? [[String: Any]] ?? []
            let zip = assets.first { a in
                let name = a["name"] as? String ?? ""
                return name.hasPrefix("NotchNoti") && name.hasSuffix(".zip")
            }?["browser_download_url"] as? String
            return Release(version: v, page: (j["html_url"] as? String).flatMap(URL.init(string:)),
                           zip: zip.flatMap(URL.init(string:)), notes: changes(in: j["body"] as? String ?? ""))
        }
        if let v = j["version"] as? String {
            return Release(version: v, page: (j["url"] as? String).flatMap(URL.init(string:)),
                           zip: (j["zip"] as? String).flatMap(URL.init(string:)))
        }
        return nil
    }

    /// 릴리스 노트에서 "## 수정 사항" 아래 "- " 항목만 뽑는다(강조와 코드 표시는 뗀다). 사용자가 읽을 쉬운 말로 쓴 짧은 요약이다.
    /// 자세한 설명인 "## 바뀐 점"은 업데이트 창에 보이지 않는다(2026-12-22 상우님 요청). 이 제목을 바꾸면 여기도 바꾼다.
    static func changes(in body: String) -> [String] {
        var inside = false
        var out: [String] = []
        for raw in body.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") {
                inside = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces) == "수정 사항"   // 번역 안 함: 릴리스 노트의 제목
            } else if inside, line.hasPrefix("- ") || line.hasPrefix("* ") {
                out.append(line.dropFirst(2).replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: ""))
            }
        }
        return out
    }

    /// "0.10" > "0.9"처럼 점으로 나눈 숫자를 앞에서부터 비교한다
    /// 이 Mac의 macOS가 "27.0" 같은 최소 버전 이상인지
    static func osSatisfies(_ minimum: String) -> Bool {
        let p = minimum.split(separator: ".").map { Int($0) ?? 0 }
        let v = OperatingSystemVersion(majorVersion: p.count > 0 ? p[0] : 0, minorVersion: p.count > 1 ? p[1] : 0,
                                       patchVersion: p.count > 2 ? p[2] : 0)
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(v)
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    private func alert(_ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = text
        a.addButton(withTitle: String(localized: "확인"))
        a.runModal()
    }
}
