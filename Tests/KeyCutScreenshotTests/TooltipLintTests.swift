import Foundation
import XCTest

/// Every icon-only control and status icon needs a hover tooltip (or is marked decorative): a grep over the app's
/// sources, so a new one without `.help` fails here.
final class TooltipLintTests: XCTestCase {
    func test_iconOnlyControlsHaveHelp() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/KeyCutApp")
        var missing: [String] = []
        for file in try FileManager.default.contentsOfDirectory(atPath: dir.path) where file.hasSuffix(".swift") {
            let lines = try String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8).components(separatedBy: "\n")
            func trimmed(_ i: Int) -> String { lines[i].trimmingCharacters(in: .whitespaces) }
            func indent(_ i: Int) -> Int { lines[i].prefix { $0 == " " }.count }
            /// The `.modifier` lines chained around line `i` (stops at the first line that is not a modifier).
            func chainHasHelp(_ i: Int) -> Bool {
                var up = i, down = i
                while up > 0, trimmed(up - 1).hasPrefix(".") { up -= 1 }
                while down + 1 < lines.count, trimmed(down + 1).hasPrefix(".") { down += 1 }
                return lines[up...down].contains { line in [".help(", ".pdButton(", ".pdTip("].contains { line.contains($0) } }
            }
            /// The image's own line and the modifiers chained after it.
            func chain(_ i: Int) -> String {
                var down = i
                while down + 1 < lines.count, trimmed(down + 1).hasPrefix(".") { down += 1 }
                return lines[i...down].joined(separator: "\n")
            }
            for (i, line) in lines.enumerated() {
                // A status image outside a label or button: a tooltip, or marked decorative (hidden from VoiceOver or
                // `// decorative`). The guide's pictures are inert drawings and are left out.
                let inLabel = ["Label(", "icon:", "label:", "systemImage"].contains { line.contains($0) }
                    || (i > 0 && (["label: {", "icon: {"].contains { trimmed(i - 1).contains($0) }
                                  || trimmed(i - 1).hasSuffix("{") && trimmed(i - 1).contains("Button")))
                if file != "GuideContent.swift", line.contains("Image(systemName:"), !line.contains("// decorative"), !inLabel,
                   !chain(i).contains(".help("), !chain(i).contains("accessibilityHidden(true)") {
                    missing.append("\(file):\(i + 1) status image")
                }
                // `.labelStyle(.iconOnly)`
                if line.contains(".iconOnly"), !chainHasHelp(i) {
                    // a Label inside `} label: { … }`: the help sits on the button, after the closing brace
                    var end = i
                    while end + 1 < lines.count, trimmed(end + 1).hasPrefix(".") { end += 1 }
                    let onButton = end + 2 < lines.count && trimmed(end + 1) == "}" && trimmed(end + 2).hasPrefix(".")
                        && chainHasHelp(end + 2)
                    if !onButton { missing.append("\(file):\(i + 1)") }
                }
                // a button whose label is only an SF Symbol: the chain after the label's closing brace
                guard line.contains("label: {"), !line.contains("// no help:"), i + 1 < lines.count,
                      trimmed(i + 1).hasPrefix("Image(systemName:"),
                      let close = (i + 1..<lines.count).first(where: { trimmed($0).hasPrefix("}") && indent($0) == indent(i) })
                else { continue }
                if close + 1 >= lines.count || !trimmed(close + 1).hasPrefix(".") || !chainHasHelp(close + 1) {
                    missing.append("\(file):\(i + 1)")
                }
            }
        }
        XCTAssertEqual(missing, [], "icon-only controls without .help(...)")
    }
}
