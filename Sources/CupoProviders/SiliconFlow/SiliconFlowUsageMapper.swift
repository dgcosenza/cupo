import Foundation
import CupoCore

/// Maps the SiliconFlow user-info response to a `ProviderReading`: facts for the balances and status, and an attention
/// window when the account status is not normal. Pure: no I/O.
enum SiliconFlowUsageMapper {
    /// The reading of the body. Throws `invalidResponse` when the body is not the user-info document Cupo reads.
    static func reading(fromBody body: Data) throws -> ProviderReading {
        let document = try parseObject(body)
        guard let data = document["data"].objectValue else {
            throw ProviderError.invalidResponse(SiliconFlowMessage.unreadable)
        }
        let balance = data["balance"]?.doubleValue
        let chargeBalance = data["chargeBalance"]?.doubleValue
        let totalBalance = data["totalBalance"]?.doubleValue
        let status = data["status"]?.stringValue

        guard balance != nil || chargeBalance != nil || totalBalance != nil || status != nil else {
            throw ProviderError.invalidResponse(SiliconFlowMessage.unreadable)
        }

        var facts: [UsageFact] = []
        if let balance { facts.append(UsageFact(label: "Balance", value: amount(balance))) }
        if let chargeBalance { facts.append(UsageFact(label: "Charge balance", value: amount(chargeBalance))) }
        if let totalBalance { facts.append(UsageFact(label: "Total balance", value: amount(totalBalance))) }
        if let status { facts.append(UsageFact(label: "Status", value: status)) }

        var windows: [QuotaWindow] = []
        if !isNormal(status) {
            windows = [QuotaWindow(
                id: "account_status",
                kind: .custom,
                title: "Account status",
                usedFraction: 1,
                note: "The account status is not normal."
            )]
        }

        return ProviderReading(windows: windows, facts: facts, source: .liveAPI)
    }

    /// `true` when `status` means the account is in its normal state.
    static func isNormal(_ status: String?) -> Bool {
        status?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "normal"
    }

    /// A balance amount as a plain decimal string.
    static func amount(_ value: Double) -> String {
        String(format: "%.2f", value)
    }

    /// The document as a JSON object. Text that is not JSON, and JSON that is not an object, is unreadable.
    private static func parseObject(_ body: Data) throws -> JSONValue {
        let document: JSONValue
        do {
            document = try JSONValue.parse(body)
        } catch {
            throw ProviderError.invalidResponse(SiliconFlowMessage.unreadable)
        }
        guard document.objectValue != nil else {
            throw ProviderError.invalidResponse(SiliconFlowMessage.unreadable)
        }
        return document
    }
}
