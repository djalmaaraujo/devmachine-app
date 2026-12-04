import XCTest
@testable import DevmachineCore

private let fixture = Data("""
{
  "themes": [
    {
      "id": "ocean",
      "title": "Ocean",
      "photos": [
        { "id": "aaa111", "user": "alice", "name": "Alice Stone", "cdn": "photo-1", "bundled": true },
        { "id": "bbb222", "user": "bob", "name": "Bob Reed", "cdn": "photo-2" }
      ]
    },
    {
      "id": "space",
      "title": "Space",
      "photos": [
        { "id": "ccc333", "user": "carol", "name": "Carol Vine", "cdn": "photo-3" }
      ]
    }
  ]
}
""".utf8)

private func sample() throws -> WallpaperLibrary {
    try WallpaperLibrary.load(from: fixture)
}

/// The file the app ships, read from the repo so the test covers the real data.
private func shipped() throws -> WallpaperLibrary {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let data = try Data(contentsOf: root.appendingPathComponent("Resources/wallpapers.json"))
    return try WallpaperLibrary.load(from: data)
}

final class WallpaperLibraryTests: XCTestCase {
    func testLoadReadsThemesInOrder() throws {
        let library = try sample()
        XCTAssertEqual(library.themes.map(\.id), ["ocean", "space"])
        XCTAssertEqual(library.themes.map(\.title), ["Ocean", "Space"])
        XCTAssertEqual(library.themes.first?.photos.count, 2)
    }

    func testPhotosFlattensEveryTheme() throws {
        XCTAssertEqual(try sample().photos.map(\.id), ["aaa111", "bbb222", "ccc333"])
    }

    func testMissingBundledFlagMeansFalse() throws {
        let library = try sample()
        XCTAssertEqual(library.photo(id: "aaa111")?.bundled, true)
        XCTAssertEqual(library.photo(id: "bbb222")?.bundled, false)
    }

    func testBundledPhotoIsTheFlaggedOne() throws {
        XCTAssertEqual(try sample().bundledPhoto?.id, "aaa111")
    }

    func testPhotoLookupAnswersNilForAnUnknownID() throws {
        XCTAssertNil(try sample().photo(id: "nope"))
    }

    func testThemeLookupByID() throws {
        XCTAssertEqual(try sample().theme(id: "space")?.photos.count, 1)
        XCTAssertNil(try sample().theme(id: "forest"))
    }

    func testThemeOfPhotoFindsTheOwningTheme() throws {
        XCTAssertEqual(try sample().theme(ofPhoto: "ccc333")?.id, "space")
        XCTAssertNil(try sample().theme(ofPhoto: "nope"))
    }

    func testImageURLAsksTheCDNForTheFullWidth() throws {
        let library = try sample()
        let photo = try XCTUnwrap(library.photo(id: "bbb222"))
        XCTAssertEqual(
            library.imageURL(photo)?.absoluteString,
            "https://images.unsplash.com/photo-2?w=1920&q=80&fm=jpg&fit=max"
        )
    }

    func testImageURLTakesACustomWidth() throws {
        let library = try sample()
        let photo = try XCTUnwrap(library.photo(id: "bbb222"))
        XCTAssertEqual(
            library.imageURL(photo, width: 640)?.absoluteString,
            "https://images.unsplash.com/photo-2?w=640&q=80&fm=jpg&fit=max"
        )
    }

    func testThumbnailURLIsSmallerAndCheaper() throws {
        let library = try sample()
        let photo = try XCTUnwrap(library.photo(id: "bbb222"))
        XCTAssertEqual(
            library.thumbnailURL(photo)?.absoluteString,
            "https://images.unsplash.com/photo-2?w=640&q=60&fm=jpg&fit=max"
        )
    }

    func testPageAndProfileURLsPointAtUnsplash() throws {
        let library = try sample()
        let photo = try XCTUnwrap(library.photo(id: "ccc333"))
        XCTAssertEqual(library.pageURL(photo)?.absoluteString, "https://unsplash.com/photos/ccc333")
        XCTAssertEqual(library.profileURL(photo)?.absoluteString, "https://unsplash.com/@carol")
    }

    func testCreditNamesThePhotographer() throws {
        let photo = try XCTUnwrap(try sample().photo(id: "ccc333"))
        XCTAssertEqual(photo.credit, "Photo by Carol Vine on Unsplash")
    }

    func testLoadRejectsBrokenJSON() {
        XCTAssertThrowsError(try WallpaperLibrary.load(from: Data("{}".utf8)))
    }

    func testEmptyLibraryHasNoPhotos() {
        XCTAssertTrue(WallpaperLibrary.empty.photos.isEmpty)
        XCTAssertNil(WallpaperLibrary.empty.bundledPhoto)
    }

    func testShippedLibraryHasSixThemesAndUniquePhotos() throws {
        let library = try shipped()
        XCTAssertEqual(
            library.themes.map(\.id),
            ["surfing", "city", "mountains", "ocean", "space", "abstract"]
        )
        XCTAssertEqual(library.photos.count, 31)
        XCTAssertEqual(Set(library.photos.map(\.id)).count, 31)
        XCTAssertTrue(library.photos.allSatisfy { !$0.cdn.isEmpty && !$0.user.isEmpty && !$0.name.isEmpty })
    }

    func testShippedLibraryMarksExactlyOnePhotoAsBundled() throws {
        XCTAssertEqual(try shipped().photos.filter(\.bundled).count, 1)
    }
}

final class WallpaperChoiceTests: XCTestCase {
    private func roundTrip(_ choice: WallpaperChoice) throws -> WallpaperChoice {
        let data = try JSONEncoder().encode(choice)
        return try JSONDecoder().decode(WallpaperChoice.self, from: data)
    }

    func testEveryCaseSurvivesARoundTrip() throws {
        for choice: WallpaperChoice in [
            .bundled, .unsplash(id: "aaa111"), .gradient(name: "midnight"), .networkMap(.compact), .networkMap(.large),
            .image(path: "/Users/alice/Pictures/dusk over the bay.jpg"),
        ] {
            XCTAssertEqual(try roundTrip(choice), choice)
        }
    }

    func testEncodingKeepsAStableShape() throws {
        let data = try JSONEncoder().encode(WallpaperChoice.unsplash(id: "aaa111"))
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: String])
        XCTAssertEqual(json, ["kind": "unsplash", "id": "aaa111"])
    }

    func testDecodesTheDocumentedShape() throws {
        let decoder = JSONDecoder()
        XCTAssertEqual(
            try decoder.decode(WallpaperChoice.self, from: Data(#"{"kind":"bundled"}"#.utf8)),
            .bundled
        )
        XCTAssertEqual(
            try decoder.decode(WallpaperChoice.self, from: Data(#"{"kind":"gradient","name":"ember"}"#.utf8)),
            .gradient(name: "ember")
        )
    }

    func testTheNetworkMapSavesItsSize() throws {
        for (size, raw) in [(NetworkMapSize.compact, "compact"), (.large, "large")] {
            let data = try JSONEncoder().encode(WallpaperChoice.networkMap(size))
            let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: String])
            XCTAssertEqual(json, ["kind": "networkMap", "size": raw])
        }
    }

    func testAMapSavedBeforeItHadASizeIsTheCompactOne() throws {
        XCTAssertEqual(
            try JSONDecoder().decode(WallpaperChoice.self, from: Data(#"{"kind":"networkMap"}"#.utf8)),
            .networkMap(.compact)
        )
    }

    func testAMapSizeFromANewerBuildFallsBackToCompact() throws {
        XCTAssertEqual(
            try JSONDecoder().decode(WallpaperChoice.self, from: Data(#"{"kind":"networkMap","size":"huge"}"#.utf8)),
            .networkMap(.compact)
        )
    }

    func testSettingsSavedBeforeTheNetworkMapStillLoad() throws {
        let decoder = JSONDecoder()
        let saved = [
            (#"{"kind":"bundled"}"#, WallpaperChoice.bundled),
            (#"{"kind":"unsplash","id":"aaa111"}"#, .unsplash(id: "aaa111")),
            (#"{"kind":"gradient","name":"peaks"}"#, .gradient(name: "peaks")),
            (#"{}"#, .bundled),
        ]
        for (json, choice) in saved {
            XCTAssertEqual(try decoder.decode(WallpaperChoice.self, from: Data(json.utf8)), choice, json)
        }
    }

    func testAnImageSavesItsPath() throws {
        let data = try JSONEncoder().encode(WallpaperChoice.image(path: "/Users/alice/Pictures/dusk.heic"))
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: String])
        XCTAssertEqual(json, ["kind": "image", "path": "/Users/alice/Pictures/dusk.heic"])
    }

    func testAnImageWithoutAUsablePathIsTheBundledPhotoInsteadOfAFailedDecode() throws {
        for json in [#"{"kind":"image"}"#, #"{"kind":"image","path":""}"#, #"{"kind":"image","path":7}"#] {
            XCTAssertEqual(try JSONDecoder().decode(WallpaperChoice.self, from: Data(json.utf8)), .bundled, json)
        }
    }

    func testUnknownKindFallsBackToBundled() throws {
        let data = Data(#"{"kind":"video","url":"x"}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(WallpaperChoice.self, from: data), .bundled)
    }
}

final class WallpaperKindTests: XCTestCase {
    func testEveryChoiceHasItsKind() {
        XCTAssertEqual(WallpaperKind(.bundled), .photo)
        XCTAssertEqual(WallpaperKind(.unsplash(id: "aaa111")), .photo)
        XCTAssertEqual(WallpaperKind(.gradient(name: "ember")), .gradient)
        XCTAssertEqual(WallpaperKind(.networkMap(.large)), .networkMapLarge)
        XCTAssertEqual(WallpaperKind(.networkMap(.compact)), .networkMapCompact)
        XCTAssertEqual(WallpaperKind(.image(path: "/Users/alice/dusk.jpg")), .image)
    }

    func testThePickerListsPhotoGradientImageThenBothMaps() {
        XCTAssertEqual(WallpaperKind.allCases, [.photo, .gradient, .image, .networkMapLarge, .networkMapCompact])
    }

    func testImageComesBackToTheLastFilePicked() {
        let file = WallpaperChoice.image(path: "/Users/alice/dusk.jpg")
        XCTAssertEqual(
            WallpaperKind.image.choice(current: .networkMap(.large), lastPhoto: nil, lastGradient: nil, lastImage: file),
            file)
        XCTAssertEqual(WallpaperKind.image.choice(current: file, lastPhoto: nil, lastGradient: nil), file)
    }

    func testImageWithNoFilePickedYetLeavesTheChoiceAsItIs() {
        let current = WallpaperChoice.gradient(name: "ember")
        XCTAssertEqual(WallpaperKind.image.choice(current: current, lastPhoto: .bundled, lastGradient: nil), current)
        XCTAssertEqual(
            WallpaperKind.image.choice(current: current, lastPhoto: nil, lastGradient: nil, lastImage: .bundled),
            current)
    }

    func testAnImageIsNoPhoto() {
        let file = WallpaperChoice.image(path: "/Users/alice/dusk.jpg")
        XCTAssertEqual(WallpaperKind.photo.choice(current: .networkMap(.large), lastPhoto: file, lastGradient: nil), .bundled)
    }

    func testPickingTheKindAlreadyChosenKeepsTheChoice() {
        let current = WallpaperChoice.unsplash(id: "aaa111")
        XCTAssertEqual(WallpaperKind.photo.choice(current: current, lastPhoto: .bundled, lastGradient: nil), current)
    }

    func testPhotoAndGradientComeBackToTheLastOnePicked() {
        let map = WallpaperChoice.networkMap(.large)
        XCTAssertEqual(
            WallpaperKind.photo.choice(current: map, lastPhoto: .unsplash(id: "bbb222"), lastGradient: nil),
            .unsplash(id: "bbb222"))
        XCTAssertEqual(
            WallpaperKind.gradient.choice(current: map, lastPhoto: nil, lastGradient: .gradient(name: "peaks")),
            .gradient(name: "peaks"))
    }

    func testWithNothingPickedBeforePhotoIsTheBundledOneAndGradientTheFirst() {
        let map = WallpaperChoice.networkMap(.compact)
        XCTAssertEqual(WallpaperKind.photo.choice(current: map, lastPhoto: nil, lastGradient: nil), .bundled)
        XCTAssertEqual(
            WallpaperKind.gradient.choice(current: map, lastPhoto: nil, lastGradient: nil),
            .gradient(name: WallpaperKind.firstGradient))
    }

    func testARememberedChoiceOfTheWrongKindIsIgnored() {
        XCTAssertEqual(
            WallpaperKind.photo.choice(current: .gradient(name: "ember"), lastPhoto: .networkMap(.large), lastGradient: nil),
            .bundled)
    }

    func testEachMapKindPicksItsSize() {
        let photo = WallpaperChoice.bundled
        XCTAssertEqual(
            WallpaperKind.networkMapLarge.choice(current: photo, lastPhoto: nil, lastGradient: nil), .networkMap(.large))
        XCTAssertEqual(
            WallpaperKind.networkMapCompact.choice(current: .networkMap(.large), lastPhoto: nil, lastGradient: nil),
            .networkMap(.compact))
    }
}
