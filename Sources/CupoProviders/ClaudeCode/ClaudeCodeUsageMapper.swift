import Foundation
import CupoCore

/// Maps the body of `GET /api/oauth/usage` to a `ProviderReading`. Pure: no I/O, so the mapping is tested on its own.
enum ClaudeCodeUsageMapper {
    /// Maps a 200 response body. Throws `ProviderError` when the body is not a JSON object or reports no window.
    static func reading(from body: Data, planName: String?) throws -> ProviderReading {
        let root = try parseObject(body)
        let windows = windows(in: root)
        guard !windows.isEmpty else {
            throw ClaudeCodeFailure.noLimits
        }
        return ProviderReading(
            windows: windows,
            planName: planName,
            accountLabel: nil,
            facts: weeklyBreakdownFacts(in: root) + extraUsageFacts(in: root),
            source: .liveAPI
        )
    }

    /// The top-level JSON object of the body. Anything else is a response Cupo cannot read.
    private static func parseObject(_ body: Data) throws -> JSONValue {
        let root: JSONValue
        do {
            root = try JSONValue.parse(body)
        } catch {
            throw ClaudeCodeFailure.unreadable
        }
        guard root.objectValue != nil else {
            throw ClaudeCodeFailure.unreadable
        }
        return root
    }

    /// The windows of the response. The `limits` array is the provider’s own list of its limits, so when it yields any
    /// window, that list is the list of windows, in its order. Only when it yields none are the named fields read: the
    /// five-hour and weekly fields and the model-specific weekly fields.
    private static func windows(in root: JSONValue) -> [QuotaWindow] {
        let fromLimits = limitWindows(root["limits"], root: root)
        if !fromLimits.isEmpty {
            return fromLimits
        }
        let core = [
            standardWindow(root["five_hour"], .fiveHour),
            standardWindow(root["seven_day"], .weekly),
        ].compactMap { $0 }
        let models = [
            modelWindow(root["seven_day_opus"], id: "weekly_opus", title: String(localized: "Weekly · Opus")),
            modelWindow(root["seven_day_sonnet"], id: "weekly_sonnet", title: String(localized: "Weekly · Sonnet")),
        ].compactMap { $0 }
        return core + models
    }

    /// A standard window from one top-level object. An object without a numeric `utilization` produces no window.
    private static func standardWindow(_ field: JSONValue, _ standard: StandardWindow) -> QuotaWindow? {
        guard let percent = field["utilization"].doubleValue else {
            return nil
        }
        return makeWindow(standard, percent: percent, resetsField: field["resets_at"])
    }

    /// A weekly window of one model, from a top-level object. The model windows are not standard windows, so they keep their own id and title.
    private static func modelWindow(_ field: JSONValue, id: String, title: String) -> QuotaWindow? {
        guard let percent = field["utilization"].doubleValue else {
            return nil
        }
        return makeWindow(id: id, kind: .weekly, title: title, percent: percent,
                          resetsField: field["resets_at"], duration: StandardWindow.weekly.duration)
    }

    /// A standard window from a percentage in `0...100`.
    private static func makeWindow(_ standard: StandardWindow, percent: Double, resetsField: JSONValue) -> QuotaWindow {
        makeWindow(id: standard.id, kind: standard.kind, title: standard.title, percent: percent,
                   resetsField: resetsField, duration: standard.duration)
    }

    /// Builds one window from a percentage in `0...100`. A window whose `resets_at` is null and that has no usage
    /// has not started yet, so it carries the not-started note. Only a JSON null counts, not an unparseable date.
    private static func makeWindow(
        id: String,
        kind: WindowKind,
        title: String,
        percent: Double,
        resetsField: JSONValue,
        duration: TimeInterval
    ) -> QuotaWindow {
        let parsedDate = FlexibleDateParser.date(from: resetsField)
        let notStarted = resetsField.isNull && percent == 0
        return QuotaWindow(
            id: id,
            kind: kind,
            title: title,
            usedFraction: percent / 100,
            resetsAt: parsedDate,
            duration: duration,
            note: notStarted ? ClaudeCodeFailure.notStarted : nil
        )
    }

    /// The windows of the `limits` array, in its order. When two entries name the same window, the first one wins.
    private static func limitWindows(_ limits: JSONValue, root: JSONValue) -> [QuotaWindow] {
        var windows: [QuotaWindow] = []
        for entry in limits.arrayValue ?? [] {
            guard let window = limitWindow(entry, root: root), !windows.contains(where: { $0.id == window.id }) else {
                continue
            }
            windows.append(window)
        }
        return windows
    }

    /// One `limits` entry as a window. `session` is the five-hour window and `weekly_all` the weekly one; any other
    /// entry of the weekly group is a weekly window named by its scope, or by its kind when it has no scope.
    private static func limitWindow(_ entry: JSONValue, root: JSONValue) -> QuotaWindow? {
        guard let percent = entry["percent"].doubleValue else {
            return nil
        }
        let kind = entry["kind"].stringValue ?? ""
        if kind == "session" {
            let resets = !entry["resets_at"].isNull ? entry["resets_at"] : root["five_hour"]["resets_at"]
            return makeWindow(.fiveHour, percent: percent, resetsField: resets)
        }
        if kind == "weekly_all" {
            let resets = !entry["resets_at"].isNull ? entry["resets_at"] : root["seven_day"]["resets_at"]
            return makeWindow(.weekly, percent: percent, resetsField: resets)
        }
        let key = ClaudeCodeText.nonBlank(entry["scope"].stringValue) ?? kind
        guard entry["group"].stringValue == "weekly", !key.isEmpty else {
            return nil
        }
        return makeWindow(
            id: "weekly_\(key)", kind: .weekly, title: String(localized: "Weekly · \(ClaudeCodeText.titleCase(key))"),
            percent: percent, resetsField: entry["resets_at"], duration: StandardWindow.weekly.duration
        )
    }

    /// The "Weekly usage by product" fact: every product of `seven_day_breakdown` that used some of the week, in the order
    /// given. No fact is made when no product used anything.
    private static func weeklyBreakdownFacts(in root: JSONValue) -> [UsageFact] {
        let shares = (root["seven_day_breakdown"]["rows"].arrayValue ?? []).compactMap(productShare)
        guard !shares.isEmpty else {
            return []
        }
        return [UsageFact(label: String(localized: "Weekly usage by product"), value: shares.joined(separator: " · "))]
    }

    /// A product above zero as "Claude Code 100%", or `nil` for a product at zero or without a name. A product known only by
    /// its key is named by the key in title case. A share that rounds to zero but is above it reads "<1%", so that a product
    /// that did use the week is never shown as unused.
    private static func productShare(_ row: JSONValue) -> String? {
        guard let percent = row["percent"].doubleValue, percent.isFinite, percent > 0,
              let name = ClaudeCodeText.nonBlank(row["display_name"].stringValue)
                ?? ClaudeCodeText.nonBlank(row["key"].stringValue).map(ClaudeCodeText.titleCase) else {
            return nil
        }
        let whole = min(percent.rounded(), 100)
        guard whole >= 1, let shown = Int(exactly: whole) else {
            return "\(name) <1%"
        }
        return "\(name) \(shown)%"
    }

    /// The extra-usage fact, present only while extra usage is enabled.
    private static func extraUsageFacts(in root: JSONValue) -> [UsageFact] {
        let extra = root["extra_usage"]
        guard extra["is_enabled"].boolValue == true else {
            return []
        }
        let value: String
        // A negative value is no share of the limit, and `Int(exactly:)` keeps an absurd number from trapping. Either way
        // the fact says only that extra usage is enabled.
        if let utilization = extra["utilization"].doubleValue, utilization >= 0,
           let percent = Int(exactly: utilization.rounded()) {
            // The count is written as text, so that the locale does not group its digits ("1.234%").
            value = String(localized: "\(String(percent))% of the monthly limit used")
        } else {
            value = String(localized: "Enabled")
        }
        return [UsageFact(label: String(localized: "Extra usage"), value: value)]
    }
}
