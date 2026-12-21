# Third-party notices

Devmachine is under the [MIT license](LICENSE). It ships these parts, each
under its own license. The full texts are in `Resources/Licenses`, and inside
the app at `Contents/Resources/Licenses`.

## Programs the app runs

| Program | License | Source |
|---|---|---|
| mosh-client 1.4.0 | GPL-3.0 | https://github.com/mobile-shell/mosh/releases/download/mosh-1.4.0/mosh-1.4.0.tar.gz |
| zmx | MIT | https://github.com/neurosnap/zmx |

`mosh-client` is a separate program that the app starts, and it is not linked
into it. It is built without changes from the source above by
`scripts/fetch_mosh.sh`, with protobuf (BSD-3-Clause) linked in.

## Libraries

| Library | License |
|---|---|
| [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) | MIT |
| [swift-markdown-ui](https://github.com/gonzalezreal/swift-markdown-ui) | MIT |
| [NetworkImage](https://github.com/gonzalezreal/NetworkImage) | MIT |
| [swift-cmark](https://github.com/swiftlang/swift-cmark) | BSD-2-Clause and others |
| [Yams](https://github.com/jpsim/Yams) | MIT |
| [HighlightSwift](https://github.com/appstefan/HighlightSwift) | MIT |
| [highlight.js](https://github.com/highlightjs/highlight.js) | BSD-3-Clause |

## Fonts, icons and photos

- Geist and Geist Mono: SIL Open Font License, in `Resources/Fonts/OFL.txt`.
- Coding agent icons: the license files beside them in
  `Resources/HarnessIcons`. The names and logos belong to their owners.
- Photos: Unsplash, credited in the [README](README.md) and in Settings. The
  MIT license does not cover them.
