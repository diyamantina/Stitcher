import Foundation

public extension Stitcher {
    /// Joining a specification of several files into one document in which each file that has a name stands once.
    ///
    /// ``Stitcher/stitch(from:)-(URL)`` copies a file into every place that names it. That document says the same, but the names are lost: a schema that forty operations share
    /// stands there forty times. ``Stitcher/join(_:within:)`` keeps the names, so that a program that makes code from the document makes one type of it.
    enum Joining {}

    /// Joins a specification that is spread over several files into one document.
    ///
    /// - A file that `components` of the first file names stands there once, and every other reference to it becomes a reference to that component.
    /// - A schema without a name there gets one from its file name when it cannot do without: when a discriminator names it, or when it contains itself. It is added at the end
    ///   of `components.schemas`.
    /// - So does a schema that is used in more than one place, unless the name is taken: then it is copied into each, and ``Joining/Document/copied`` says so.
    /// - Every other file is copied to the place that names it.
    /// - A reference that begins with `#` means the file it stands in, whichever file that is.
    /// - Defaults, enumerations and extensions (`x-`) are data and stay as they are. So do examples, except that a `$ref` alone in its place, to a file that is there, is
    ///   replaced by the contents of that file.
    /// - Beside a reference to a schema, version 3.0 ignores every other key, so they are left out; from 3.1 on they count, so they stay.
    ///
    /// It reads files only, never an address, and only files inside one folder. Links are followed before that is judged.
    ///
    /// - Parameters:
    ///   - file: The first file, with `openapi`, `info` and `paths`.
    ///   - folder: The folder every file must lie in; without it, the folder of the first file.
    /// - Throws: ``Stitcher/Joining/Refusal``.
    static func join(_ file: URL, within folder: URL? = nil) throws -> Joining.Document {
        var pass = Joining.Pass(folder: folder ?? file.deletingLastPathComponent())
        return try pass.join(file)
    }
}
