import Foundation

/// Deliberately excludes NSError descriptions/userInfo: these may contain API
/// keys, signed source URLs, resume blobs or private filesystem paths.
public struct OfflineDownloadFailure: Codable, Sendable {
    public enum Stage: String, Codable, Sendable {
        case systemHandoff, validation, directory, capture, install
        public var label: String {
            switch self {
            case .systemHandoff: return "iOS download handoff"
            case .validation: return "Reading downloaded file"
            case .directory: return "Preparing download folder"
            case .capture: return "Retaining downloaded file"
            case .install: return "Saving retained file"
            }
        }
    }
    public struct Cause: Codable, Sendable {
        public let domain: String
        public let code: Int
    }
    public let stage: Stage
    public let causes: [Cause]
    public init(stage: Stage, error: NSError) {
        self.stage = stage
        var values: [Cause] = [], next: NSError? = error
        for _ in 0..<8 {
            guard let value = next else { break }
            let domain: String
            switch value.domain {
            case NSURLErrorDomain: domain = "URL"
            case NSCocoaErrorDomain: domain = "Cocoa"
            case NSPOSIXErrorDomain: domain = "POSIX"
            case "kCFErrorDomainCFNetwork": domain = "CFNetwork"
            default: domain = "Other"
            }
            values.append(Cause(domain: domain, code: value.code))
            next = value.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        causes = values
    }
    public var summary: String { stage.label + " · " + causes.map { "\($0.domain) \($0.code)" }.joined(separator: " → ") }
}
