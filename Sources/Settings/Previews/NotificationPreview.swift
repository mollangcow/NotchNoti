// NotificationPreview.swift: 설정 → 알림의 미리보기

import SwiftUI

/// 미리보기 비율(PreviewStage.swift)
private let k = NP.k

// MARK: - 알림

/// 알림 미리보기: 같은 알림이 미리보기(노치 인라인)와 알림 센터(카드)에 어떻게 보이는지 나란히 보인다.
/// 보낸 사람, 메시지, 비공개 적용 범위 설정을 그대로 따른다(NotiPrivacy와 같은 규칙: 미리보기는 늘 가리고,
/// 알림 센터는 범위가 "미리보기와 알림 센터"일 때만 가린다).
/// 맥북 화면까지 그리던 예전 그림은 창 절반을 차지해 설정이 스크롤 아래로 밀려서, 알림 모양만 남겼다(2026-12-28 상우님).
struct NotiPreview: View {
    /// 예로 들 앱(전체 기본값은 메시지 앱)
    var bundleID = "com.apple.MobileSMS"
    let rule: NotiRule

    private var sample: (name: String, text: String) {
        AppSettings.appKey(bundleID) == "discord"
            ? (String(localized: "친구 (#일반)"), String(localized: "안녕"))
            : (String(localized: "홍길동"), String(localized: "내일 봐요"))
    }
    private var appName: String { NotiSources.settingsName(bundleID) }
    private var dashMasked: Bool { rule.masks && rule.scope == .all }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            if rule.banner {
                place(String(localized: "원래 배너"), masked: false) { macBanner }
            } else {
                place(String(localized: "미리보기"), masked: rule.masks && rule.preview) {
                    if rule.preview { inline } else { none }
                }
                place(String(localized: "알림 센터"), masked: dashMasked && rule.inCenter) {
                    if rule.isQuiet { quietRow } else if rule.inCenter { card } else { none }
                }
            }
        }
        .padding(.vertical, 4)
        .animation(inlineAnim, value: rule)
        .accessibilityElement(children: .combine)
    }

    /// 한 곳(미리보기, 알림 센터)의 이름표와 그 모습. 가리는 곳에는 자물쇠와 "비공개"를 붙인다.
    private func place<C: View>(_ title: String, masked: Bool, @ViewBuilder _ content: () -> C) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text(title)
                if masked {
                    Label("비공개", systemImage: "lock.fill").labelStyle(.titleAndIcon)
                        .foregroundStyle(.orange)
                        .transition(.opacity)
                }
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            content()
        }
        .frame(maxWidth: .infinity)
    }

    /// 원래 배너: macOS 배너처럼 밝은 카드. NotchNoti를 거치지 않아 가리지 않는다.
    private var macBanner: some View {
        HStack(spacing: 8) {
            Image(nsImage: appIcon(bundleID)).resizable().frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: sample.name).fontWeight(.semibold)
                Text(verbatim: sample.text).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 11))
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(width: 240, height: 46)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(nsColor: .windowBackgroundColor))
            .shadow(color: .black.opacity(0.18), radius: 4, y: 1))
    }

    /// 뜨지 않는 곳: 점선 자리
    private var none: some View {
        Text("안 뜸")
            .font(.system(size: 11)).foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(Capsule().strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
    }

    /// 조용히: 앱 이름과 마지막 알림 한 줄만 흐리게
    private var quietRow: some View {
        HStack(spacing: 6) {
            Image(nsImage: appIcon(bundleID)).resizable().frame(width: 14, height: 14)
            Text(verbatim: appName).fontWeight(.semibold).foregroundStyle(Color.white.opacity(0.55))
            Text(verbatim: dashMasked && rule.message == .hide ? String(localized: "새로운 메시지") : sample.text)
                .foregroundStyle(Color.white.opacity(0.4))
            Spacer(minLength: 0)
        }
        .font(.system(size: 11))
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(white: 0.1)))
    }

    /// 미리보기: 왼쪽 아이콘과 보낸 사람, 오른쪽 본문
    private var inline: some View {
        HStack(spacing: 6) {
            Image(nsImage: appIcon(bundleID)).resizable().frame(width: 18, height: 18)
            if rule.sender == .full {
                Text(sample.name).fontWeight(.semibold).transition(.opacity)
            }
            Spacer(minLength: 8)
            Text(verbatim: rule.message == .show ? sample.text : String(localized: "새로운 메시지"))
                .foregroundStyle(Color.white.opacity(0.85))
        }
        .font(.system(size: 11))
        .lineLimit(1)
        .foregroundStyle(Color.white)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Capsule().fill(Color.black))
    }

    /// 알림 센터: 앱 카드(보낸 사람을 가리면 앱 이름)
    private var card: some View {
        HStack(spacing: 8) {
            Image(nsImage: appIcon(bundleID)).resizable().frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: dashMasked && rule.sender == .hidden ? appName : sample.name).fontWeight(.semibold)
                Text(verbatim: dashMasked && rule.message == .hide ? String(localized: "새로운 메시지") : sample.text)
                    .foregroundStyle(Color.white.opacity(0.8))
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 11))
        .lineLimit(1)
        .foregroundStyle(Color.white)
        .padding(.horizontal, 10)
        .frame(height: 46)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(white: 0.12)))
    }
}
