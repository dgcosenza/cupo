#if DEBUG
import Foundation

/// The rules that match the text the self-test reads from the screen against the names it expects.
enum SelfTestText {
    /// `true` when one of `texts` names the agent `name` the way a sidebar row speaks it: the name on its own, or the name
    /// followed by a comma and the row's indicator. A longer name that begins with `name` is another agent.
    static func namesAgent(_ name: String, in texts: [String]) -> Bool {
        texts.contains { $0 == name || $0.hasPrefix(name + ",") }
    }
}
#endif
