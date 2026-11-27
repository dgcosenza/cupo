import Foundation

/// The two optional links of the About tab. The project’s owner sets them when the repository and the funding page
/// exist. A link whose address is `nil` is not shown, and the About tab leaves no gap for it.
public enum AppLinks {
    /// The repository that holds Cupo’s source code, shown as "Source Code" once set.
    public static let sourceCode: URL? = nil
    /// The page that takes donations to the project, shown as "Support Development" once set.
    public static let supportDevelopment: URL? = nil
}

/// One link of the About tab: the words it shows and the page it opens.
struct AboutLink: Equatable {
    let title: String
    let url: URL
}

/// Which links the About tab shows: only the ones whose address is set, in the order the tab lists them.
enum AboutLinks {
    /// The links to show for the two addresses. Nothing is listed while both are `nil`.
    static func visible(sourceCode: URL?, supportDevelopment: URL?) -> [AboutLink] {
        var links: [AboutLink] = []
        if let sourceCode {
            links.append(AboutLink(title: "Source Code", url: sourceCode))
        }
        if let supportDevelopment {
            links.append(AboutLink(title: "Support Development", url: supportDevelopment))
        }
        return links
    }
}
