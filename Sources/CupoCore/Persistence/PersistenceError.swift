import Foundation

/// Why a document could not be read or saved. Messages name the file, never its contents.
enum PersistenceError: Error, LocalizedError {
    /// The file exists but could not be read.
    case unreadable(String)
    /// The file or the folder that holds it could not be written.
    case unwritable(String)
    /// An undecodable file could not be moved aside, so it was left where it was.
    case quarantineFailed(String)
    /// A copy of a file with undecodable entries could not be kept, so the file was left as it was.
    case copyFailed(String)
    /// The file exists but could not be deleted.
    case unremovable(String)
    /// The file holds another tool’s content, so it was left as it was instead of being replaced.
    case foreignDocument(String)
    /// The data folder is the home folder of another tool, which Cupo only reads.
    case protectedFolder
    /// The data folder was recreated, and another running copy of Cupo has claimed the new folder.
    case heldElsewhere

    var errorDescription: String? {
        switch self {
        case .unreadable(let name):
            return String(localized: "Cupo could not read its saved file \(name).")
        case .unwritable(let name):
            return String(localized: "Cupo could not save its file \(name).")
        case .quarantineFailed(let name):
            return String(localized: "Cupo could not move the unreadable file \(name) aside.")
        case .copyFailed(let name):
            return String(localized: "Cupo could not keep a copy of the file \(name) before changing it.")
        case .unremovable(let name):
            return String(localized: "Cupo could not delete its file \(name).")
        case .foreignDocument(let name):
            return String(localized: "Cupo did not replace \(name), because it holds another tool’s settings.")
        case .protectedFolder:
            return String(localized: "Cupo does not write into another tool’s folder, so this change was not saved.")
        case .heldElsewhere:
            return String(localized: "Another copy of Cupo is already using this data folder. Quit that copy, then open Cupo again.")
        }
    }
}
