import Foundation
import Testing
@testable import KeepsortCore

@Suite struct SetupCheckTests {
    @Test func cleanSetupHasNoIssues() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        #expect(SetupCheck.issues(source: sb.source, destination: sb.dest, workFolder: sb.out).isEmpty)
        #expect(SetupCheck.issues(source: nil, destination: nil, workFolder: nil).isEmpty)
        #expect(SetupCheck.issues(source: sb.source, destination: nil, workFolder: nil).isEmpty)
    }

    @Test func eachIssueIsReported() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        let file = try sb.file("a.txt")
        #expect(SetupCheck.issues(source: file, destination: sb.dest, workFolder: nil) == [.sourceNotAFolder])
        #expect(SetupCheck.issues(source: sb.root.appendingPathComponent("missing"), destination: nil, workFolder: nil) == [.sourceNotAFolder])
        #expect(SetupCheck.issues(source: sb.source, destination: sb.source.appendingPathComponent("sorted"), workFolder: nil) == [.destinationInsideSource])
        #expect(SetupCheck.issues(source: sb.source, destination: sb.source, workFolder: nil) == [.destinationInsideSource])
        #expect(SetupCheck.issues(source: sb.source, destination: sb.dest, workFolder: sb.source.appendingPathComponent("work")) == [.workFolderInsideSource])
        #expect(SetupCheck.issues(source: sb.source, destination: sb.dest, workFolder: nil,
                                  deviceOf: { $0.path.hasPrefix(sb.dest.path) ? 2 : 1 }) == [.differentVolume])
    }
}
