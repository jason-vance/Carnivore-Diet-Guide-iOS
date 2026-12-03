//
//  ReviewRequestTrigger.swift
//  Carnivore Diet Guide
//
//  Created by Jason Vance on 11/11/26.
//

import Foundation

/// When to show Apple's rating prompt. There are two moments:
/// - Reading: once someone has read at least 5 different articles or recipes, across at least 2
///   days, and has just come back to a list from one. By then they've gotten what the app is for
///   more than once, so the rating reflects real use rather than a first impression. (It used to
///   fire seconds after onboarding, before anything had been read.) Matches Nutrient Logger's
///   `ReviewRequestTrigger`.
/// - The 30-day program: right after the celebration that ends a week, or the whole program.
///
/// Both share one gap between prompts, so neither uses up a prompt the other just asked for.
enum ReviewRequestTrigger {

    static let lastRequestedDateKey = "lastReviewRequestDate"

    static let minimumContentRead = 5
    static let minimumReadingDays = 2
    /// Apple shows the prompt at most 3 times a year, so asking more often only wastes them.
    static let minimumDaysBetweenRequests = 120

    static func shouldRequest(
        contentReadCount: Int,
        readingDayCount: Int,
        lastRequestedDate: Date?,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> Bool {
        guard contentReadCount >= minimumContentRead, readingDayCount >= minimumReadingDays else { return false }
        return isPastGap(since: lastRequestedDate, now: now, calendar: calendar)
    }

    /// After a program milestone celebration closes. Checking in at the end of a week is a high point that says
    /// the program is working for them, so there's no reading threshold, only the gap between prompts. That gap
    /// is longer than the program, so in practice this asks once, at the first milestone they reach (usually
    /// day 7), unless reading asked recently.
    static func shouldRequestAfterProgramMilestone(
        lastRequestedDate: Date?,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> Bool {
        isPastGap(since: lastRequestedDate, now: now, calendar: calendar)
    }

    private static func isPastGap(since lastRequestedDate: Date?, now: Date, calendar: Calendar) -> Bool {
        guard let lastRequestedDate else { return true }
        let daysSinceLastRequest = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: lastRequestedDate),
            to: calendar.startOfDay(for: now)
        ).day ?? 0
        return daysSinceLastRequest >= minimumDaysBetweenRequests
    }
}
