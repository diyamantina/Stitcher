public extension Stitcher.Joining.Document {
    /// A schema that would have a name of its own if the name were free. Places are written as in ``Stitcher/Joining/Refusal``.
    struct Copied: Sendable, Hashable, CustomStringConvertible {
        /// Where the schema stands.
        public let place: String
        /// The name it would have.
        public let name: String
        /// Where the schema stands that has the name, or one that differs from it only in capitals and in characters that are no letters or digits.
        public let taken: String

        public var description: String {
            "\(place) is used in several places and was copied into each: its name would be \(name), and \(taken) has that name."
        }
    }
}
