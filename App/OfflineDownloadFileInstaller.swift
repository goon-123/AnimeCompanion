import Foundation
import AnimeCore

/// Take possession of URLSession's temporary file before changing metadata.
/// A retained .pending file lets a later save retry avoid another network transfer.
struct OfflineDownloadFileInstaller {
    let files: FileManager
    let protect: (URL) throws -> Void

    init(files: FileManager = .default, protect: ((URL) throws -> Void)? = nil) {
        self.files = files
        self.protect = protect ?? { url in
            try files.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
        }
    }
    func capture(_ source: URL, pending: URL) throws {
        // Do not chmod or change protection on the system-owned source URL.
        guard source != pending else { return }
        let incoming = pending.appendingPathExtension("incoming")
        try? files.removeItem(at: incoming)
        do {
            if !files.fileExists(atPath: pending.path) {
                do { try files.moveItem(at: source, to: pending); return }
                catch { if OfflineDownloadRecovery.isStorage(error as NSError) { throw error } }
            }
            // A readable temporary file can still reject rename across volumes
            // or ownership boundaries. Copy it into our directory in that case.
            try files.copyItem(at: source, to: incoming)
            try promote(incoming, to: pending)
        } catch { try? files.removeItem(at: incoming); throw error }
    }
    func install(pending: URL, destination: URL) throws {
        do {
            try protect(pending)
            try promote(pending, to: destination)
        } catch {
            guard files.fileExists(atPath: pending.path), !OfflineDownloadRecovery.isStorage(error as NSError) else { throw error }
            // Moving preserves ownership. If metadata on the moved file remains
            // restricted, make an app-owned copy and protect that copy instead.
            let owned = pending.appendingPathExtension("owned")
            try? files.removeItem(at: owned)
            do {
                try files.copyItem(at: pending, to: owned)
                try protect(owned)
                try promote(owned, to: destination)
                try? files.removeItem(at: pending)
            } catch { try? files.removeItem(at: owned); throw error }
        }
    }
    private func promote(_ source: URL, to destination: URL) throws {
        if files.fileExists(atPath: destination.path) {
            _ = try files.replaceItemAt(destination, withItemAt: source, options: .usingNewMetadataOnly)
        } else { try files.moveItem(at: source, to: destination) }
    }
}
