public extension Stitcher.Joining {
    /// The joined specification.
    struct Document: Sendable, Hashable {
        /// The document, YAML.
        public let text: String
        /// The files that were read, each once, in the order they were first needed; the first is the one that was asked for. The paths are relative to the folder the files may
        /// come from.
        public let files: [String]
        /// The schemas that are used in several places and were copied into each, because the name they would have is taken. The document says the same; a program that makes
        /// code from it makes a type for each copy.
        public let copied: [Copied]
    }
}
