import Foundation
import os

public enum CupoLog {
    public enum Level: String, Sendable, Equatable, Hashable, CaseIterable {
        case debug
        case info
        case notice
        case error
        case fault
    }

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

    public protocol Sink: Sendable {
        func event(
            _ level: Level,
            _ name: StaticString,
            provider: ProviderKind?,
            errorCase: String?,
            count: Int?,
            durationMs: Int?,
            detail: String?
        )
    }

    public typealias LogSink = Sink

    private static let sinkStorageLock = NSLock()
    private static var sinkStorage: (any Sink)?
    public static var sink: (any Sink)? {
        get { sinkStorageLock.withLock { sinkStorage } }
        set { sinkStorageLock.withLock { sinkStorage = newValue } }
    }

    @TaskLocal public static var taskSink: (any Sink)?
    @TaskLocal public static var currentSink: (any Sink)?

    public static var current: (any Sink)? {
        get { sink }
        set { sink = newValue }
    }

    public static var logSink: (any Sink)? {
        get { sink }
        set { sink = newValue }
    }

    public static func setSink(_ sink: (any Sink)?) { self.sink = sink }
    public static func install(_ sink: (any Sink)?) { self.sink = sink }
    public static func use(_ sink: (any Sink)?) { self.sink = sink }

    private static func resolvedSink() -> (any Sink)? {
        if let task = taskSink { return task }
        if let task = currentSink { return task }
        return sink
    }

    public struct Logger {
        public let category: Category
        private let osLogger: os.Logger

        public init(category: Category) {
            self.category = category
            self.osLogger = os.Logger(subsystem: "net.fnxlabs.cupo", category: category.rawValue)
        }

        public func event(
            _ level: Level,
            _ name: StaticString,
            provider: ProviderKind? = nil,
            errorCase: String? = nil,
            count: Int? = nil,
            durationMs: Int? = nil,
            detail: String? = nil
        ) {
            if let resolved = CupoLog.resolvedSink() {
                resolved.event(level, name, provider: provider, errorCase: errorCase, count: count, durationMs: durationMs, detail: detail)
                return
            }
            switch level {
            case .debug:
                osLogger.debug("\(name, privacy: .public) provider=\(provider?.rawValue ?? "", privacy: .public) errorCase=\(errorCase ?? "", privacy: .public) count=\(count.map(String.init) ?? "", privacy: .public) durationMs=\(durationMs.map(String.init) ?? "", privacy: .public) detail=\(detail ?? "", privacy: .private)")
            case .info:
                osLogger.info("\(name, privacy: .public) provider=\(provider?.rawValue ?? "", privacy: .public) errorCase=\(errorCase ?? "", privacy: .public) count=\(count.map(String.init) ?? "", privacy: .public) durationMs=\(durationMs.map(String.init) ?? "", privacy: .public) detail=\(detail ?? "", privacy: .private)")
            case .notice:
                osLogger.notice("\(name, privacy: .public) provider=\(provider?.rawValue ?? "", privacy: .public) errorCase=\(errorCase ?? "", privacy: .public) count=\(count.map(String.init) ?? "", privacy: .public) durationMs=\(durationMs.map(String.init) ?? "", privacy: .public) detail=\(detail ?? "", privacy: .private)")
            case .error:
                osLogger.error("\(name, privacy: .public) provider=\(provider?.rawValue ?? "", privacy: .public) errorCase=\(errorCase ?? "", privacy: .public) count=\(count.map(String.init) ?? "", privacy: .public) durationMs=\(durationMs.map(String.init) ?? "", privacy: .public) detail=\(detail ?? "", privacy: .private)")
            case .fault:
                osLogger.fault("\(name, privacy: .public) provider=\(provider?.rawValue ?? "", privacy: .public) errorCase=\(errorCase ?? "", privacy: .public) count=\(count.map(String.init) ?? "", privacy: .public) durationMs=\(durationMs.map(String.init) ?? "", privacy: .public) detail=\(detail ?? "", privacy: .private)")
            }
        }
    }

    public static let refresh = Logger(category: .refresh)
    public static let provider = Logger(category: .provider)
    public static let storage = Logger(category: .storage)
    public static let ui = Logger(category: .ui)
    public static let process = Logger(category: .process)

    public static func event(
        _ level: Level,
        _ name: StaticString,
        provider: ProviderKind? = nil,
        errorCase: String? = nil,
        count: Int? = nil,
        durationMs: Int? = nil,
        detail: String? = nil
    ) {
        Self.process.event(level, name, provider: provider, errorCase: errorCase, count: count, durationMs: durationMs, detail: detail)
    }
}

public typealias CupoLogSink = CupoLog.Sink
