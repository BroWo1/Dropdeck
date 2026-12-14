import Foundation

/// The parts of a calendar event the card needs, copied out of EventKit so
/// the picking logic can be tested without a calendar.
nonisolated struct EventInfo: Equatable, Identifiable, Sendable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay = false
    /// The user declined the invitation.
    var isDeclined = false
    var isCanceled = false
}

/// What the card shows at a given moment.
nonisolated enum NextEvent: Equatable, Sendable {
    /// An event that has started and not yet ended: show the time left.
    case inProgress(EventInfo)
    /// The next event today: count down to it.
    case upcoming(EventInfo)
    /// Nothing more today.
    case none

    /// Prefers an event in progress (the one ending soonest), then the next
    /// one to start before the end of today. All-day, declined and cancelled
    /// events are left out.
    static func pick(from events: [EventInfo], at now: Date, calendar: Calendar = .current) -> NextEvent {
        guard let endOfDay = calendar.dateInterval(of: .day, for: now)?.end else { return .none }
        let candidates = events.filter {
            !$0.isAllDay && !$0.isDeclined && !$0.isCanceled && $0.end > now && $0.start < endOfDay
        }
        if let current = candidates.filter({ $0.start <= now }).min(by: { $0.end < $1.end }) {
            return .inProgress(current)
        }
        if let next = candidates.min(by: { $0.start < $1.start }) {
            return .upcoming(next)
        }
        return .none
    }
}

nonisolated enum Countdown {
    /// "45 min", "1 h", "2 h 5 min". Rounds up, so an event starting in 30
    /// seconds reads "1 min" rather than "0 min".
    static func text(_ interval: TimeInterval) -> String {
        let minutes = max(Int((interval / 60).rounded(.up)), 1)
        let hours = minutes / 60
        let rest = minutes % 60
        switch (hours, rest) {
        case (0, _): return "\(rest) min"
        case (_, 0): return "\(hours) h"
        default: return "\(hours) h \(rest) min"
        }
    }
}
