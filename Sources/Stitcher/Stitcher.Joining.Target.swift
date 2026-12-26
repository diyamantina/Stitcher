import Foundation

extension Stitcher.Joining {
    /// A place in a file: what a reference leads to, and where a value stands.
    struct Target: Hashable {
        var file: String
        var pointer: [String] = []

        func child(_ key: String) -> Target {
            Target(file: file, pointer: pointer + [key])
        }

        /// The place in the file as a reference writes it, `#/components/schemas/Tea`.
        var fragment: String {
            "#" + pointer.map { "/" + $0.replacingOccurrences(of: "~", with: "~0").replacingOccurrences(of: "/", with: "~1") }.joined()
        }

        var description: String {
            pointer.isEmpty ? file : file + fragment
        }
    }
}
