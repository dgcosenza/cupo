import Foundation
import CupoCore

/// Maps the Moonshot balance response to a `ProviderReading`: facts for the balances, and an attention window when the
/// available balance is not positive. Pure: no I/O.
enum MoonshotUsageMapper {
    /// The reading of the body. Throws `invalidResponse` when the body is not the balance document Cupo reads.
    static func reading(fromBody body: Data) throws -> ProviderReading {
        let document = try parseObject(body)
        guard let data = document["data"].objectValue else {
            throw ProviderError.invalidResponse(MoonshotMessage.unreadable)
        }
        let available = data["available_balance"]?.doubleValue
        let voucher = data["voucher_balance"]?.doubleValue
        let cash = data["cash_balance"]?.doubleValue
        guard available != nil || voucher != nil || cash != nil else {
            throw ProviderError.invalidResponse(MoonshotMessage.unreadable)
        }

        var facts: [UsageFact] = []
        if let available { facts.append(UsageFact(label: "Available balance", value: amount(available))) }
        if let voucher { facts.append(UsageFact(label: "Voucher balance", value: amount(voucher))) }
        if let cash { facts.append(UsageFact(label: "Cash balance", value: amount(cash))) }

        var windows: [QuotaWindow] = []
        if let available, available <= 0 {
            windows = [QuotaWindow(
                id: "balance",
                kind: .custom,
                title: "Balance",
                usedFraction: 1,
                note: "The available balance is not positive."
            )]
        }

        return ProviderReading(windows: windows, facts: facts, source: .liveAPI)
    }

    /// A balance amount as a plain decimal string. Two decimals are enough for money-like balances.
    static func amount(_ value: Double) -> String {
        String(format: "%.2f", value)
    }

    /// The document as a JSON object. Text that is not JSON, and JSON that is not an object, is unreadable.
    private static func parseObject(_ body: Data) throws -> JSONValue {
        let document: JSONValue
        do {
            document = try JSONValue.parse(body)
        } catch {
            throw ProviderError.invalidResponse(MoonshotMessage.unreadable)
        }
        guard document.objectValue != nil else {
            throw ProviderError.invalidResponse(MoonshotMessage.unreadable)
        }
        return document
    }
}
