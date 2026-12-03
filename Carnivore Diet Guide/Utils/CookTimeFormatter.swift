//
//  CookTimeFormatter.swift
//  Carnivore Diet Guide
//
//  Created by Jason Vance on 2/13/24.
//

import Foundation

/// The singular forms are spelled out here, since there's no string catalog to supply plural variants.
enum CookTimeFormatter {
    static func formatMinutes(_ cookTimeMinutes: UInt) -> String {
        let hours = cookTimeMinutes / 60
        let minutes = cookTimeMinutes % 60

        var rv: String = ""
        if hours > 0 {
            rv += hours == 1
                ? String(localized: "1hr", comment: "Abbreviation for one hour")
                : String(localized: "\(hours)hrs", comment: "Abbreviation for hours")
        }
        if minutes > 0 || hours == 0 {
            if hours > 0 {
                rv += " "
            }
            rv += minutes == 1
                ? String(localized: "1min", comment: "Abbreviation for one minute")
                : String(localized: "\(minutes)mins", comment: "Abbreviation for minutes")
        }
        return rv
    }
}
