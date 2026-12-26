public extension Stitcher.Joining {
    /// The joined specification.
    struct Document: Sendable, Hashable {
        /// The document, YAML.
        public let text: String
        /// The files that were read, each once, in the order they were first needed; the first is the one that was asked for. The paths are relative to the folder the files may
        /// come from.
        public let files: [String]
    }
}
