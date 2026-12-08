// Options.swift: 실행 옵션(args)과 알림을 받을 대상 앱

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

// MARK: - 설정

struct TargetApp {
    let names: [String]      // 배너 설명 맨 앞에 오는 앱 이름
    let bundleID: String
}

let args = CommandLine.arguments

/// 같은 옵션을 여러 번 줄 수 있다. 예: --target "스크립트 편집기"
func optionValues(_ name: String) -> [String] {
    args.indices.compactMap { i in args[i] == name && i + 1 < args.count ? args[i + 1] : nil }
}

/// 테스트용: --target <앱 이름>으로 대상 앱을 더 넣을 수 있다.
let targets = [
    TargetApp(names: ["카카오톡", "KakaoTalk"], bundleID: "com.kakao.KakaoTalkMac"),
    TargetApp(names: ["Discord", "디스코드"], bundleID: "com.hnc.Discord"),
] + optionValues("--target").map { TargetApp(names: [$0], bundleID: "") }
  // 확인용 --target-pair "<배너의 앱 이름>=<번들 ID>": 배너와 알림 기록 양쪽에서 알아보는 대상
  + optionValues("--target-pair").compactMap { v in
      let p = v.split(separator: "=", maxSplits: 1).map(String.init)
      return p.count == 2 ? TargetApp(names: [p[0]], bundleID: p[1]) : nil
  }
  + optionValues("--target-bundle").map { id in
      let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
          .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id
      return TargetApp(names: [name], bundleID: id)
  }

let axMode = !args.contains("--db")


/// 노치에 음악을 보여 줄 앱(번들 ID). 다른 앱(Chrome 영상 등)이 재생 중이면 음악 표시를 하지 않는다.
// 음악을 보여 줄 앱은 설정(음악 탭)에서 고른다: MusicSource(Settings/SettingOptions.swift)

let ncBundleID = "com.apple.notificationcenterui"
let demoMode = args.contains("--demo")
let dismissOriginal = !args.contains("--no-dismiss")
