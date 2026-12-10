import XCTest
@testable import DayForge

final class DayPlannerTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
    }

    private func planner() -> DayPlanner {
        var p = DayPlanner(calendar: calendar)
        p.workStartMinute = 9 * 60
        p.workEndMinute = 17 * 60
        return p
    }

    func testOverdueOutranksHighPriorityNoDate() {
        let now = date(10, 8)
        let overdue = PlannerTask(id: UUID(), title: "Overdue", durationMinutes: 30, priority: 1, dueDate: date(8, 12))
        let high = PlannerTask(id: UUID(), title: "High", durationMinutes: 30, priority: 2, dueDate: nil)
        let p = planner()
        XCTAssertGreaterThan(p.score(overdue, now: now).value, p.score(high, now: now).value)
        XCTAssertEqual(p.score(overdue, now: now).reason, "Overdue")
    }

    func testTasksAvoidMeetings() {
        let now = date(10, 8)
        let busy = [BusyInterval(start: date(10, 9), end: date(10, 11))]
        let task = PlannerTask(id: UUID(), title: "Write", durationMinutes: 60, priority: 2, dueDate: nil)
        let plan = planner().plan(tasks: [task], busy: busy, day: now, now: now)
        XCTAssertEqual(plan.blocks.count, 1)
        XCTAssertEqual(plan.blocks[0].start, date(10, 11))
    }

    func testTodayStartsAtNextSlotAfterNow() {
        let now = date(10, 13, 2)
        let task = PlannerTask(id: UUID(), title: "Now", durationMinutes: 30, priority: 1, dueDate: nil)
        let plan = planner().plan(tasks: [task], busy: [], day: now, now: now)
        XCTAssertEqual(plan.blocks.first?.start, date(10, 13, 5))
    }

    func testTooLongTaskIsUnscheduledAndBlocksNeverOverlap() {
        let now = date(10, 8)
        let tasks = (0..<6).map { PlannerTask(id: UUID(), title: "T\($0)", durationMinutes: 90, priority: 1, dueDate: nil) }
        let plan = planner().plan(tasks: tasks, busy: [], day: now, now: now)
        XCTAssertEqual(plan.blocks.count + plan.unscheduledIDs.count, 6)
        XCTAssertFalse(plan.unscheduledIDs.isEmpty)
        for (a, b) in zip(plan.blocks, plan.blocks.dropFirst()) {
            XCTAssertLessThanOrEqual(a.end, b.start)
        }
        XCTAssertLessThanOrEqual(plan.blocks.last!.end, date(10, 17))
    }

    func testHigherScoreGetsEarlierSlot() {
        let now = date(10, 8)
        let low = PlannerTask(id: UUID(), title: "Low", durationMinutes: 30, priority: 0, dueDate: nil)
        let urgent = PlannerTask(id: UUID(), title: "Urgent", durationMinutes: 30, priority: 3, dueDate: nil)
        let plan = planner().plan(tasks: [low, urgent], busy: [], day: now, now: now)
        XCTAssertEqual(plan.blocks.first?.title, "Urgent")
    }
}

final class VoiceParserTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    // Tuesday 10 March 2026, 10:00 UTC
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 10))! }

    private func parser() -> VoiceParser { VoiceParser(calendar: calendar) }

    func testSplitsMultipleIntents() {
        let intents = parser().parse("Remind me to send the proposal tomorrow at 3pm. Invoice Acme for $1,200 and call Rivera on Friday", now: now)
        XCTAssertEqual(intents.map(\.kind), [.task, .invoice, .followUp])
    }

    func testTaskTitleAndDate() throws {
        let intent = try XCTUnwrap(parser().parse("remind me to send the proposal tomorrow at 3pm", now: now).first)
        XCTAssertEqual(intent.title, "Send the proposal")
        XCTAssertEqual(intent.dueDate, calendar.date(from: DateComponents(year: 2026, month: 3, day: 11, hour: 15)))
    }

    func testInvoiceClientAndAmount() throws {
        let intent = try XCTUnwrap(parser().parse("invoice Acme Corp for $1,250.50 due friday", now: now).first)
        XCTAssertEqual(intent.kind, .invoice)
        XCTAssertEqual(intent.clientName, "Acme Corp")
        XCTAssertEqual(intent.amount, 1250.5)
        XCTAssertEqual(intent.dueDate, calendar.date(from: DateComponents(year: 2026, month: 3, day: 13, hour: 17)))
    }

    func testFollowUpAndPriorityAndDuration() throws {
        let intent = try XCTUnwrap(parser().parse("urgent follow up with Sam Rivera for 20 minutes tomorrow morning", now: now).first)
        XCTAssertEqual(intent.kind, .followUp)
        XCTAssertEqual(intent.clientName, "Sam Rivera")
        XCTAssertEqual(intent.priority, 3)
        XCTAssertEqual(intent.durationMinutes, 20)
        XCTAssertEqual(intent.dueDate, calendar.date(from: DateComponents(year: 2026, month: 3, day: 11, hour: 9)))
    }

    func testBareTimeInThePastRollsToTomorrow() {
        let date = DateHints.resolve("call at 9am", now: now, calendar: calendar)
        XCTAssertEqual(date, calendar.date(from: DateComponents(year: 2026, month: 3, day: 11, hour: 9)))
    }

    func testNoDateReturnsNil() {
        XCTAssertNil(DateHints.resolve("tidy the desk", now: now, calendar: calendar))
    }
}

final class EntitlementPolicyTests: XCTestCase {
    func testTierMapping() {
        XCTAssertEqual(EntitlementPolicy.tier(for: []), .free)
        XCTAssertEqual(EntitlementPolicy.tier(for: [ProductID.proYearly]), .pro)
        XCTAssertEqual(EntitlementPolicy.tier(for: [ProductID.proMonthly, ProductID.businessMonthly]), .business)
        XCTAssertEqual(EntitlementPolicy.tier(for: [ProductID.themePack]), .free)
    }

    func testFeatureGating() {
        XCTAssertFalse(EntitlementPolicy.isAllowed(.aiPlanning, tier: .free))
        XCTAssertTrue(EntitlementPolicy.isAllowed(.aiPlanning, tier: .pro))
        XCTAssertFalse(EntitlementPolicy.isAllowed(.invoices, tier: .pro))
        XCTAssertTrue(EntitlementPolicy.isAllowed(.invoices, tier: .business))
        XCTAssertTrue(EntitlementPolicy.isAllowed(.voiceCapture, tier: .business))
    }

    func testOverrideOnlyWhenAvailable() {
        XCTAssertEqual(EntitlementPolicy.effectiveTier(entitledProductIDs: [], overrideTier: .business, overrideAvailable: false), .free)
        XCTAssertEqual(EntitlementPolicy.effectiveTier(entitledProductIDs: [], overrideTier: .business, overrideAvailable: true), .business)
        XCTAssertEqual(EntitlementPolicy.effectiveTier(entitledProductIDs: [ProductID.businessMonthly], overrideTier: .pro, overrideAvailable: true), .business)
        XCTAssertTrue(EntitlementPolicy.developerOverrideAvailable(isDebugBuild: false, receiptName: "sandboxReceipt"))
        XCTAssertFalse(EntitlementPolicy.developerOverrideAvailable(isDebugBuild: false, receiptName: "receipt"))
    }

    func testAICreditsAndTaskLimit() {
        XCTAssertTrue(EntitlementPolicy.canRunAIPlan(tier: .free, credits: 1))
        XCTAssertFalse(EntitlementPolicy.canRunAIPlan(tier: .free, credits: 0))
        XCTAssertTrue(EntitlementPolicy.canRunAIPlan(tier: .pro, credits: 0))
        XCTAssertFalse(EntitlementPolicy.canAddTask(activeTaskCount: EntitlementPolicy.freeActiveTaskLimit, tier: .free))
        XCTAssertTrue(EntitlementPolicy.canAddTask(activeTaskCount: 500, tier: .pro))
    }
}

final class InvoiceMathTests: XCTestCase {
    func testTotalsAndTax() {
        let lines = [InvoiceLine(details: "Design", quantity: 2, unitPrice: 150), InvoiceLine(details: "Hosting", quantity: 1, unitPrice: 49.99)]
        XCTAssertEqual(InvoiceMath.subtotal(lines), 349.99, accuracy: 0.001)
        XCTAssertEqual(InvoiceMath.tax(subtotal: 349.99, ratePercent: 8.25), 28.87, accuracy: 0.001)
        XCTAssertEqual(InvoiceMath.total(lines, taxRatePercent: 0), 349.99, accuracy: 0.001)
    }

    func testNumbering() {
        XCTAssertEqual(InvoiceMath.nextNumber(existing: []), "INV-0001")
        XCTAssertEqual(InvoiceMath.nextNumber(existing: ["INV-0007", "INV-0002", "custom"]), "INV-0008")
    }

    func testOverdueOnlyWhenSent() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let due = calendar.date(from: DateComponents(year: 2026, month: 3, day: 1))!
        let now = calendar.date(from: DateComponents(year: 2026, month: 3, day: 5))!
        XCTAssertTrue(InvoiceMath.isOverdue(dueDate: due, status: .sent, now: now, calendar: calendar))
        XCTAssertFalse(InvoiceMath.isOverdue(dueDate: due, status: .paid, now: now, calendar: calendar))
        XCTAssertFalse(InvoiceMath.isOverdue(dueDate: due, status: .draft, now: now, calendar: calendar))
    }
}

final class WidgetSnapshotTests: XCTestCase {
    func testCodableRoundTripAndProgress() throws {
        let snapshot = WidgetSnapshot.placeholder
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: data)
        XCTAssertEqual(decoded, snapshot)
        XCTAssertEqual(decoded.progress, 3.0 / 8.0, accuracy: 0.0001)
        XCTAssertTrue(decoded.isUnlocked)
    }
}
