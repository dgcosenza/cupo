import Foundation
import Testing
@testable import CupoCore

/// Sanitized provider responses from `docs/fixtures`, embedded verbatim and read with the tolerant helpers.
@Suite struct ProviderPayloadParsingTests {
    /// `docs/fixtures/claude-usage-max-plan.json`.
    private let claudeUsage = #"{"five_hour":{"utilization":62.5,"resets_at":"2026-10-11T20:49:59.918614+00:00"},"seven_day":{"utilization":41.0,"resets_at":"2026-10-18T07:59:59.918643+00:00"},"seven_day_opus":{"utilization":88.0,"resets_at":"2026-10-18T07:59:59.918643+00:00"},"seven_day_sonnet":{"utilization":12.0,"resets_at":"2026-10-18T07:59:59.918643+00:00"},"seven_day_oauth_apps":null,"extra_usage":{"is_enabled":true,"monthly_limit":5000,"used_credits":1250,"utilization":25.0,"currency":"USD"}}"# + "\n"

    /// `docs/fixtures/codex-wham-usage.json`.
    private let codexUsage = #"{"user_id":"user-FAKE","account_id":"00000000-1111-2222-3333-444444444444","email":"person@example.com","plan_type":"plus","rate_limit":{"allowed":true,"limit_reached":false,"primary_window":{"used_percent":22,"limit_window_seconds":18000,"reset_after_seconds":17086,"reset_at":1791751107},"secondary_window":{"used_percent":11,"limit_window_seconds":604800,"reset_after_seconds":561845,"reset_at":1792295866}},"code_review_rate_limit":null,"additional_rate_limits":null,"model_usage":{"gpt-6-astra":{"available":true,"available_at":null,"credits_would_enable":false}},"credits":{"has_credits":false,"unlimited":false,"overage_limit_reached":false,"balance":"0","approx_local_messages":[0,0],"approx_cloud_messages":[0,0]},"spend_control":{"reached":false,"individual_limit":null},"rate_limit_reached_type":null,"promo":null,"rate_limit_reset_credits":{"available_count":2,"applicable_available_count":0}}"# + "\n"

    @Test func claudeUsagePayloadKeepsPercentagesNullsAndTimestamps() throws {
        let value = try JSONValue.parse(claudeUsage)
        #expect(value["five_hour"]["utilization"].doubleValue == 62.5)
        let reset = FlexibleDateParser.date(from: value["five_hour"]["resets_at"])
        #expect(abs((reset?.timeIntervalSince1970 ?? 0) - 1_791_751_799.918614) < 0.001)
        #expect(value["seven_day_oauth_apps"].isNull)
        #expect(value["extra_usage"]["is_enabled"].boolValue == true)
        #expect(value["extra_usage"]["monthly_limit"].intValue == 5000)
        #expect(value["extra_usage"]["currency"].stringValue == "USD")
    }

    @Test func codexUsagePayloadKeepsBooleansNullsAndEpochSeconds() throws {
        let value = try JSONValue.parse(codexUsage)
        let primary = value["rate_limit"]["primary_window"]
        #expect(primary["used_percent"].doubleValue == 22)
        #expect(primary["limit_window_seconds"].intValue == 18_000)
        #expect(primary["reset_at"].intValue == 1_791_751_107)
        #expect(FlexibleDateParser.date(from: primary["reset_at"]) == Date(timeIntervalSince1970: 1_791_751_107))
        #expect(value["rate_limit"]["allowed"] == .bool(true))
        #expect(value["rate_limit"]["limit_reached"] == .bool(false))
        #expect(value["code_review_rate_limit"].isNull)
        #expect(value["model_usage"]["gpt-6-astra"]["available_at"].isNull)
        #expect(value["credits"]["balance"].stringValue == "0")
        #expect(value["credits"]["approx_local_messages"][1].intValue == 0)
        #expect(value["rate_limit_reset_credits"]["available_count"].intValue == 2)
    }
}
