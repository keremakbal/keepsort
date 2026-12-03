import SwiftUI
import XCTest
@testable import Keepsort

/// A layout loop once left the whole window blank (a fixed-size multi-line Text in the detail column).
/// This hosts the real content view and checks that the sidebar list got its rows.
@MainActor
final class RenderTests: XCTestCase {
    private var kept: [NSWindow] = []

    private func sidebarRows(_ session: SessionModel, _ localizer: Localizer) -> Int {
        let host = NSHostingView(rootView: ContentView().environmentObject(session).environmentObject(localizer).frame(width: 960, height: 640))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 640), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        for _ in 0..<20 { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
        var rows = 0
        func walk(_ v: NSView) {
            if String(describing: type(of: v)) == "ListTableRowView" { rows += 1 }
            v.subviews.forEach(walk)
        }
        walk(host)
        window.orderOut(nil)
        kept.append(window)
        return rows
    }

    func testSidebarAndContentRenderInBothModesAndLanguages() {
        BookmarkStore.defaults = UserDefaults(suiteName: "keepsort-render-\(UUID().uuidString)")!
        Localizer.defaults = UserDefaults(suiteName: "keepsort-render-l-\(UUID().uuidString)")!
        let localizer = Localizer()
        for language in [AppLanguage.en, .tr] {
            localizer.language = language
            for inPlace in [true, false] {
                let session = SessionModel()
                session.rootMode = inPlace
                XCTAssertGreaterThanOrEqual(sidebarRows(session, localizer), 4, "language \(language) in place \(inPlace)")
            }
        }
    }
}

@MainActor
final class SettingsLayoutTests: XCTestCase {
    func testSettingsPopoverFitsItsWidthAndKeepsTheWholeNote() {
        Localizer.defaults = UserDefaults(suiteName: "keepsort-render-s-\(UUID().uuidString)")!
        for language in [AppLanguage.en, .tr] {
            let localizer = Localizer()
            localizer.language = language
            let controller = NSHostingController(rootView: SettingsView().environmentObject(localizer))
            let size = controller.sizeThatFits(in: NSSize(width: 340, height: 10_000))
            XCTAssertEqual(size.width, 340, accuracy: 1, "\(language)")
            // Two pickers plus a note wrapped to at least two lines (one line would be about 126).
            XCTAssertGreaterThan(size.height, 135, "\(language) height \(size.height)")
        }
    }
}
