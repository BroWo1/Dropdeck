import CoreGraphics
import Foundation
import Testing
@testable import Dropdeck

@MainActor
struct DeckGeometryTests {
    // 310 wide with 10 spacing gives 150-point halves.
    let width: CGFloat = 310
    let spacing: CGFloat = 10

    func layout(_ sizes: [CardSize], stretch: Bool) -> DeckGeometry.Result {
        DeckGeometry.layout(sizes: sizes, width: width, spacing: spacing, stretchLoneHalves: stretch) { _, _ in 40 }
    }

    @Test func pairsAdjacentHalves() {
        let result = layout([.half, .half, .full], stretch: true)
        #expect(result.frames == [
            CGRect(x: 0, y: 0, width: 150, height: 40),
            CGRect(x: 160, y: 0, width: 150, height: 40),
            CGRect(x: 0, y: 50, width: 310, height: 40),
        ])
        #expect(result.height == 90)
    }

    @Test func loneHalfStretchesInNormalMode() {
        let result = layout([.half, .full], stretch: true)
        #expect(result.frames[0].width == 310)
        #expect(result.emptySlots.isEmpty)
    }

    @Test func loneHalfLeavesEmptySlotInEditMode() {
        let result = layout([.full, .half], stretch: false)
        #expect(result.frames[1] == CGRect(x: 0, y: 50, width: 150, height: 40))
        #expect(result.emptySlots == [CGRect(x: 160, y: 50, width: 150, height: 40)])
    }

    @Test func packsInOrderWithoutPullingHalvesForward() {
        let result = layout([.half, .full, .half, .half], stretch: true)
        #expect(result.frames[0] == CGRect(x: 0, y: 0, width: 310, height: 40))
        #expect(result.frames[2] == CGRect(x: 0, y: 100, width: 150, height: 40))
        #expect(result.frames[3] == CGRect(x: 160, y: 100, width: 150, height: 40))
    }

    @Test func pairedRowUsesTallerCardHeight() {
        let result = DeckGeometry.layout(sizes: [.half, .half], width: width, spacing: spacing, stretchLoneHalves: true) { index, _ in
            index == 0 ? 30 : 70
        }
        #expect(result.frames.map(\.height) == [70, 70])
    }

    @Test func dropIndexFindsEmptySlotNextToLoneHalf() {
        // Others: [full, half]. Pointer over the empty slot right of the lone half.
        let index = DeckGeometry.dropIndex(
            dragged: .half, rest: [.full, .half], center: CGPoint(x: 235, y: 70),
            current: 0, width: width, spacing: spacing, tileHeight: 40
        )
        #expect(index == 2)
    }

    @Test func dropIndexMovesFullCardToTop() {
        let index = DeckGeometry.dropIndex(
            dragged: .full, rest: [.full, .full], center: CGPoint(x: 155, y: 15),
            current: 2, width: width, spacing: spacing, tileHeight: 40
        )
        #expect(index == 0)
    }

    @Test func dropIndexHoldsWithinHysteresis() {
        // Current slot 0 has center y=20, slot 1 has y=70. A pointer at y=47
        // is slightly nearer slot 1, but not by more than the hysteresis.
        let index = DeckGeometry.dropIndex(
            dragged: .full, rest: [.full], center: CGPoint(x: 155, y: 47),
            current: 0, width: width, spacing: spacing, tileHeight: 40
        )
        #expect(index == 0)
    }

    @Test func fullCardMovingDownPassesHalfPairWhole() {
        // Order [full, half, half], dragging the full card below the pair.
        // Inserting between the halves gives the full card the same slot,
        // but would split the pair onto two rows; it must land after the pair.
        let index = DeckGeometry.dropIndex(
            dragged: .full, rest: [.half, .half], center: CGPoint(x: 155, y: 70),
            current: 0, width: width, spacing: spacing, tileHeight: 40
        )
        #expect(index == 2)
    }

    @Test func fullCardNeverLandsInsideAPair() {
        // Rows of the others: [full] [half half] [full]. Sweep the pointer
        // top to bottom; no result may fall between the two halves (index 2).
        let rest: [CardSize] = [.full, .half, .half, .full]
        var current = 0
        for y in stride(from: 0, through: 200, by: 5) {
            current = DeckGeometry.dropIndex(
                dragged: .full, rest: rest, center: CGPoint(x: 155, y: CGFloat(y)),
                current: current, width: width, spacing: spacing, tileHeight: 40
            )
            #expect(current != 2, "split the pair at y=\(y)")
        }
        #expect(current == 4)
    }

    @Test func halfCardCanStillJoinAPair() {
        // A half card dropped onto the right half of a pair takes that spot
        // and the displaced half moves to the next row.
        let index = DeckGeometry.dropIndex(
            dragged: .half, rest: [.half, .half], center: CGPoint(x: 235, y: 20),
            current: 2, width: width, spacing: spacing, tileHeight: 40
        )
        #expect(index == 1)
    }
}

@MainActor
struct DeckStoreTests {
    func freshDefaults() -> UserDefaults {
        let name = "DeckStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func untouchedLegacyDeckKeepsItsOrder() {
        let store = DeckStore(defaults: freshDefaults())
        #expect(store.order == CardID.legacyOrder)
        #expect(store.hidden.isEmpty)
    }

    @Test func moveAndHidePersist() {
        let defaults = freshDefaults()
        let store = DeckStore(defaults: defaults)
        store.move(.appBundles, to: 0)
        store.hide(.keepAwake)

        let reloaded = DeckStore(defaults: defaults)
        #expect(reloaded.order == [.appBundles] + CardID.legacyOrder.filter { $0 != .appBundles && $0 != .keepAwake })
        #expect(reloaded.hidden == [.keepAwake])
    }

    @Test func showAppendsToEnd() {
        let store = DeckStore(defaults: freshDefaults())
        store.hide(.topProcesses)
        store.show(.topProcesses)
        #expect(store.order.last == .topProcesses)
    }

    @Test func nudgeClampsAtEdges() {
        let store = DeckStore(defaults: freshDefaults())
        store.nudge(.topProcesses, by: -1)
        #expect(store.order.first == .topProcesses)
        store.nudge(.appBundles, by: 1)
        #expect(store.order.last == .appBundles)
    }

    @Test func unknownStoredIDsAreDropped() {
        let defaults = freshDefaults()
        defaults.set(["appBundles", "retiredCard", "appBundles"], forKey: "deck.order")
        defaults.set(["keepAwake"], forKey: "deck.hidden")
        let store = DeckStore(defaults: defaults)
        #expect(store.order == [.appBundles] + CardID.allCases.filter { $0 != .appBundles && $0 != .keepAwake })
        #expect(store.hidden == [.keepAwake])
    }

    @Test func savedOrderFromBeforeTheSplitKeepsItsPlace() {
        // An order saved when Top Processes was the "performance" card.
        let defaults = freshDefaults()
        defaults.set(["performance", "nextEvent", "keepAwake", "quickReminder", "appBundles"], forKey: "deck.order")
        defaults.set([String](), forKey: "deck.hidden")
        let store = DeckStore(defaults: defaults)
        // New cards are appended with the half-width status cards in pairs.
        #expect(store.order == [
            .topProcesses, .nextEvent, .keepAwake, .quickReminder, .appBundles,
            .activity, .memoryStatus, .thermalStatus, .batteryStatus, .storageStatus,
            .network, .drives,
        ])
    }
}

@MainActor
struct CardGroupTests {
    @Test func performanceCardsShareACategory() {
        let performance: Set<CardID> = [.topProcesses, .activity, .memoryStatus, .thermalStatus, .batteryStatus, .storageStatus, .network]
        #expect(Set(CardID.allCases.filter { $0.category == .performance }) == performance)
        #expect(CardID.allCases.filter { $0.category == nil } == [.nextEvent, .keepAwake, .quickReminder, .appBundles, .drives])
    }

    @Test func groupsPerformanceFirstThenOther() {
        // Hidden in a mixed order; the grouping sorts by category.
        let groups = CardGroup.grouping([.keepAwake, .batteryStatus, .appBundles, .activity])
        #expect(groups == [
            CardGroup(category: .performance, cards: [.batteryStatus, .activity]),
            CardGroup(category: nil, cards: [.keepAwake, .appBundles]),
        ])
        #expect(groups.map(\.title) == ["Performance", "Other"])
    }

    @Test func emptyGroupsAreLeftOut() {
        #expect(CardGroup.grouping([.nextEvent]) == [CardGroup(category: nil, cards: [.nextEvent])])
        #expect(CardGroup.grouping([]).isEmpty)
    }
}
