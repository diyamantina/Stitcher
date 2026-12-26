import Foundation
import PureYAML
import Testing
@testable import Stitcher

@Suite("Joining a specification of several files")
struct JoiningTests {
    typealias Refusal = Stitcher.Joining.Refusal

    /// A folder with the given files, removed at the end.
    static func withFiles<Answer>(_ files: [String: String], _ body: (URL) throws -> Answer) throws -> Answer {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("joining-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        for (path, text) in files {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        return try body(root)
    }

    static func joined(_ files: [String: String], _ first: String = "openapi.yaml", within folder: String? = nil) throws -> Stitcher.Joining.Document {
        try withFiles(files) { root in
            try Stitcher.join(root.appendingPathComponent(first), within: folder.map { root.appendingPathComponent($0) })
        }
    }

    static func head(_ version: String = "3.0.3") -> String {
        "openapi: \(version)\ninfo: {title: T, version: '1'}\n"
    }

    /// One schema `A` of the first file, and the rest of it.
    static func schema(_ text: String, version: String = "3.0.3") -> String {
        head(version) + "paths: {}\ncomponents:\n  schemas:\n    A: \(text)\n"
    }

    static func value(_ document: Stitcher.Joining.Document, _ keys: String...) throws -> PureYAML.Model.Value? {
        var value: PureYAML.Model.Value? = try PureYAML.parse(document.text)
        for key in keys {
            guard case let .mapping(mapping)? = value else { return nil }
            value = mapping[key]
        }
        return value
    }

    // MARK: Two specifications with the results written by hand

    @Test("the joined document is the one written by hand, and the files are named in the order they were needed", arguments: [
        (
            "shop", "api/openapi.yaml",
            [
                "api/openapi.yaml", "shared/parameters.yaml", "api/schemas/tea.yaml", "shared/problem.yaml", "api/paths/teas.yaml", "api/schemas/tin.yaml",
                "api/schemas/paper-bag.yaml",
            ]
        ),
        ("index", "openapi.yaml", ["openapi.yaml", "schemas/index.yaml", "schemas/tree.yaml", "schemas/branch.yaml"]),
    ])
    func byHand(name: String, first: String, files: [String]) throws {
        let folder = try #require(Bundle.module.resourceURL).appendingPathComponent("Fixtures/joined/\(name)")
        let document = try Stitcher.join(folder.appendingPathComponent(first), within: folder)
        let expected = try PureYAML.parse(String(contentsOf: folder.appendingPathComponent("expected.yaml"), encoding: .utf8))
        #expect(try PureYAML.parse(document.text) == expected, "\(document.text)")
        #expect(document.files == files)
        #expect(try Stitcher.join(folder.appendingPathComponent(first), within: folder) == document, "twice gives the same")
    }

    @Test("a joined document joins to itself")
    func again() throws {
        let folder = try #require(Bundle.module.resourceURL).appendingPathComponent("Fixtures/joined/shop")
        let once = try Stitcher.join(folder.appendingPathComponent("api/openapi.yaml"), within: folder)
        #expect(try Self.joined(["openapi.yaml": once.text]).text == once.text)
    }

    // MARK: What is read

    @Test("a file outside the folder is not read, neither beside it, nor by its whole path, nor through a link; with a wider folder it is")
    func outside() throws {
        let files = ["api/openapi.yaml": Self.schema("{$ref: ../core/a.yaml}"), "core/a.yaml": "type: string\n"]
        let refusal = Refusal.outsideFolder(reference: "../core/a.yaml", place: "openapi.yaml#/components/schemas/A")
        #expect(throws: refusal) { try Self.joined(files, "api/openapi.yaml") }
        #expect(refusal.description.contains("It was not read."))
        #expect(try Self.joined(files, "api/openapi.yaml", within: ".").files == ["api/openapi.yaml", "core/a.yaml"])

        // a folder whose name only begins the same is another folder
        let beside = ["api/openapi.yaml": Self.schema("{$ref: ../api-old/a.yaml}"), "api-old/a.yaml": "type: string\n"]
        #expect(throws: Refusal.outsideFolder(reference: "../api-old/a.yaml", place: "openapi.yaml#/components/schemas/A")) { try Self.joined(beside, "api/openapi.yaml") }

        try Self.withFiles(["api/openapi.yaml": Self.schema("{$ref: ./link.yaml}"), "core/a.yaml": "type: string\n"]) { root in
            let link = root.appendingPathComponent("api/link.yaml")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root.appendingPathComponent("core/a.yaml"))
            #expect(throws: Refusal.outsideFolder(reference: "./link.yaml", place: "openapi.yaml#/components/schemas/A")) {
                try Stitcher.join(root.appendingPathComponent("api/openapi.yaml"))
            }
            #expect(try Stitcher.join(root.appendingPathComponent("api/openapi.yaml"), within: root).files == ["api/openapi.yaml", "core/a.yaml"])

            let whole = root.appendingPathComponent("core/a.yaml").path
            try Data(Self.schema("{$ref: '\(whole)'}").utf8).write(to: root.appendingPathComponent("api/openapi.yaml"))
            #expect(throws: Refusal.outsideFolder(reference: whole, place: "openapi.yaml#/components/schemas/A")) {
                try Stitcher.join(root.appendingPathComponent("api/openapi.yaml"))
            }
        }
    }

    @Test("a file that is not there is called that, also when the folder is reached through a link")
    func missingBehindALink() throws {
        try Self.withFiles(["real/api/openapi.yaml": Self.schema("{$ref: ./types/no.yaml}")]) { root in
            let link = root.appendingPathComponent("link")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root.appendingPathComponent("real"))
            for folder in [link.appendingPathComponent("api"), root.appendingPathComponent("real/api")] {
                #expect(throws: Refusal.notReadable(file: "types/no.yaml", place: "openapi.yaml#/components/schemas/A")) {
                    try Stitcher.join(folder.appendingPathComponent("openapi.yaml"), within: folder)
                }
            }
        }
    }

    @Test("an address is refused, whatever its scheme", arguments: ["https://example.com/a.yaml", "HTTP://example.com/a.yaml#/A", "file:///etc/hosts", "//example.com/a.yaml"])
    func address(reference: String) {
        #expect(throws: Refusal.address(reference: reference, place: "openapi.yaml#/components/schemas/A")) {
            try Self.joined(["openapi.yaml": Self.schema("{$ref: '\(reference)'}")])
        }
    }

    @Test("a name with a space and a place with braces, written as a reference must write them")
    func encoded() throws {
        let document = try Self.joined([
            "openapi.yaml": Self.schema("{$ref: 'my%20types.yaml#/of~1tea/%7Bid%7D'}"),
            "my types.yaml": "of/tea:\n  '{id}': {type: string}\n",
        ])
        #expect(try Self.value(document, "components", "schemas", "A", "type") == .string("string"))
        #expect(document.files == ["openapi.yaml", "my types.yaml"])
    }

    // MARK: What is refused

    @Test("each refusal names the file and the place that is at fault", arguments: [
        (["openapi.yaml": "swagger: '2.0'\n"], Refusal.notOpenAPI3(file: "openapi.yaml")),
        ([:], .notReadable(file: "openapi.yaml", place: nil)),
        (["openapi.yaml": schema("{$ref: ./no.yaml}")], .notReadable(file: "no.yaml", place: "openapi.yaml#/components/schemas/A")),
        (["openapi.yaml": schema("{$ref: './d'}"), "d/x": ""], .notReadable(file: "d", place: "openapi.yaml#/components/schemas/A")),
        (["openapi.yaml": schema("{$ref: './b.yaml#/no'}"), "b.yaml": "yes: 1\n"], .nothingThere(reference: "./b.yaml#/no", place: "openapi.yaml#/components/schemas/A")),
        (["openapi.yaml": schema("{$ref: './b.yaml#anchor'}"), "b.yaml": "a: 1\n"], .nothingThere(reference: "./b.yaml#anchor", place: "openapi.yaml#/components/schemas/A")),
        (["openapi.yaml": schema("{$ref: ./b.yaml}"), "b.yaml": "$ref: ./b.yaml\n"], .circle(reference: "./b.yaml", place: "b.yaml")),
        (
            ["openapi.yaml": schema("{$ref: '#/components/schemas/B'}\n    B: {$ref: '#/components/schemas/A'}")],
            .circle(reference: "#/components/schemas/A", place: "openapi.yaml#/components/schemas/B")
        ),
        (
            ["openapi.yaml": head() + "paths:\n  /a: {$ref: ./p.yaml}\n", "p.yaml": "get: {callbacks: {c: {x: {$ref: ./p.yaml}}}}\n"],
            .circle(reference: "./p.yaml", place: "p.yaml#/get/callbacks/c/x")
        ),
        (
            ["openapi.yaml": schema("{discriminator: {propertyName: k, mapping: {x: ./x/b.yaml, y: ./y/b.yaml}}}"), "x/b.yaml": "type: object\n", "y/b.yaml": "type: object\n"],
            .sameName(name: "B", first: "x/b.yaml", second: "y/b.yaml")
        ),
    ] as [([String: String], Refusal)])
    func refused(files: [String: String], refusal: Refusal) {
        #expect(throws: refusal) { try Self.joined(files) }
        #expect(refusal.localizedDescription == refusal.description)
        #expect(!refusal.description.contains(FileManager.default.temporaryDirectory.path))
    }

    @Test("a file that is not YAML is refused by its name")
    func notParsed() throws {
        do {
            _ = try Self.joined(["openapi.yaml": Self.schema("{$ref: ./b.yaml}"), "b.yaml": "a: [[[\n"])
            Issue.record("it was joined")
        } catch let Refusal.notParsed(file, message) {
            #expect(file == "b.yaml" && !message.isEmpty)
        }
    }

    @Test("examples that name files twice over do not grow without end; schemas that do so get names and stay small")
    func growth() throws {
        func files(_ first: String, _ each: (String) -> String) -> [String: String] {
            var files = ["openapi.yaml": Self.schema(first), "f40.yaml": "type: string\n"]
            for index in 0 ..< 40 {
                files["f\(index).yaml"] = each("[{$ref: ./f\(index + 1).yaml}, {$ref: ./f\(index + 1).yaml}]") + "\n"
            }
            return files
        }
        try Self.withFiles(files("{example: {$ref: ./f0.yaml}}") { $0 }) { root in
            var pass = Stitcher.Joining.Pass(folder: root, mostValues: 10000)
            #expect(throws: Refusal.tooLarge(values: 10000)) { try pass.join(root.appendingPathComponent("openapi.yaml")) }
        }
        try Self.withFiles(files("{allOf: [{$ref: ./f0.yaml}]}") { "allOf: \($0)" }) { root in
            var pass = Stitcher.Joining.Pass(folder: root, mostValues: 10000)
            let document = try pass.join(root.appendingPathComponent("openapi.yaml"))
            guard case let .mapping(schemas)? = try Self.value(document, "components", "schemas") else { return #expect(Bool(false), "no schemas") }
            // A and f1 to f40; f0 is used once
            #expect(schemas.pairs.count == 41)
        }
    }

    // MARK: A schema used in more than one place

    @Test("an unnamed schema that is used once is copied; from the second use on it stands once, and so does what it holds")
    func shared() throws {
        let files = [
            "openapi.yaml": Self.schema("{properties: {p: {$ref: ./price-tag.yaml}, q: {$ref: ./price-tag.yaml}, r: {$ref: ./once.yaml}}}"),
            "price-tag.yaml": "properties: {unit: {$ref: ./unit.yaml}}\n",
            "unit.yaml": "type: string\n",
            "once.yaml": "type: integer\n",
        ]
        let expected = """
        A:
          properties:
            p: {$ref: '#/components/schemas/PriceTag'}
            q: {$ref: '#/components/schemas/PriceTag'}
            r: {type: integer}
        PriceTag: {properties: {unit: {type: string}}}
        """
        let document = try Self.joined(files)
        #expect(try Self.value(document, "components", "schemas") == PureYAML.parse(expected), "\(document.text)")
        #expect(document.copied.isEmpty)
        #expect(document.files == ["openapi.yaml", "price-tag.yaml", "unit.yaml", "once.yaml"])
    }

    @Test("what a shared schema holds gets a name of its own only when it is used elsewhere too")
    func sharedInside() throws {
        let document = try Self.joined([
            "openapi.yaml": Self.schema("{properties: {p: {$ref: ./b.yaml}, q: {$ref: ./b.yaml}, r: {$ref: ./c.yaml}}}"),
            "b.yaml": "properties: {c: {$ref: ./c.yaml}}\n",
            "c.yaml": "type: string\n",
        ])
        let expected = """
        A: {properties: {p: {$ref: '#/components/schemas/B'}, q: {$ref: '#/components/schemas/B'}, r: {$ref: '#/components/schemas/C'}}}
        B: {properties: {c: {$ref: '#/components/schemas/C'}}}
        C: {type: string}
        """
        #expect(try Self.sorted(document) == PureYAML.parse(expected), "\(document.text)")
    }

    @Test("a shared schema whose name is taken, also in other letters, is copied as before, and the answer says which and why", arguments: ["B", "b", "b_"])
    func sharedNameTaken(name: String) throws {
        let document = try Self.joined([
            "openapi.yaml": Self.schema("{properties: {p: {$ref: ./x/b.yaml}, q: {$ref: ./x/b.yaml}}}\n    \(name): {type: integer}"),
            "x/b.yaml": "type: string\n",
        ])
        #expect(try Self.value(document, "components", "schemas", "A") == PureYAML.parse("properties: {p: {type: string}, q: {type: string}}"))
        #expect(document.copied == [.init(place: "x/b.yaml", name: "B", taken: "openapi.yaml#/components/schemas/\(name)")])
        #expect(document.copied.first?
            .description == "x/b.yaml is used in several places and was copied into each: its name would be B, and openapi.yaml#/components/schemas/\(name) has that name.")
    }

    @Test("a name that a discriminator needs goes before the name of a shared schema, whichever comes first")
    func neededNameGoesFirst() throws {
        let document = try Self.joined([
            "openapi.yaml": Self.schema("""

                  properties: {p: {$ref: ./x/b.yaml}, q: {$ref: ./x/b.yaml}}
                  discriminator: {propertyName: k, mapping: {y: ./y/b.yaml}}
            """),
            "x/b.yaml": "type: string\n",
            "y/b.yaml": "type: object\n",
        ])
        #expect(try Self.value(document, "components", "schemas", "B") == PureYAML.parse("type: object\n"))
        #expect(try Self.value(document, "components", "schemas", "A", "properties") == PureYAML.parse("{p: {type: string}, q: {type: string}}"))
        #expect(document.copied == [.init(place: "x/b.yaml", name: "B", taken: "y/b.yaml")])
    }

    @Test("a file that only refers to another one gets no name: what it leads to does")
    func sharedThroughAnother() throws {
        let document = try Self.joined([
            "openapi.yaml": Self.schema("{properties: {p: {$ref: ./way.yaml}, q: {$ref: ./way.yaml}}}"),
            "way.yaml": "$ref: ./end.yaml\n",
            "end.yaml": "type: string\n",
        ])
        let expected = "{A: {properties: {p: {$ref: '#/components/schemas/End'}, q: {$ref: '#/components/schemas/End'}}}, End: {type: string}}"
        #expect(try Self.value(document, "components", "schemas") == PureYAML.parse(expected), "\(document.text)")
    }

    @Test("only a schema gets a name: an answer, a parameter or an example used twice is copied")
    func onlySchemas() throws {
        let answers = "{responses: {'200': {$ref: ./r.yaml}}}"
        let document = try Self.joined([
            "openapi.yaml": Self.head() + "paths: {/a: {get: \(answers)}, /b: {get: \(answers)}}\n",
            "r.yaml": "description: d\n",
        ])
        #expect(try Self.value(document, "components") == nil)
        #expect(document.copied.isEmpty)
    }

    /// The schemas in the order of their names, for a test that does not judge in which order they were added.
    static func sorted(_ document: Stitcher.Joining.Document) throws -> PureYAML.Model.Value? {
        guard case let .mapping(schemas)? = try value(document, "components", "schemas") else { return nil }
        return .mapping(PureYAML.Model.Mapping(schemas.pairs.sorted { ($0.keyNode.stringValue ?? "") < ($1.keyNode.stringValue ?? "") }))
    }

    // MARK: The meaning

    @Test("a reference inside the second file means the second file, and one back to the first means the first")
    func insideASecondFile() throws {
        let document = try Self.joined([
            "openapi.yaml": Self.head() + "paths: {}\ncomponents:\n  schemas:\n    A: {$ref: './b.yaml#/A'}\n    Size: {type: integer}\n",
            "b.yaml": "A:\n  type: object\n  properties:\n    own: {$ref: '#/Size'}\n    first: {$ref: './openapi.yaml#/components/schemas/Size'}\nSize: {type: string}\n",
        ])
        #expect(try Self.value(document, "components", "schemas", "A", "properties", "own", "type") == .string("string"))
        #expect(try Self.value(document, "components", "schemas", "A", "properties", "first", "$ref") == .string("#/components/schemas/Size"))
    }

    @Test("a property may be called example, default or $ref; data is not looked into; an extension is data")
    func namesAndData() throws {
        let document = try Self.joined([
            "openapi.yaml": Self.schema("""

                  type: object
                  properties:
                    example: {$ref: ./b.yaml}
                    default: {$ref: ./c.yaml}
                    $ref: {type: integer}
                  enum: [{$ref: ./no.yaml}]
                  x-note: {$ref: ./no.yaml}
            """),
            "b.yaml": "type: string\n",
            "c.yaml": "type: string\n",
        ])
        for name in ["example", "default"] {
            #expect(try Self.value(document, "components", "schemas", "A", "properties", name, "type") == .string("string"))
        }
        #expect(try Self.value(document, "components", "schemas", "A", "properties", "$ref", "type") == .string("integer"))
        #expect(try Self.value(document, "components", "schemas", "A", "x-note", "$ref") == .string("./no.yaml"))
        #expect(document.files == ["openapi.yaml", "b.yaml", "c.yaml"])
    }

    @Test("an example kept in a file is copied to its place; a $ref in an example that names no file is data; one that leads outside is refused, and so is a circle")
    func examples() throws {
        func a(_ example: String) throws -> PureYAML.Model.Value? {
            try Self.value(
                Self.joined([
                    "openapi.yaml": Self.schema("{type: object, example: \(example)}"),
                    "e.yaml": "size: {$ref: ./size.yaml}\n",
                    "size.yaml": "3\n",
                    "c.yaml": "[{$ref: ./c.yaml}]\n",
                ]),
                "components", "schemas", "A", "example"
            )
        }
        #expect(try a("{$ref: ./e.yaml}") == PureYAML.parse("size: 3\n"))
        #expect(try a("[{of: {$ref: ./size.yaml}}]") == PureYAML.parse("[{of: 3}]\n"))
        for data in ["{$ref: ./no.yaml}", "{$ref: '#/a'}", "{$ref: 'https://example.com/a.yaml'}", "{$ref: ./e.yaml, more: 1}"] {
            #expect(try a(data) == PureYAML.parse(data))
        }
        #expect(throws: Refusal.outsideFolder(reference: "../e.yaml", place: "openapi.yaml#/components/schemas/A/example")) { try a("{$ref: ../e.yaml}") }
        #expect(throws: Refusal.circle(reference: "./c.yaml", place: "c.yaml#/0")) { try a("{$ref: ./c.yaml}") }
    }

    @Test("keys beside a reference: version 3.0 ignores them, 3.1 keeps them, and where both say something both hold")
    func siblings() throws {
        func a(_ version: String, _ second: String = "./c.yaml") throws -> PureYAML.Model.Value? {
            try Self.value(
                Self.joined([
                    "openapi.yaml": Self.schema("{properties: {p: {minLength: 2, $ref: ./b.yaml}, q: {type: number, $ref: \(second)}}}", version: version),
                    "b.yaml": "type: string\n",
                    "c.yaml": "type: string\n",
                ]),
                "components", "schemas", "A", "properties"
            )
        }
        #expect(try a("3.0.3") == PureYAML.parse("p: {type: string}\nq: {type: string}\n"))
        #expect(try a("3.1.0") == PureYAML.parse("p: {type: string, minLength: 2}\nq: {allOf: [{type: string}, {type: number}]}\n"))
        #expect(try a("3.1") == a("3.1.0"), "a version without quotes is a number")
        // the same beside a reference that stays one
        let name = "$ref: '#/components/schemas/B'"
        #expect(try a("3.0.3", "./b.yaml") == PureYAML.parse("p: {\(name)}\nq: {\(name)}\n"))
        #expect(try a("3.1.0", "./b.yaml") == PureYAML.parse("p: {minLength: 2, \(name)}\nq: {type: number, \(name)}\n"))
    }

    @Test("a schema that contains itself without a name anywhere gets one, also when the specification has no components")
    func selfContained() throws {
        let document = try Self.joined([
            "openapi.yaml": Self.head() + "paths: {/a: {get: {responses: {'200': {description: d, content: {application/json: {schema: {$ref: ./tree-node.yaml}}}}}}}}\n",
            "tree-node.yaml": "type: object\nproperties: {next: {$ref: ./tree-node.yaml}}\n",
        ])
        #expect(try Self.value(document, "components", "schemas") == PureYAML.parse("TreeNode: {type: object, properties: {next: {$ref: '#/components/schemas/TreeNode'}}}"))
        #expect(document.text.components(separatedBy: "#/components/schemas/TreeNode").count == 3)
    }

    @Test("JSON files are joined as YAML files are, and texts that look like something else stay texts")
    func texts() throws {
        let document = try Self.joined([
            "openapi.json": #"{"openapi":"3.0.3","info":{"title":"T","version":"1.0"},"paths":{},"components":{"schemas":{"A":{"$ref":"a.json"}}}}"#,
            "a.json": ##"{"type":"string","enum":["yes","1.0","null","~","2026-01-01","# no","a: b"," x ","","0x1F","line\nline"]}"##,
        ], "openapi.json")
        #expect(try Self.value(document, "info", "version") == .string("1.0"))
        let words = ["yes", "1.0", "null", "~", "2026-01-01", "# no", "a: b", " x ", "", "0x1F", "line\nline"]
        #expect(try Self.value(document, "components", "schemas", "A", "enum") == .sequence(words.map { .string($0) }))
    }
}
