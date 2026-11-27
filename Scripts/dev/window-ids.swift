import CoreGraphics
import Foundation

// Prints "<window id> <layer> <width>x<height> <title>" for every on-screen
// window that belongs to the given process. Used by snapshot.sh.
guard CommandLine.arguments.count == 2, let pid = Int32(CommandLine.arguments[1]) else {
    FileHandle.standardError.write(Data("usage: window-ids <pid>\n".utf8))
    exit(2)
}

let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []

for window in windows {
    guard let owner = window[kCGWindowOwnerPID as String] as? Int32, owner == pid,
          let number = window[kCGWindowNumber as String] as? Int,
          let layer = window[kCGWindowLayer as String] as? Int,
          let bounds = window[kCGWindowBounds as String] as? [String: Any],
          let width = bounds["Width"] as? Double, let height = bounds["Height"] as? Double
    else { continue }
    // Layer 0 holds normal windows and sheets; layer 25 holds the menu bar item.
    guard layer == 0 || layer == 25 else { continue }
    guard width >= 16, height >= 16 else { continue }
    let title = window[kCGWindowName as String] as? String ?? ""
    print("\(number) \(layer) \(Int(width))x\(Int(height)) \(title)")
}
