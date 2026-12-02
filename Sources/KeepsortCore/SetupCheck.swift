import Foundation

public enum SetupIssue: Sendable, Equatable {
    case sourceNotAFolder
    case destinationInsideSource
    case differentVolume
    case workFolderInsideSource
}

/// The checks `plan` enforces, available early so a UI can explain them before scanning.
public enum SetupCheck {
    public static func issues(
        source: URL?, destination: URL?, workFolder: URL?,
        deviceOf: (URL) throws -> Int = VolumeCheck.device(of:)
    ) -> [SetupIssue] {
        guard let source else { return [] }
        let src = source.resolvingSymlinksInPath()
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: src.path, isDirectory: &isDir), isDir.boolValue else {
            return [.sourceNotAFolder]
        }
        var found: [SetupIssue] = []
        if let workFolder, PathUtil.isInside(PathUtil.resolvedLenient(workFolder), of: src) { found.append(.workFolderInsideSource) }
        if let destination {
            let dst = PathUtil.resolvedLenient(destination)
            if PathUtil.isInside(dst, of: src) {
                found.append(.destinationInsideSource)
            } else if let a = try? deviceOf(src), let b = try? deviceOf(dst), a != b {
                found.append(.differentVolume)
            }
        }
        return found
    }
}
