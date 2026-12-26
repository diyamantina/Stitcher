import Foundation
import PureYAML

extension Stitcher.Joining {
    /// The files of one folder: reads each once, remembers the order, and lets nothing outside the folder be read.
    struct Files {
        private let folder: [String]
        private var values: [String: PureYAML.Model.Value] = [:]
        private(set) var read: [String] = []

        init(folder: URL) {
            self.folder = Self.resolved(folder).pathComponents
        }

        /// The path with every link followed, so that one file has one path and a link cannot lead out of the folder unseen.
        private static func resolved(_ url: URL) -> URL {
            url.standardizedFileURL.resolvingSymlinksInPath()
        }

        /// The path of a file relative to the folder, or `nil` for a file outside it.
        private func inside(_ url: URL) -> String? {
            let components = Self.resolved(url).pathComponents
            guard components.count > folder.count, Array(components.prefix(folder.count)) == folder else { return nil }
            return components.dropFirst(folder.count).joined(separator: "/")
        }

        /// The first file. Its own name stands for it when it lies outside the folder.
        func first(_ url: URL) throws -> String {
            guard let path = inside(url) else { throw Refusal.outsideFolder(reference: url.lastPathComponent, place: "The call") }
            return path
        }

        /// Where a reference leads. `file` and `place` say where it stands.
        func target(of reference: String, in file: String, place: String) throws -> Target {
            let parts = reference.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            var path = file
            if !parts[0].isEmpty {
                guard !Self.isAddress(parts[0]) else { throw Refusal.address(reference: reference, place: place) }
                let written = parts[0].removingPercentEncoding ?? parts[0]
                let base = url(of: file).deletingLastPathComponent()
                let url = written.hasPrefix("/") ? URL(fileURLWithPath: written) : base.appendingPathComponent(written)
                guard let found = inside(url) else { throw Refusal.outsideFolder(reference: reference, place: place) }
                path = found
            }
            let fragment = parts.count > 1 ? parts[1].removingPercentEncoding ?? parts[1] : ""
            guard fragment.isEmpty || fragment.hasPrefix("/") else { throw Refusal.nothingThere(reference: reference, place: place) }
            let pointer = fragment.split(separator: "/", omittingEmptySubsequences: false).dropFirst().map {
                $0.replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~")
            }
            return Target(file: path, pointer: pointer)
        }

        /// The file a `$ref` in an example leads to, or `nil` when it is data and no reference: it names an address, a place in its own file, or a file that is not there.
        func example(_ reference: String, in file: String, place: String) throws -> Target? {
            let path = reference.prefix { $0 != "#" }
            guard !path.isEmpty, !Self.isAddress(String(path)) else { return nil }
            let target = try target(of: reference, in: file, place: place)
            return FileManager.default.fileExists(atPath: url(of: target.file).path) ? target : nil
        }

        /// Whether the part before `#` opens with a scheme, `https:` or any other, or with `//`.
        private static func isAddress(_ path: String) -> Bool {
            if path.hasPrefix("//") {
                return true
            }
            guard let colon = path.firstIndex(of: ":"), let first = path.first, first.isASCII, first.isLetter else { return false }
            return path[..<colon].allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "+-.".contains($0)) }
        }

        private func url(of file: String) -> URL {
            URL(fileURLWithPath: folder.joined(separator: "/").replacingOccurrences(of: "//", with: "/")).appendingPathComponent(file)
        }

        /// The contents of a file, read once.
        mutating func value(of file: String, place: String?) throws -> PureYAML.Model.Value {
            if let value = values[file] {
                return value
            }
            let url = url(of: file)
            // only a plain file: a pipe would wait for ever
            let kind = try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
            guard kind == .typeRegular, let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else {
                throw Refusal.notReadable(file: file, place: place)
            }
            let value: PureYAML.Model.Value
            do {
                value = try PureYAML.parse(text)
            } catch {
                throw Refusal.notParsed(file: file, message: String(describing: error))
            }
            values[file] = value
            read.append(file)
            return value
        }
    }
}
