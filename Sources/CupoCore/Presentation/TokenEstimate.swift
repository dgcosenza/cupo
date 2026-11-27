import Foundation

/// The estimate of the tokens a window has left, extrapolated from the tokens its requests processed.
public enum TokenEstimate {
    /// Below this share used there is too little usage to extrapolate from.
    public static let minimumUsedFraction = 0.05
    /// From this share used on, the window is effectively exhausted and the estimate would be a rounding artefact.
    public static let maximumUsedFraction = 0.995

    /// `tokensUsed × remaining ÷ used`, rounded, when tokens were counted and `usedFraction` lies in
    /// `0.05..<0.995`; otherwise `nil`. The result is always an estimate and is presented as one.
    public static func tokensLeft(tokensUsed: Int?, usedFraction: Double) -> Int? {
        guard let tokensUsed, tokensUsed > 0,
              usedFraction >= minimumUsedFraction, usedFraction < maximumUsedFraction else {
            return nil
        }
        let left = (Double(tokensUsed) * (1 - usedFraction) / usedFraction).rounded()
        return Int(exactly: left)
    }
}
