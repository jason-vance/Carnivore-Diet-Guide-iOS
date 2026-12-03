//
//  ReviewRequestTriggerTests.swift
//  Carnivore Diet Guide Tests
//
//  Created by Jason Vance on 12/3/26.
//

import XCTest
@testable import Carnivore_Diet_Guide

class ReviewRequestTriggerTests: XCTestCase {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 9))!
    }

    private func daysAgo(_ days: Int) -> Date {
        calendar.date(byAdding: .day, value: -days, to: now)!
    }

    private let gap = ReviewRequestTrigger.minimumDaysBetweenRequests

    // MARK: Reading

    func testReadingAsksOnceEnoughHasBeenReadAcrossEnoughDays() {
        XCTAssertTrue(ReviewRequestTrigger.shouldRequest(
            contentReadCount: ReviewRequestTrigger.minimumContentRead,
            readingDayCount: ReviewRequestTrigger.minimumReadingDays,
            lastRequestedDate: nil,
            now: now,
            calendar: calendar
        ))
    }

    func testReadingWaitsForEnoughContent() {
        XCTAssertFalse(ReviewRequestTrigger.shouldRequest(
            contentReadCount: ReviewRequestTrigger.minimumContentRead - 1,
            readingDayCount: ReviewRequestTrigger.minimumReadingDays,
            lastRequestedDate: nil,
            now: now,
            calendar: calendar
        ))
    }

    func testReadingWaitsForEnoughDays() {
        XCTAssertFalse(ReviewRequestTrigger.shouldRequest(
            contentReadCount: ReviewRequestTrigger.minimumContentRead,
            readingDayCount: ReviewRequestTrigger.minimumReadingDays - 1,
            lastRequestedDate: nil,
            now: now,
            calendar: calendar
        ))
    }

    func testReadingWaitsOutTheGapSinceTheLastPrompt() {
        let ask = { (lastRequested: Date) in
            ReviewRequestTrigger.shouldRequest(
                contentReadCount: 50,
                readingDayCount: 20,
                lastRequestedDate: lastRequested,
                now: self.now,
                calendar: self.calendar
            )
        }
        XCTAssertFalse(ask(daysAgo(gap - 1)))
        XCTAssertTrue(ask(daysAgo(gap)))
    }

    // MARK: Program milestones

    func testMilestoneAsksWhenNeverAskedEvenWithNothingRead() {
        XCTAssertTrue(ReviewRequestTrigger.shouldRequestAfterProgramMilestone(
            lastRequestedDate: nil,
            now: now,
            calendar: calendar
        ))
    }

    func testMilestoneDoesNotAskAgainWithinTheProgram() {
        // Asked at day 7, so day 14, 21 and 30 stay quiet.
        for daysSinceDay7 in [7, 14, 23] {
            XCTAssertFalse(ReviewRequestTrigger.shouldRequestAfterProgramMilestone(
                lastRequestedDate: daysAgo(daysSinceDay7),
                now: now,
                calendar: calendar
            ))
        }
    }

    func testMilestoneWaitsOutTheGapSinceTheLastPrompt() {
        XCTAssertFalse(ReviewRequestTrigger.shouldRequestAfterProgramMilestone(
            lastRequestedDate: daysAgo(gap - 1),
            now: now,
            calendar: calendar
        ))
        XCTAssertTrue(ReviewRequestTrigger.shouldRequestAfterProgramMilestone(
            lastRequestedDate: daysAgo(gap),
            now: now,
            calendar: calendar
        ))
    }
}
