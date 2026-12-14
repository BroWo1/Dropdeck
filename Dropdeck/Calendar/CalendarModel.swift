import AppKit
import EventKit

/// Today's events from every calendar in the Calendar app, read with EventKit.
@Observable
final class CalendarModel {
    static let shared = CalendarModel()

    enum Access: Equatable {
        case notDetermined
        /// Declined, restricted, or write-only: events can't be read.
        case denied
        case granted
    }

    private(set) var access: Access
    /// Today's events that haven't ended, as of the last fetch.
    private(set) var events: [EventInfo] = []

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var observer: NSObjectProtocol?

    init() {
        access = Self.currentAccess()
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    /// Shows the system prompt. Called from the card's button, never at launch.
    func requestAccess() async {
        _ = try? await store.requestFullAccessToEvents()
        access = Self.currentAccess()
        refresh()
    }

    /// Rereads today's remaining events. Cheap: one day from the local store.
    func refresh() {
        access = Self.currentAccess()
        guard access == .granted else {
            events = []
            return
        }
        let now = Date()
        guard let endOfDay = Calendar.current.dateInterval(of: .day, for: now)?.end else { return }
        let predicate = store.predicateForEvents(withStart: now, end: endOfDay, calendars: nil)
        events = store.events(matching: predicate).map(EventInfo.init)
    }

    static func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }
}

private extension EventInfo {
    nonisolated init(_ event: EKEvent) {
        let declined = event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
        let title = (event.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(
            // Repeating events share an identifier, so add the start time.
            id: event.calendarItemIdentifier + "@" + String(event.startDate.timeIntervalSinceReferenceDate),
            title: title.isEmpty ? "Untitled" : title,
            start: event.startDate,
            end: event.endDate,
            isAllDay: event.isAllDay,
            isDeclined: declined,
            isCanceled: event.status == .canceled
        )
    }
}
