import SwiftUI

// Placeholder bodies for the v1 cards. Each gets real content in its own step.

struct QuickReminderCard: DeckCard {
    static let title = "Quick Reminder"
    static let symbol = "checklist"
    static let size = CardSize.full

    var body: some View {
        CardContainer(title: Self.title, symbol: Self.symbol) { ComingSoon(height: 90) }
    }
}

private struct ComingSoon: View {
    let height: CGFloat

    var body: some View {
        Text("Coming soon")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: height, alignment: .bottomLeading)
    }
}
