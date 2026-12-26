extension Stitcher.Joining {
    /// What a value of the document is, as far as references are concerned. The same word is a keyword in one place and a name a person chose in another: `example` in a schema
    /// is data, and under `properties` it is a property called "example".
    indirect enum Position: Hashable {
        /// The top of the first file.
        case document
        /// The value of `components`.
        case components
        /// A mapping whose keys are names, each with a value of the given kind.
        case names(of: Position)
        /// Anything with keywords that is not a schema: a path, an operation, a response.
        case object
        case schema
        case discriminator
        /// The mapping of a discriminator: its values are references without `$ref`.
        case mapping
        /// An example. It is data, but many people keep examples in files and refer to them with `$ref`, though the OpenAPI Specification gives that no meaning.
        case example
        /// Data, in which nothing is a reference.
        case data

        var mayBeReference: Bool {
            switch self {
            case .components, .names, .object, .schema: true
            case .document, .discriminator, .mapping, .example, .data: false
            }
        }

        /// The kind of the value under a key.
        func child(_ key: String) -> Position {
            switch self {
            case .document:
                switch key {
                case "components": .components
                case "paths", "webhooks": .names(of: .object)
                default: key.hasPrefix("x-") ? .data : .object
                }
            case .components:
                key.hasPrefix("x-") ? .data : .names(of: key == "schemas" ? .schema : .object)
            case let .names(kind):
                kind
            case .object:
                switch key {
                case "schema": .schema
                case "example", "value": .example
                case "default": .data
                case "headers", "content", "encoding", "examples", "links", "callbacks", "responses", "variables": .names(of: .object)
                default: key.hasPrefix("x-") ? .data : .object
                }
            case .schema:
                switch key {
                case "properties", "patternProperties", "dependentSchemas", "$defs", "definitions": .names(of: .schema)
                case "example", "examples": .example
                case "default", "enum", "const": .data
                case "discriminator": .discriminator
                default: key.hasPrefix("x-") ? .data : .schema
                }
            case .discriminator:
                key == "mapping" ? .mapping : .data
            case .mapping, .example, .data:
                self
            }
        }
    }
}
