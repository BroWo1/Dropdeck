import Foundation
import Testing
@testable import Dropdeck

struct NextEventTests {
    var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// 10:00 on a fixed day.
    var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 10))! }

    func event(_ id: String, from start: Double, to end: Double, _ change: (inout EventInfo) -> Void = { _ in }) -> EventInfo {
        // Times are hours from midnight of `now`'s day.
        let midnight = calendar.startOfDay(for: now)
        var info = EventInfo(id: id, title: id,
                             start: midnight.addingTimeInterval(start * 3600),
                             end: midnight.addingTimeInterval(end * 3600))
        change(&info)
        return info
    }

    func pick(_ events: [EventInfo]) -> NextEvent {
        NextEvent.pick(from: events, at: now, calendar: calendar)
    }

    @Test func countsDownToTheNextEvent() {
        let later = event("later", from: 14, to: 15)
        let sooner = event("sooner", from: 11, to: 12)
        #expect(pick([later, sooner]) == .upcoming(sooner))
    }

    @Test func eventInProgressWinsAndEndingSoonestFirst() {
        let long = event("long", from: 9, to: 12)
        let short = event("short", from: 9.5, to: 10.5)
        let next = event("next", from: 10.25, to: 11)
        #expect(pick([long, short, next]) == .inProgress(short))
    }

    @Test func eventStartingRightNowIsInProgress() {
        let starting = event("starting", from: 10, to: 11)
        #expect(pick([starting]) == .inProgress(starting))
    }

    @Test func endedTomorrowAllDayDeclinedAndCanceledAreSkipped() {
        let events = [
            event("ended", from: 8, to: 10),
            event("tomorrow", from: 25, to: 26),
            event("allDay", from: 0, to: 24) { $0.isAllDay = true },
            event("declined", from: 11, to: 12) { $0.isDeclined = true },
            event("canceled", from: 12, to: 13) { $0.isCanceled = true },
        ]
        #expect(pick(events) == NextEvent.none)
        let kept = event("kept", from: 23.5, to: 24.5)
        #expect(pick(events + [kept]) == .upcoming(kept))
    }

    @Test func countdownText() {
        #expect(Countdown.text(30) == "1 min")
        #expect(Countdown.text(0) == "1 min")
        #expect(Countdown.text(12 * 60) == "12 min")
        #expect(Countdown.text(12 * 60 + 1) == "13 min")
        #expect(Countdown.text(60 * 60) == "1 h")
        #expect(Countdown.text(125 * 60) == "2 h 5 min")
    }
}
