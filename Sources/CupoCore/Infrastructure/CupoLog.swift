import Foundation
import os

/// The protocol that receives the events of the `CupoLog` facade, so that tests can observe them.
public protocol CupoLogSink: Sendable {
    /// Records one event with its level, name and fields.
    func event(
        _ level: CupoLog.Level,
        _ name: StaticString,
        provider: ProviderKind?,
        errorCase: String?,
        count: Int?,
        durationMs: Int?,
        detail: String?
    )
}

public enum CupoLog {
    /// The levels that an event can carry.
    public enum Level: String, Sendable, Equatable, Hashable, CaseIterable {
        case debug
        case info
        case notice
        case error
        case fault
    }

    /// The categories that split the events of the facade into streams.
    public enum Category: String, Sendable, Equatable, Hashable, CaseIterable {
        case refresh
        case provider
        case storage
        case ui
        case process
    }

    public struct Event: Sendable, Equatable {
        public var level: Level
        public var name: String
        public var provider: ProviderKind?
        public var errorCase: String?
        public var count: Int?
        public var durationMs: Int?
        public var detail: String?

        public init(
            level: Level,
            name: String,
            provider: ProviderKind? = nil,
            errorCase: String? = nil,
            count: Int? = nil,
            durationMs: Int? = nil,
            detail: String? = nil
        ) {
            self.level = level
            self.name = name
            self.provider = provider
            self.errorCase = errorCase
            self.count = count
            self.durationMs = durationMs
            self.detail = detail
        }
    }

    /// The sink that receives the events of this task, if one was provided for it.
    @TaskLocal public static var sink: (any CupoLogSink)?

    public struct Logger {
        public let category: Category
        private let osLogger: os.Logger

        /// Creates the logger of one category under the Cupo subsystem.
        public init(category: Category) {
            self.category = category
            self.osLogger = os.Logger(subsystem: "net.fnxlabs.cupo", category: category.rawValue)
        }

        /// Records one event with its level, name and fields.
        public func event(
            _ level: Level,
            _ name: StaticString,
            provider: ProviderKind? = nil,
            errorCase: String? = nil,
            count: Int? = nil,
            durationMs: Int? = nil,
            detail: String? = nil
        ) {
            if let resolved = CupoLog.sink {
                resolved.event(level, name, provider: provider, errorCase: errorCase, count: count, durationMs: durationMs, detail: detail)
                return
            }
            let osType: OSLogType
            switch level {
            case .debug: osType = .debug
            case .info: osType = .info
            case .notice: osType = .default
            case .error: osType = .error
            case .fault: osType = .fault
            }
            emit(osType, name: name, provider: provider, errorCase: errorCase, count: count, durationMs: durationMs, detail: detail)
        }

        /// Writes one event through the single system logger of the category, at the level the event carries.
        private func emit(_ type: OSLogType, name: StaticString, provider: ProviderKind?, errorCase: String?, count: Int?, durationMs: Int?, detail: String?) {
            osLogger.log(level: type, "\(name, privacy: .public) provider=\(provider?.rawValue ?? "", privacy: .public) errorCase=\(errorCase ?? "", privacy: .public) count=\(count.map(String.init) ?? "", privacy: .public) durationMs=\(durationMs.map(String.init) ?? "", privacy: .public) detail=\(detail ?? "", privacy: .private)")
        }
    }

    public static let refresh = Logger(category: .refresh)
    public static let provider = Logger(category: .provider)
    public static let storage = Logger(category: .storage)
    public static let ui = Logger(category: .ui)
    public static let process = Logger(category: .process)
}
