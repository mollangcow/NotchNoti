// EmojiBody.swift: 디스코드 본문이 이모지뿐인지 판별

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

// MARK: - 디스코드 본문 판별

/// 디스코드 사용자 지정 이모지는 알림에 ":이름:" 형태로 찍힌다(이름은 영문, 숫자, _, ~, -).
let discordEmojiPattern = try! NSRegularExpression(pattern: "^(\\s*:[A-Za-z0-9_~\\-]+:\\s*)+$")

/// 기본(유니코드) 이모지 한 글자인지
func isUnicodeEmoji(_ c: Character) -> Bool {
    c.unicodeScalars.contains { $0.properties.isEmojiPresentation }
        || (c.unicodeScalars.count > 1 && c.unicodeScalars.contains { $0.properties.isEmoji && $0.value > 0x238C })
}

/// 본문이 이모지로만 되어 있는지. ":test:" 같은 사용자 지정 이모지와 유니코드 이모지를 섞어도 된다.
func isEmojiOnly(_ body: String) -> Bool {
    // 유니코드 이모지를 지운 나머지가 비었거나 ":이름:"들로만 되어 있으면 이모지만 있는 본문이다.
    let rest = String(body.filter { !isUnicodeEmoji($0) }).trimmingCharacters(in: .whitespacesAndNewlines)
    if rest.isEmpty { return body.contains(where: isUnicodeEmoji) }
    return discordEmojiPattern.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)) != nil
}
