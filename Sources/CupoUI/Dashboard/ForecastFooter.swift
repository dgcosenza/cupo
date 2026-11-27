import SwiftUI
import CupoCore

/// The forecast of one window, in a line under the card’s gauges, led by a symbol for its outlook. On a card the sentence
/// names its window when the agent has several windows, or when the window belongs to a group.
struct ForecastFooter: View {
    let window: QuotaWindow
    /// How many windows the agent has. With more than one, the sentence has to say which window it describes.
    let windowCount: Int
    let history: [HistoryPoint]
    let now: Date
    /// When the window’s usage was observed. A cached reading is older than `now`, and the forecast starts from its age.
    let readingDate: Date
    /// `false` gives the bare sentence, for a caller that already shows the window’s title beside the footer.
    let namesWindow: Bool

    /// - Parameters:
    ///   - windowCount: the number of windows the agent has. The default suits a caller with one window.
    ///   - readingDate: when the window’s usage was observed, from the snapshot. It is required, so that a caller cannot
    ///     forget it and place a cached reading at `now`, which would overstate how fresh the forecast is.
    ///   - namesWindow: whether the sentence starts with the window’s name. A card does; a detail panel passes `false`,
    ///     because its title is right above the footer.
    init(window: QuotaWindow, windowCount: Int = 1, history: [HistoryPoint], now: Date, readingDate: Date,
         namesWindow: Bool = true) {
        self.window = window
        self.windowCount = windowCount
        self.history = history
        self.now = now
        self.readingDate = readingDate
        self.namesWindow = namesWindow
    }

    /// How many times the outlook has become more severe. Each rise plays the attention effect of the symbol once.
    @State private var risingCount = 0

    var body: some View {
        let forecast = Forecast.make(window: window, history: history, now: now, readingDate: readingDate)
        let sentence = ForecastFooterText.make(
            window: window,
            windowCount: windowCount,
            sentence: forecast.summary(now: now),
            namesWindow: namesWindow
        )
        let rank = ForecastPresentation.severityRank(forecast.outlook)
        Label {
            Text(LocalizedStringKey(sentence))
        } icon: {
            Image(systemName: ForecastPresentation.symbolName(for: forecast.outlook))
                .cupoSymbolEffect(.attention, trigger: risingCount)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: rank) { previous, current in
            if current > previous {
                risingCount += 1
            }
        }
    }
}

/// The footer sentence of a card, decided here so that the composition can be tested without the view.
enum ForecastFooterText {
    /// The forecast `sentence` on its own for an agent with one ungrouped window. Otherwise it starts with the window’s
    /// name, such as "Weekly · On pace to reach 64% by the reset", and a grouped window starts with its group as well,
    /// such as "Gemini Models · Weekly · Limit reached". With `namesWindow` false the sentence is returned unchanged.
    static func make(window: QuotaWindow, windowCount: Int, sentence: String, namesWindow: Bool = true) -> String {
        guard namesWindow else { return sentence }
        // The name is user text when the window is a custom one, so it is escaped before the sentence is read as Markdown.
        let title = MarkdownLiteral.escape(String(localized: String.LocalizationValue(window.title)))
        if let group = groupName(window.group) {
            let groupTitle = MarkdownLiteral.escape(String(localized: String.LocalizationValue(group)))
            return String(localized: "\(groupTitle) · \(title) · \(sentence)")
        }
        guard windowCount > 1 else { return sentence }
        return String(localized: "\(title) · \(sentence)")
    }

    /// The group label, or `nil` when it is blank: `WindowRanking` treats a blank label as no group.
    private static func groupName(_ group: String?) -> String? {
        guard let group, !group.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return group
    }
}

/// The symbol that leads a forecast, one per outlook.
enum ForecastPresentation {
    /// How severe an outlook is, from 0 for an outlook that needs no attention up to 4 for an exhausted window. A rise in
    /// this rank is what makes the symbol attract the eye once.
    static func severityRank(_ outlook: Forecast.Outlook) -> Int {
        switch outlook {
        case .notEnoughData, .idle: return 0
        case .onTrack: return 1
        case .tight: return 2
        case .willRunOut: return 3
        case .exhausted: return 4
        }
    }

    static func symbolName(for outlook: Forecast.Outlook) -> String {
        switch outlook {
        case .notEnoughData: return "clock"
        case .idle: return "moon.zzz"
        case .onTrack: return "chart.line.uptrend.xyaxis"
        case .tight: return "exclamationmark.circle"
        case .willRunOut: return "flame"
        case .exhausted: return "xmark.octagon"
        }
    }
}
