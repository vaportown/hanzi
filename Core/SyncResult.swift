import Foundation

/// Seeing a file in the iCloud container doesn't confirm an upload, or
/// delivery to a second device. Report only what this device could observe.
public enum SyncResult: Equatable, Sendable {
    case incomplete, downloading(Int), uploading, upToDate

    public init(unreadable: Bool, downloads: Int, uploaded: Bool) {
        if unreadable { self = .incomplete }
        else if downloads > 0 { self = .downloading(downloads) }
        else if !uploaded { self = .uploading }
        else { self = .upToDate }
    }
}
