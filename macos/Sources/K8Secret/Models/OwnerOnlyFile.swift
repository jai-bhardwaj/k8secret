import Foundation

/// Writes a file that only the user can read, from its first byte.
///
/// Writing first and tightening the permissions afterwards leaves a moment in
/// which other accounts on the Mac can open the file, and an open file stays
/// readable to whoever has it.
enum OwnerOnlyFile {
    static func write(_ text: String, to url: URL) throws {
        // Written in place rather than through a temporary file beside it: the
        // save panel gives access to the chosen file, not to its folder.
        let existed = FileManager.default.fileExists(atPath: url.path)
        let fd = open(url.path, O_WRONLY | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw failure(url) }
        do {
            defer { close(fd) }
            // An existing file keeps its old mode through open(), so set it, and
            // drop access lists the folder may have handed down.
            guard fchmod(fd, 0o600) == 0 else { throw failure(url) }
            if let empty = acl_init(0) {
                _ = acl_set_fd(fd, empty)
                acl_free(UnsafeMutableRawPointer(empty))
            }
            guard ftruncate(fd, 0) == 0 else { throw failure(url) }
            try FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: Data(text.utf8))
        } catch {
            if !existed { unlink(url.path) }
            throw error
        }
    }

    private static func failure(_ url: URL) -> Error {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path])
    }
}
