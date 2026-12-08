// SQLite.swift: 알림 기록(DB) 읽기 도우미

import Cocoa
import SwiftUI
import ApplicationServices
import SQLite3

// MARK: - 알림 기록(DB) 읽기

/// macOS가 알림 센터 기록을 두는 곳. 전체 디스크 접근 권한이 있어야 읽을 수 있다.
let usernotedDir = ("~/Library/Group Containers/group.com.apple.usernoted" as NSString).expandingTildeInPath

func isSQLite(_ path: String) -> Bool {
    guard let h = FileHandle(forReadingAtPath: path) else { return false }
    defer { try? h.close() }
    return h.readData(ofLength: 16) == "SQLite format 3\0".data(using: .ascii)
}

/// sqlite 질의 결과를 행마다 넘긴다. 실패하면 오류 문구를 돌려준다.
@discardableResult
func query(_ db: OpaquePointer?, _ sql: String, _ row: (OpaquePointer?) -> Void) -> String? {
    var st: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return String(cString: sqlite3_errmsg(db)) }
    defer { sqlite3_finalize(st) }
    while sqlite3_step(st) == SQLITE_ROW { row(st) }
    return nil
}

func colText(_ st: OpaquePointer?, _ i: Int32) -> String {
    sqlite3_column_text(st, i).map { String(cString: $0) } ?? "-"
}

func colData(_ st: OpaquePointer?, _ i: Int32) -> Data? {
    guard let p = sqlite3_column_blob(st, i) else { return nil }
    return Data(bytes: p, count: Int(sqlite3_column_bytes(st, i)))
}
