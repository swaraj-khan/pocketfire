import CryptoKit
import Foundation

/// Verifies downloaded model files against the checksums Hugging Face lists for them, so a truncated
/// or corrupted download is never loaded as a model.
public enum FileChecksum {
    public enum Expected: Sendable, Equatable {
        /// Large (Git LFS) files: SHA-256 of the contents.
        case sha256(String)
        /// Small files stored directly in git: the git blob id, SHA-1 over `"blob <size>\0" + contents`.
        case gitBlobSHA1(String)
    }

    public struct MismatchError: LocalizedError, Equatable {
        public let fileName: String

        public var errorDescription: String? {
            "\(fileName) didn't download correctly (its checksum doesn't match). Try downloading the model again."
        }
    }

    /// Reads the file in 4 MB chunks, so multi-gigabyte weights never sit in memory at once.
    public static func hexDigest(of url: URL, kind: Expected) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let chunkSize = 4 * 1024 * 1024
        switch kind {
        case .sha256:
            var hasher = SHA256()
            while let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty {
                hasher.update(data: chunk)
            }
            return hex(hasher.finalize())
        case .gitBlobSHA1:
            let size = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))[.size] as? Int64 ?? 0
            var hasher = Insecure.SHA1()
            hasher.update(data: Data("blob \(size)\0".utf8))
            while let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty {
                hasher.update(data: chunk)
            }
            return hex(hasher.finalize())
        }
    }

    /// Throws `MismatchError` if the file at `url` doesn't match `expected`.
    public static func verify(_ url: URL, matches expected: Expected, fileName: String) throws {
        let wanted: String
        switch expected {
        case .sha256(let value), .gitBlobSHA1(let value): wanted = value
        }
        guard try hexDigest(of: url, kind: expected) == wanted else {
            throw MismatchError(fileName: fileName)
        }
    }

    private static func hex<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}
