import Foundation
import PureYAML

extension Stitcher.Joining {
    /// Joins files in two steps, as a compiler resolves names: first the table of what has a name (`components` of the first file), then every reference through that table. A
    /// schema that turns out to need a name is entered into the table and the second step runs again, until nothing new is needed.
    struct Pass {
        typealias Value = PureYAML.Model.Value
        typealias Mapping = PureYAML.Model.Mapping
        typealias Pair = PureYAML.Model.Pair
        typealias Target = Stitcher.Joining.Target
        typealias Position = Stitcher.Joining.Position
        typealias Refusal = Stitcher.Joining.Refusal

        /// One entry of `components`, and where its contents stand.
        private struct Component {
            let kind: String
            let name: String
            let target: Target
            /// Whether it has its name only because it is used in several places. It could be copied instead, so it gives the name up to a schema that cannot.
            var isOnlyShared = false

            var reference: String {
                Target(file: "", pointer: ["components", kind, name]).fragment
            }
        }

        /// The most values a joined document may have.
        private let mostValues: Int
        private var files: Files
        private var root = ""
        /// Whether the keys beside a `$ref` count (from 3.1 on).
        private var keepsSiblings = false
        private var components: [Component] = []
        private var added: [Component] = []
        /// The reference that stands for a place: the table.
        private var names: [Target: String] = [:]
        private var count = 0
        /// Whether the table changed in this round: what was written before the change is then not right, and another round follows.
        private var isChanged = false
        /// The schemas copied in this round, and those copied once more because their name is taken.
        private var seen: Set<Target> = []
        private var copied: [Document.Copied] = []

        init(folder: URL, mostValues: Int = 5_000_000) {
            self.mostValues = mostValues
            files = Files(folder: folder)
        }

        mutating func join(_ file: URL) throws -> Document {
            root = try files.first(file)
            let top = try files.value(of: root, place: nil)
            guard let mapping = top.mapping, let version = mapping["openapi"]?.version, version.hasPrefix("3.") else {
                throw Refusal.notOpenAPI3(file: root)
            }
            keepsSiblings = !version.hasPrefix("3.0")
            try declare(mapping["components"])
            var joined: Value
            // It ends: a round that changes the table names a place that had no name, or takes a name from a shared schema for one that needs it. The second can happen once for
            // each name, and there are no more places than the files have.
            repeat {
                isChanged = false
                count = 0
                seen = []
                copied = []
                joined = try document(mapping)
            } while isChanged
            let text = PureYAML.dump(joined, options: PureYAML.Emitting.Options(scalarStyle: .plainWhenSafe))
            return Document(text: text, files: files.read, copied: copied)
        }
    }
}

// MARK: The table

extension Stitcher.Joining.Pass {
    /// Enters every component. Its own place comes first, then the places its references lead through; a place that two components lead to belongs to the first.
    private mutating func declare(_ value: Value?) throws {
        guard let value else { return }
        let (kinds, place) = try entries(value, at: Target(file: root, pointer: ["components"]))
        for kind in kinds?.pairs ?? [] {
            guard let name = kind.keyNode.stringValue, !name.hasPrefix("x-") else { continue }
            let (list, place) = try entries(kind.value, at: place.child(name))
            for entry in list?.pairs ?? [] {
                guard let entryName = entry.keyNode.stringValue else { continue }
                components.append(Component(kind: name, name: entryName, target: place.child(entryName)))
            }
        }
        for component in components {
            names[component.target] = component.reference
            names[Target(file: root, pointer: ["components", component.kind, component.name])] = component.reference
        }
        // The components that are only another name for one, with the reference that says so.
        var other: [String: (name: String, reference: String, place: String)] = [:]
        for component in components {
            var place = component.target
            var passed: Set<Target> = [place]
            // The reference that led to `place`, and where it stands.
            var way = (reference: component.reference, place: component.target.description)
            while let (reference, _) = try contents(of: place, for: way.reference, place: way.place).value.reference {
                let next = try files.target(of: reference, in: place.file, place: place.description)
                guard passed.insert(next).inserted else { throw Refusal.circle(reference: reference, place: place.description) }
                // a place that is another component's own ends the way: this one is only another name for it
                if let taken = names[next], taken != component.reference {
                    other[component.reference] = (taken, reference, place.description)
                    break
                }
                names[next] = component.reference
                way = (reference, place.description)
                place = next
            }
        }
        // names that only name each other have no contents anywhere
        for component in components {
            var name = component.reference
            var passed: Set<String> = [name]
            while let next = other[name] {
                guard passed.insert(next.name).inserted else { throw Refusal.circle(reference: next.reference, place: next.place) }
                name = next.name
            }
        }
    }

    /// A mapping of names that may itself stand in another file, and the place it stands in.
    private mutating func entries(_ value: Value, at place: Target) throws -> (Mapping?, Target) {
        var (value, place) = (value, place)
        var passed: Set<Target> = [place]
        while let (reference, _) = value.reference {
            let next = try files.target(of: reference, in: place.file, place: place.description)
            guard passed.insert(next).inserted else { throw Refusal.circle(reference: reference, place: place.description) }
            (value, place) = try contents(of: next, for: reference, place: place.description)
        }
        return (value.mapping, place)
    }

    /// What stands at a place. The way there may lead through a reference; the place that comes back is the one after it.
    private mutating func contents(of target: Target, for reference: String, place: String, depth: Int = 0) throws -> (value: Value, place: Target) {
        guard depth < 100 else { throw Refusal.circle(reference: reference, place: place) }
        var value = try files.value(of: target.file, place: place)
        var at = Target(file: target.file)
        for (index, key) in target.pointer.enumerated() {
            if let next = value.mapping?[key] {
                value = next
            } else if let items = value.items, let number = Int(key), items.indices.contains(number) {
                value = items[number]
            } else if let (through, _) = value.reference {
                var next = try files.target(of: through, in: at.file, place: at.description)
                next.pointer += target.pointer[index...]
                return try contents(of: next, for: reference, place: place, depth: depth + 1)
            } else {
                throw Refusal.nothingThere(reference: reference, place: place)
            }
            at = at.child(key)
        }
        return (value, at)
    }

    /// The name a schema gets from its file, or from the last word of its place in the file.
    private static func name(for target: Target) -> String {
        let last = target.pointer.last ?? URL(fileURLWithPath: target.file).deletingPathExtension().lastPathComponent
        let words = last.split { !($0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_")) }
        let name = words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
        return name.isEmpty ? "Schema" : name
    }

    /// Gives a name to a schema that cannot do without one.
    private mutating func add(_ target: Target) throws -> String {
        let component = Component(kind: "schemas", name: Self.name(for: target), target: target)
        if let other = (components + added).first(where: { $0.kind == "schemas" && $0.name == component.name && !$0.isOnlyShared }) {
            throw Refusal.sameName(name: component.name, first: other.target.description, second: target.description)
        }
        for other in added where other.isOnlyShared && Self.isSame(other.name, component.name) {
            names[other.target] = nil
        }
        added.removeAll { $0.isOnlyShared && Self.isSame($0.name, component.name) }
        return enter(component)
    }

    /// Gives a name to a schema that is used in several places, or `nil` when the name is taken: then it is copied.
    private mutating func share(_ target: Target) -> String? {
        let component = Component(kind: "schemas", name: Self.name(for: target), target: target, isOnlyShared: true)
        guard let other = (components + added).first(where: { $0.kind == "schemas" && Self.isSame($0.name, component.name) }) else {
            return enter(component)
        }
        let place = target.description
        if !copied.contains(where: { $0.place == place }) {
            let taken = components.contains { $0.reference == other.reference } ? Target(file: root, pointer: ["components", other.kind, other.name]) : other.target
            copied.append(Stitcher.Joining.Document.Copied(place: place, name: component.name, taken: taken.description))
        }
        return nil
    }

    private mutating func enter(_ component: Component) -> String {
        added.append(component)
        names[component.target] = component.reference
        isChanged = true
        return component.reference
    }

    /// Whether a program that makes code from the names could give both one name: `loan-type` and `LoanType`.
    private static func isSame(_ first: String, _ second: String) -> Bool {
        func bare(_ name: String) -> String {
            name.lowercased().filter { $0.isLetter || $0.isNumber }
        }
        return first == second || bare(first) == bare(second)
    }
}

// MARK: The document

extension Stitcher.Joining.Pass {
    private mutating func document(_ mapping: Mapping) throws -> Value {
        let place = Target(file: root)
        let before = added
        var pairs: [Pair] = []
        for pair in mapping.pairs where pair.keyNode.stringValue != "components" {
            let key = pair.keyNode.stringValue ?? ""
            try pairs.append(Pair(keyNode: pair.keyNode, value: written(pair.value, at: place.child(key), as: Position.document.child(key), inside: [])))
        }
        // The components are written after the rest and stand where they stood, so that what the rest added is among them.
        let index = mapping.pairs.firstIndex { $0.keyNode.stringValue == "components" } ?? pairs.count
        // Only those with a name since before this round: a schema named in this round was copied in it already, and what it holds would be counted twice.
        let list = try componentList(mapping["components"], and: before)
        if mapping["components"] != nil || !added.isEmpty {
            pairs.insert(Pair(keyNode: .string("components"), value: list), at: index)
        }
        return .mapping(Mapping(pairs))
    }

    private mutating func componentList(_ value: Value?, and added: [Component]) throws -> Value {
        var kinds: [Pair] = []
        if let value {
            let (mapping, place) = try entries(value, at: Target(file: root, pointer: ["components"]))
            // whatever is no mapping is no list of names either, and stays as it is
            guard let mapping else { return value }
            for kind in mapping.pairs {
                let name = kind.keyNode.stringValue ?? ""
                guard !name.hasPrefix("x-"), let list = try entries(kind.value, at: place.child(name)).0 else {
                    kinds.append(kind)
                    continue
                }
                let own = components.filter { $0.kind == name }
                var pairs: [Pair] = []
                for entry in list.pairs {
                    guard let component = own.first(where: { $0.name == entry.keyNode.stringValue }) else {
                        pairs.append(entry)
                        continue
                    }
                    try pairs.append(Pair(keyNode: entry.keyNode, value: contents(of: component)))
                }
                kinds.append(Pair(keyNode: kind.keyNode, value: .mapping(Mapping(pairs))))
            }
        }
        // writing an added schema may add another one: the round after this has it
        var new: [Pair] = []
        for component in added {
            try new.append(Pair(keyNode: .string(component.name), value: contents(of: component)))
        }
        guard !new.isEmpty else { return .mapping(Mapping(kinds)) }
        if let index = kinds.firstIndex(where: { $0.keyNode.stringValue == "schemas" }) {
            kinds[index].value = .mapping(Mapping((kinds[index].value.mapping?.pairs ?? []) + new))
        } else {
            kinds.append(Pair(keyNode: .string("schemas"), value: .mapping(Mapping(new))))
        }
        return .mapping(Mapping(kinds))
    }

    private mutating func contents(of component: Component) throws -> Value {
        let position: Position = component.kind == "schemas" ? .schema : .object
        let (value, place) = try contents(of: component.target, for: component.reference, place: component.reference)
        return try written(value, at: place, as: position, inside: [], placing: component.reference)
    }

    /// A value as it stands in the joined document. `inside` holds the copies it stands in, with the kind of each; `placing` is the component whose contents this is.
    private mutating func written(
        _ value: Value,
        at place: Target,
        as position: Position,
        inside copies: [(target: Target, position: Position)],
        placing component: String? = nil
    ) throws -> Value {
        count += 1
        guard count <= mostValues, copies.count < 200 else { throw Refusal.tooLarge(values: mostValues) }
        if position == .data {
            return value
        }
        if position == .example, let (reference, siblings) = value.reference, siblings.isEmpty,
           let target = try files.example(reference, in: place.file, place: place.description)
        {
            guard !copies.contains(where: { $0.target == target }) else { throw Refusal.circle(reference: reference, place: place.description) }
            let (value, found) = try contents(of: target, for: reference, place: place.description)
            return try written(value, at: found, as: .example, inside: copies + [(target, position)])
        }
        if position == .mapping, let text = value.string {
            return try .string(discriminated(text, at: place))
        }
        if position.mayBeReference, let (reference, siblings) = value.reference {
            return try followed(reference, siblings, at: place, as: position, inside: copies, placing: component)
        }
        if let items = value.items {
            var list: [Value] = []
            for (index, item) in items.enumerated() {
                try list.append(written(item, at: place.child(String(index)), as: position, inside: copies))
            }
            return .sequence(list)
        }
        guard let mapping = value.mapping else { return value }
        var pairs: [Pair] = []
        for pair in mapping.pairs {
            let key = pair.keyNode.stringValue ?? ""
            try pairs.append(Pair(keyNode: pair.keyNode, value: written(pair.value, at: place.child(key), as: position.child(key), inside: copies)))
        }
        return .mapping(Mapping(pairs))
    }

    /// The value of a discriminator's mapping: the name of a schema, or a reference to one.
    private mutating func discriminated(_ text: String, at place: Target) throws -> String {
        let isReference = text.contains("/") || text.contains("#") || [".yaml", ".yml", ".json"].contains { text.lowercased().hasSuffix($0) }
        guard isReference else { return text }
        let target = try files.target(of: text, in: place.file, place: place.description)
        if let name = names[target] {
            return name
        }
        guard target.file != root else { return target.fragment }
        _ = try contents(of: target, for: text, place: place.description)
        return try add(target)
    }

    /// What stands for a reference: another reference, or a copy.
    private mutating func followed(
        _ reference: String,
        _ siblings: [Pair],
        at place: Target,
        as position: Position,
        inside copies: [(target: Target, position: Position)],
        placing component: String?
    ) throws -> Value {
        let target = try files.target(of: reference, in: place.file, place: place.description)
        if let name = names[target], name != component {
            return pointer(name, siblings, as: position)
        }
        if target.file == root, names[target] == nil {
            return pointer(target.fragment, siblings, as: position)
        }
        if let first = copies.firstIndex(where: { $0.target == target }) {
            // only a schema may contain itself, and only something with a name can be referred to
            guard position == .schema, copies[first...].allSatisfy({ $0.position == .schema }) else {
                throw Refusal.circle(reference: reference, place: place.description)
            }
            return try pointer(add(target), siblings, as: position)
        }
        let (value, found) = try contents(of: target, for: reference, place: place.description)
        // A file that is itself only a reference is the way to a schema and no schema: what it leads to is counted.
        let isWay = value.reference.map { !keepsSiblings || $0.1.isEmpty } ?? false
        if position == .schema, !isWay, !seen.insert(target).inserted, let name = share(target) {
            return pointer(name, siblings, as: position)
        }
        let copy = try written(value, at: found, as: position, inside: copies + [(target, position)], placing: component)
        return beside(copy, siblings, as: position)
    }

    private func pointer(_ name: String, _ siblings: [Pair], as position: Position) -> Value {
        let own = Pair(keyNode: .string("$ref"), value: .string(name))
        guard keepsSiblings else { return .mapping(Mapping([own])) }
        let kept = position == .schema ? siblings : siblings.filter { ["summary", "description"].contains($0.keyNode.stringValue) }
        return .mapping(Mapping(kept + [own]))
    }

    /// A copy with the keys that stood beside the reference. In a schema of 3.0 they do not count. In one of 3.1 both must hold, which `allOf` says when a key is in both.
    /// Anywhere else a key of the copy goes first.
    private func beside(_ copy: Value, _ siblings: [Pair], as position: Position) -> Value {
        guard !siblings.isEmpty, let mapping = copy.mapping else { return copy }
        let new = siblings.filter { mapping[$0.keyNode] == nil }
        guard position == .schema else { return .mapping(Mapping(mapping.pairs + new)) }
        guard keepsSiblings else { return copy }
        guard new.count < siblings.count else { return .mapping(Mapping(mapping.pairs + new)) }
        return .mapping(Mapping([Pair(keyNode: .string("allOf"), value: .sequence([copy, .mapping(Mapping(siblings))]))]))
    }
}

// MARK: Values

private extension PureYAML.Model.Value {
    var mapping: PureYAML.Model.Mapping? {
        guard case let .mapping(mapping) = self else { return nil }
        return mapping
    }

    var items: [PureYAML.Model.Value]? {
        guard case let .sequence(items) = self else { return nil }
        return items
    }

    var string: String? {
        guard case let .string(text) = self else { return nil }
        return text
    }

    /// The version of the document, which a person may have written without quotes: `openapi: 3.1` is a number.
    var version: String? {
        switch self {
        case let .string(text): text
        case let .double(number): String(number)
        default: nil
        }
    }

    /// The text of `$ref` and the keys beside it, for a mapping that has one with a text.
    var reference: (String, [PureYAML.Model.Pair])? {
        guard let mapping, let text = mapping["$ref"]?.string else { return nil }
        return (text, mapping.pairs.filter { $0.keyNode.stringValue != "$ref" })
    }
}
