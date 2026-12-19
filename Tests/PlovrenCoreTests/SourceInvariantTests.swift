import XCTest

/// Static guarantees checked against the shipped source code itself, so a future change that would
/// break Zero-PII / Zero-Keystroke-Capture / zero-network / pure-monochrome rules fails `swift test`.
final class SourceInvariantTests: XCTestCase {
    private struct SourceFile {
        let relativePath: String
        let code: String
    }

    private static let packageRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // PlovrenCoreTests
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // package root

    /// Removes `//` comments (not `://` inside URLs) so documentation may name what the code avoids.
    private static func strippingComments(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            var previous: Character = " "
            var index = line.startIndex
            while index < line.endIndex {
                let character = line[index]
                let next = line.index(after: index)
                if character == "/", next < line.endIndex, line[next] == "/", previous != ":" {
                    return String(line[line.startIndex..<index])
                }
                previous = character
                index = next
            }
            return String(line)
        }.joined(separator: "\n")
    }

    private func sources(under directory: String) throws -> [SourceFile] {
        let root = Self.packageRoot.appendingPathComponent(directory)
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var files: [SourceFile] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            files.append(SourceFile(
                relativePath: directory + "/" + url.lastPathComponent,
                code: Self.strippingComments(text)
            ))
        }
        XCTAssertFalse(files.isEmpty, "No Swift sources found under \(directory)")
        return files
    }

    private func assertAbsent(_ tokens: [String], in files: [SourceFile], _ reason: String) {
        for file in files {
            for token in tokens where file.code.contains(token) {
                XCTFail("\(file.relativePath) uses forbidden `\(token)`: \(reason)")
            }
        }
    }

    func testNoKeystrokeContentOrTextContentAPIsAreUsed() throws {
        let forbidden = [
            "keyboardGetUnicodeString", "keyboardSetUnicodeString", "UCKeyTranslate",
            "TISCopyCurrentKeyboard", "charactersIgnoringModifiers", ".characters",
            "kAXValueAttribute", "kAXTitleAttribute", "kAXDescriptionAttribute", "kAXHelpAttribute",
            "kAXSelectedTextAttribute", "kAXPlaceholderValueAttribute", "kAXDocumentAttribute",
            "kAXURLAttribute", "kAXFilenameAttribute", "\"AXValue\"", "\"AXTitle\"",
            "AXUIElementCopyParameterizedAttributeValue", "NSPasteboard", "CGWindowListCopyWindowInfo",
            "CGWindowListCreateImage", "SCStream", "SCShareableContent"
        ]
        assertAbsent(forbidden, in: try sources(under: "Sources"), "Zero-PII / Zero-Keystroke-Capture")
    }

    func testNoNetworkOrProcessSpawningAPIsAreUsed() throws {
        let forbidden = [
            "URLSession", "URLRequest", "NWConnection", "NWListener", "import Network", "CFNetwork",
            "CFSocket", "CFStream", "NSURLConnection", "WKWebView", "import WebKit", "socket(",
            "NSXPCConnection", "DistributedNotificationCenter", "Process()", "NSTask", "NSAppleScript",
            "dlopen(", "FileHandle", "FileManager", "write(to", "OSLog", "os_log", "Logger(", "NSLog", "print("
        ]
        assertAbsent(forbidden, in: try sources(under: "Sources"), "zero network, zero logging, zero file output")
    }

    /// The only URLs the app may open are the two System Settings privacy panes.
    func testOnlySystemSettingsURLsAreOpened() throws {
        for file in try sources(under: "Sources") {
            for line in file.code.split(separator: "\n") where line.contains("URL(string:") {
                XCTAssertTrue(
                    line.contains("x-apple.systempreferences:"),
                    "\(file.relativePath) builds a URL that is not a System Settings pane: \(line)"
                )
            }
        }
    }

    func testEventTapOnlyReadsKeyCodeAutorepeatAndFlags() throws {
        let gate = try XCTUnwrap(try sources(under: "Sources/PlovrenMacOS").first { $0.relativePath.hasSuffix("KeyboardGate.swift") })
        let fieldReads = gate.code.components(separatedBy: "getIntegerValueField(").dropFirst().map {
            String($0.prefix(while: { $0 != ")" }))
        }
        XCTAssertEqual(Set(fieldReads), [".keyboardEventKeycode", ".keyboardEventAutorepeat"])
        XCTAssertFalse(gate.code.contains("getDoubleValueField"))
    }

    func testAppUsesOnlyThePureMonochromePalette() throws {
        let appSources = try sources(under: "Sources/PlovrenApp")
        let forbidden = [
            ".opacity(", "Divider()", ".red", ".orange", ".green", ".blue", ".yellow", ".gray", ".grey",
            ".secondary", ".tertiary", ".quaternary", "Color.accentColor", ".roundedBorder",
            "Picker(", "NSColor.systemRed", "labelColor", "windowBackgroundColor", "controlBackgroundColor"
        ]
        assertAbsent(forbidden, in: appSources, "pure black/white only: no hues, no greys, no opacity blends")

        // Raw black/white literals live only in the theme, as explicit sRGB components.
        let outsideTheme = appSources.filter { !$0.relativePath.hasSuffix("PlovrenTheme.swift") }
        assertAbsent(["Color.black", "Color.white", "Color(", "NSColor("], in: outsideTheme, "use PlovrenTheme")
    }

    func testEveryButtonUsesThePlovrenButtonStyle() throws {
        for file in try sources(under: "Sources/PlovrenApp") {
            let buttons = file.code.components(separatedBy: "Button(").count - 1
            let styled = file.code.components(separatedBy: ".buttonStyle(PlovrenButtonStyle(").count - 1
            XCTAssertEqual(buttons, styled, "\(file.relativePath): every Button needs PlovrenButtonStyle")
        }
    }
}
