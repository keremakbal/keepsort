import Foundation

public enum VolumeCheck {
    public static func ensureSameVolume(sourceDevice: Int, destDevice: Int) throws {
        guard sourceDevice == destDevice else { throw KeepsortError.crossVolume }
    }

    /// Device id (st_dev) of the nearest existing ancestor of `url`.
    public static func device(of url: URL) throws -> Int {
        let fm = FileManager.default
        var current = url
        while !fm.fileExists(atPath: current.path) {
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break }
            current = parent
        }
        let attrs = try fm.attributesOfItem(atPath: current.path)
        guard let number = attrs[.systemNumber] as? NSNumber else {
            throw KeepsortError.cannotReadDevice(current.path)
        }
        return number.intValue
    }
}
