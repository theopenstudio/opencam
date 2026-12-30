import SwiftUI

enum NoticeKind {
    case plain, careful, bad, success, activity, recording

    var icon: String {
        switch self {
        case .plain: "info.circle"
        case .careful: "exclamationmark.circle.fill"
        case .bad: "exclamationmark.triangle.fill"
        case .success: "checkmark.circle.fill"
        case .activity: "sparkles"
        case .recording: "record.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .plain, .activity: Kit.quiet
        case .careful: Kit.amber
        case .bad: Color(hex: 0xff9aa3)
        case .success: Kit.green
        case .recording: Kit.red
        }
    }
}

private struct OnlyProblemsKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Over a full picture with its buttons gone: only what went wrong shows, and what must not be missed.
    var onlyProblems: Bool {
        get { self[OnlyProblemsKey.self] }
        set { self[OnlyProblemsKey.self] = newValue }
    }
}

/// A notice has its own dismissal and optional actions. A different event can
/// reuse the row (even with the same words) by supplying a different identity.
struct NoticeRow<Extra: View>: View {
    let message: String
    let kind: NoticeKind
    var identity: AnyHashable? = nil
    var visible = true
    var compact = false
    /// Also over a full picture with its buttons gone.
    var stays = false
    var onDismiss: () -> Void = {}
    let extra: Extra

    var body: some View {
        DismissibleNotice(message: message, kind: kind, visible: visible, compact: compact, stays: stays, onDismiss: onDismiss, extra: extra)
            .id(identity ?? AnyHashable(message))
    }
}

private struct DismissibleNotice<Extra: View>: View {
    let message: String
    let kind: NoticeKind
    let visible: Bool
    let compact: Bool
    let stays: Bool
    let onDismiss: () -> Void
    let extra: Extra
    @State private var dismissed = false
    @Environment(\.onlyProblems) private var onlyProblems

    var body: some View {
        if visible, !dismissed, kind == .bad || stays || !onlyProblems {
            Group {
                if compact {
                    ViewThatFits(in: .horizontal) {
                        horizontal
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) { words; Spacer(minLength: 4); close }
                            extra.buttonStyle(.pill)
                        }
                    }
                } else {
                    horizontal
                }
            }
            .padding(.leading, compact ? 12 : 16)
            .padding(.trailing, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .glass(22)
            .overlay {
                if kind == .bad {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Kit.red.opacity(0.8), lineWidth: 1.5).allowsHitTesting(false)
                }
            }
            .accessibilityElement(children: .contain)
            .padding(.bottom, compact ? 0 : 8)
        }
    }

    private var horizontal: some View {
        HStack(spacing: 10) {
            words
            Spacer(minLength: 8)
            extra.buttonStyle(.pill)
            close
        }
    }

    private var words: some View {
        HStack(spacing: 10) {
            Image(systemName: kind.icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(kind.color).accessibilityHidden(true)
            Text(message).font(.system(size: 13.5, weight: .medium))
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
    }

    private var close: some View {
        Button {
            dismissed = true
            onDismiss()
        } label: {
            Image(systemName: "xmark")
        }
        .buttonStyle(.round(24)).focusable(false)
        .howTo("Dismiss notifications", "Hides this message.").accessibilityLabel("Dismiss notification")
    }
}
