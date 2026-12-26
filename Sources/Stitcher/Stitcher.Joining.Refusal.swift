import Foundation

public extension Stitcher.Joining {
    /// Why a specification was not joined. A place is a file and the place in it, `schemas/tea.yaml#/properties/origin`; paths are relative to the folder the files may come from.
    enum Refusal: Error, Sendable, Hashable {
        /// The first file has no `openapi: 3`.
        case notOpenAPI3(file: String)
        /// A file is not there or cannot be read. `place` names it; it is `nil` for the first file.
        case notReadable(file: String, place: String?)
        /// A file is not YAML or JSON.
        case notParsed(file: String, message: String)
        /// A reference leads to an address. Nothing is ever fetched.
        case address(reference: String, place: String)
        /// A reference leads to a file outside the folder. It was not read.
        case outsideFolder(reference: String, place: String)
        /// The file is there, and what the reference names in it is not.
        case nothingThere(reference: String, place: String)
        /// References that lead back to where they began, with nothing in between that could be written.
        case circle(reference: String, place: String)
        /// Two different schemas would get one name.
        case sameName(name: String, first: String, second: String)
        /// The joined document would be too large: files that name files that name files, each more than once.
        case tooLarge(values: Int)
    }
}

extension Stitcher.Joining.Refusal: LocalizedError, CustomStringConvertible {
    public var errorDescription: String? {
        description
    }

    public var description: String {
        switch self {
        case let .notOpenAPI3(file): "\(file) is no OpenAPI file of version 3: it has no `openapi: 3`."
        case let .notReadable(file, place): "The file \(file)\(place.map { ", which \($0) names," } ?? "") is not there or cannot be read."
        case let .notParsed(file, message): "The file \(file) is neither YAML nor JSON: \(message)"
        case let .address(reference, place): "\(place) refers to the address \(reference). Nothing is fetched: put that file beside the others and refer to it there."
        case let .outsideFolder(reference, place): "\(place) refers to \(reference), which lies outside the folder the files may come from. It was not read."
        case let .nothingThere(reference, place): "\(place) refers to \(reference), and there is nothing at that place."
        case let .circle(reference, place): "\(place) refers to \(reference), which leads back to itself."
        case let .sameName(name, first, second): "\(first) and \(second) would both be called \(name). Give one of them a name under `components.schemas`."
        case let .tooLarge(values): "The joined document would have more than \(values) values."
        }
    }
}
