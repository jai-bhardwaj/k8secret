import SwiftUI
import XCTest
@testable import K8Secret

/// "Deployments" was cut to "Deployme…" as soon as its count had two digits.
@MainActor
final class SidebarWidthTests: XCTestCase {
    func testEveryNameFitsBesideAThreeDigitCount() {
        for type in ResourceType.allCases {
            let row = ExpandedNavRow(destination: .resource(type), isSelected: true, count: 888) {}
            let needed = NSHostingView(rootView: row.fixedSize()).fittingSize.width
            XCTAssertLessThanOrEqual(needed, VNextSidebar.expandedWidth - 2 * VNextSidebar.expandedInset, type.rawValue)
        }
    }
}
