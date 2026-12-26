# 🪡 Stitcher

Swift library that resolves external `$ref` references in multi-file/multi-folder OpenAPI specs and stitches them into a single document.

Stitcher is the resolver layer behind tools like [OpenAPIDoctor](https://github.com/diyamantina/OpenAPIDoctor): use it when an OpenAPI spec is scattered across YAML or JSON files and needs to be inspected, validated, repaired, or passed into generation as one resolved document.

[![macOS](https://github.com/diyamantina/Stitcher/actions/workflows/macos.yml/badge.svg)](https://github.com/diyamantina/Stitcher/actions/workflows/macos.yml)
[![Linux](https://github.com/diyamantina/Stitcher/actions/workflows/linux.yml/badge.svg)](https://github.com/diyamantina/Stitcher/actions/workflows/linux.yml)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fdiyamantina%2FStitcher%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/diyamantina/Stitcher)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fdiyamantina%2FStitcher%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/diyamantina/Stitcher)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Contributor Covenant](https://img.shields.io/badge/Contributor%20Covenant-2.1-4baaaa.svg)](CODE_OF_CONDUCT.md)

## Features

- Resolves external `$ref` references from local files and URLs
- Handles nested references across multiple folders (`../core/schemas/`)
- Supports JSON pointer syntax (`#/components/schemas/User`)
- Detects circular references
- Joins files under their names, each once, for making code (`join`)
- Caches resolved files for performance
- Works on macOS, iOS, and Linux

## Installation

Add to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/diyamantina/Stitcher.git", from: "1.0.0")
]
```

Then add `Stitcher` to your target dependencies:

```swift
.target(
    name: "YourTarget",
    dependencies: ["Stitcher"]
)
```

## Usage

```swift
import Stitcher

let stitcher = Stitcher()

// From file path
let result = try await stitcher.stitch(from: "/path/to/openapi.yaml")

// From URL (local or remote)
let url = URL(string: "https://example.com/api/openapi.yaml")!
let result = try await stitcher.stitch(from: url)

// From string content (baseURL needed for relative $ref resolution)
let yaml = """
openapi: 3.0.3
info:
  title: My API
  version: 1.0.0
components:
  schemas:
    User:
      $ref: ./schemas/user.yaml
paths: {}
"""
let baseURL = URL(fileURLWithPath: "/path/to/spec/directory/openapi.yaml")
let result = try await stitcher.stitch(content: yaml, baseURL: baseURL)
```

## Example

Given this multi-file structure:

```
api/
├── openapi.yaml
├── schemas/
│   ├── user.yaml
│   └── error.yaml
└── paths/
    └── users.yaml
```

Where `openapi.yaml` contains:

```yaml
openapi: 3.0.3
info:
  title: My API
  version: 1.0.0
components:
  schemas:
    User:
      $ref: ./schemas/user.yaml
    Error:
      $ref: ./schemas/error.yaml
paths:
  /users:
    $ref: ./paths/users.yaml
```

Stitcher will resolve all `$ref` references and produce a single YAML document with all schemas and paths inlined.

## Keeping the names

`stitch` copies a file into every place that names it. For reading or checking a
document that is enough. For making code from it, it is not: a schema that forty
operations share would become forty types.

`join` puts each file that has a name into `components` once, and lets every
other reference point there:

```swift
let folder = URL(fileURLWithPath: "/path/to/specifications")
let first = folder.appendingPathComponent("shop/openapi.yaml")

let document = try Stitcher.join(first, within: folder)
print(document.text)   // the joined YAML
print(document.files)  // the files it read, relative to the folder
```

It differs from `stitch` in what it may read. It never fetches an address, and it
reads only files inside `folder`, which is the folder of the first file when you
leave it out. Links are followed before that is judged. What it refuses, it
refuses with the file and the place (`Stitcher.Joining.Refusal`).

A schema without a name gets one from its file name when a discriminator names it,
when it contains itself, or when it is used in more than one place. If that last
kind would get a name that is taken, it is copied into each place instead, and
`document.copied` says which one and why. Every other unnamed file is copied, as
`stitch` does.

## Error Handling

```swift
do {
    let result = try await stitcher.stitch(from: path)
} catch StitcherError.circularReference(let ref) {
    print("Circular reference detected: \(ref)")
} catch StitcherError.fetchFailed(let url) {
    print("Failed to fetch: \(url)")
} catch StitcherError.parseError(let message) {
    print("Parse error: \(message)")
} catch StitcherError.refNotFound(let ref) {
    print("Reference not found: \(ref)")
}
```

## Contributing

Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for setup,
conventions, and the PR workflow. By participating you agree to the
[Code of Conduct](CODE_OF_CONDUCT.md).

- **Need help?** See [SUPPORT.md](SUPPORT.md).
- **Found a security issue?** Do not open a public issue. See [SECURITY.md](SECURITY.md).
- **Changelog**: [CHANGELOG.md](CHANGELOG.md).

## License

Released under the [MIT License](LICENSE).
