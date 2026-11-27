import Foundation
import Testing
@testable import CupoCore

/// `DateFormatterCache` keeps formatters for reuse. A reused formatter must give exactly the text that a new one configured with the
/// same settings gives, whatever was formatted before it.
@Suite struct DateFormatterCacheTests {
    private let english = Locale(identifier: "en_US_POSIX")

    /// UTC, and Buenos Aires: two calendars with different time zones.
    private var calendars: [Calendar] {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        var buenosAires = Calendar(identifier: .gregorian)
        buenosAires.timeZone = TimeZone(identifier: "America/Argentina/Buenos_Aires") ?? .gmt
        return [utc, buenosAires]
    }

    /// A new formatter, configured the way the cache configures one. The reference for every cached text.
    private func uncached(_ date: Date, pattern: String, calendar: Calendar, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    @Test func aReusedFormatterGivesTheTextOfANewOneForEverySettings() {
        let cache = DateFormatterCache()
        let patterns = ["HH:mm", "h:mm a", "EEEE", "d MMM"]
        // One thousand instants across three years, each formatted with every pattern in every calendar.
        for step in 0..<1_000 {
            let date = Date(timeIntervalSince1970: 1_767_225_600 + Double(step) * 94_608.7)
            for calendar in calendars {
                for pattern in patterns {
                    let cached = cache.string(from: date, pattern: pattern, calendar: calendar, locale: english)
                    #expect(cached == uncached(date, pattern: pattern, calendar: calendar, locale: english), "\(pattern) at \(step)")
                }
            }
        }
    }

    @Test func switchingSettingsBackAndForthGivesEachSettingsOwnText() {
        let cache = DateFormatterCache()
        let instant = Date(timeIntervalSince1970: 1_791_734_040)   // 15:54:00Z on 11 October 2026
        let utc = calendars[0]
        let buenosAires = calendars[1]

        #expect(cache.string(from: instant, pattern: "HH:mm", calendar: utc, locale: english) == "15:54")
        #expect(cache.string(from: instant, pattern: "HH:mm", calendar: buenosAires, locale: english) == "12:54")
        #expect(cache.string(from: instant, pattern: "HH:mm", calendar: utc, locale: english) == "15:54")
        #expect(cache.string(from: instant, pattern: "EEEE", calendar: utc, locale: english) == "Sunday")
    }

    @Test func aCacheThatReachesItsCapacityKeepsFormattingCorrectly() {
        let cache = DateFormatterCache()
        let date = Date(timeIntervalSince1970: 1_791_734_040)
        let calendar = calendars[0]
        // Twice the capacity of distinct patterns: the cache is emptied once and then refilled, and every text stays right.
        for index in 0..<(DateFormatterCache.capacity * 2 + 1) {
            let pattern = "HH:mm '\(index)'"
            #expect(cache.string(from: date, pattern: pattern, calendar: calendar, locale: english)
                    == uncached(date, pattern: pattern, calendar: calendar, locale: english), "\(pattern)")
        }
    }

    /// Counts the texts that differ from the reference, from several threads at once.
    private final class MismatchCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0

        var total: Int {
            lock.withLock { count }
        }

        func add(_ mismatches: Int) {
            lock.withLock { count += mismatches }
        }
    }

    @Test func formattingFromSeveralThreadsAtOnceGivesTheSameTexts() {
        let cache = DateFormatterCache()
        let calendar = calendars[1]
        let counter = MismatchCounter()
        DispatchQueue.concurrentPerform(iterations: 8) { worker in
            var mismatches = 0
            for step in 0..<200 {
                let date = Date(timeIntervalSince1970: 1_791_734_040 + Double(worker * 200 + step) * 61)
                let cached = cache.string(from: date, pattern: "HH:mm", calendar: calendar, locale: english)
                if cached != uncached(date, pattern: "HH:mm", calendar: calendar, locale: english) {
                    mismatches += 1
                }
            }
            counter.add(mismatches)
        }
        #expect(counter.total == 0)
    }
}
