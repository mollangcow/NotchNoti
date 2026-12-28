// UpdateHistory.swift: 설정 → 일반의 업데이트 내역(버전별 짧은 수정 사항)

import SwiftUI

/// 한 버전의 수정 사항. 내용은 Resources/UpdateHistory.json에 담아 인터넷 없이도 보인다(최신 버전부터).
/// 배포할 때마다 맨 위에 새 버전을 더한다. 문구는 릴리스 노트의 "수정 사항"과 같게, 쉬운 말로 짧게 쓴다
/// (지금 버전이 빠지면 논리 점검에서 걸린다). 릴리스 노트처럼 한국어로만 둔다.
struct UpdateHistoryEntry: Decodable, Identifiable {
    let version: String
    let date: String   // yyyy-MM-dd
    let notes: [String]
    var id: String { version }

    static let all: [UpdateHistoryEntry] = {
        guard let url = Bundle.main.url(forResource: "UpdateHistory", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([UpdateHistoryEntry].self, from: data)) ?? []
    }()

    var day: Date? { try? Date(date, strategy: .iso8601.year().month().day()) }
    /// 앱 언어에 맞춘 날짜. 배포한 날 그대로 보이게 읽을 때와 같은 시간대(UTC)로 쓴다.
    var dayText: String {
        guard let day else { return date }
        var style = Date.FormatStyle(date: .long, time: .omitted)
        style.timeZone = .gmt
        return day.formatted(style)
    }
}

struct UpdateHistoryView: View {
    var entries = UpdateHistoryEntry.all
    let current: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Text("업데이트 내역").font(.headline).padding(.vertical, 14)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(entries) { e in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text("버전 \(e.version)").fontWeight(.semibold)
                                if e.version == current {
                                    Text("현재 버전")
                                        .font(.caption)
                                        .padding(.horizontal, 7).padding(.vertical, 2)
                                        .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                                }
                                Spacer()
                                Text(e.dayText).font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(e.notes, id: \.self) { n in
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(verbatim: "-")
                                    Text(verbatim: n).fixedSize(horizontal: false, vertical: true)
                                }
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(20)
            }
            Divider()
            HStack {
                Spacer()
                Button("닫기") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .buttonBorderShape(.capsule)
            .padding(12)
        }
        .frame(width: 460, height: 420)
    }
}
