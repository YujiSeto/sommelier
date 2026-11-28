import SwiftUI

import SommelierKit
enum Theme {
    static let accent = Color.orange
    static let card = Color(nsColor: .controlBackgroundColor)
    static let sidebar = Color(nsColor: .underPageBackgroundColor)
    static let subtle = Color.primary.opacity(0.55)
}

/// A titled, rounded panel used throughout the app.
struct Card<Content: View>: View {
    let title: String?
    let content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title)
                    .font(.system(.headline, design: .rounded))
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07))
        )
    }
}

struct StatusPill: View {
    let status: CompatStatus

    private var color: Color {
        switch status {
        case .verified: return .green
        case .playable: return .green
        case .launchable: return .yellow
        case .broken: return .red
        case .unverified: return .secondary
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: status.symbol)
                .font(.caption2)
            Text(status.displayName)
                .font(.caption.weight(.medium))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.15)))
        .foregroundStyle(color)
    }
}

struct InfoRow: View {
    let label: String
    let value: String
    var mono = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(label)
                .font(.caption)
                .foregroundStyle(Theme.subtle)
                .frame(width: 86, alignment: .leading)
            Text(value)
                .font(mono ? .system(.caption, design: .monospaced) : .caption)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.accent.opacity(0.8))
            Text(title)
                .font(.system(.title3, design: .rounded).weight(.semibold))
            Text(message)
                .font(.callout)
                .foregroundStyle(Theme.subtle)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }
}

/// Keyboard-friendly list row selection highlight.
struct RowBackground: View {
    let selected: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(selected ? Theme.accent.opacity(0.14) : Color.clear)
    }
}
