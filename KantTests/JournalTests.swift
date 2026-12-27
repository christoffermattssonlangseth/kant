import XCTest
@testable import Kant

final class JournalTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!
    private var photoDir: URL!
    private var photos: PhotoStore!

    override func setUp() {
        suite = "JournalTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        photoDir = FileManager.default.temporaryDirectory.appending(path: suite, directoryHint: .isDirectory)
        photos = PhotoStore(directory: photoDir)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: photoDir)
    }

    private func makeStore() -> BatchStore { BatchStore(defaults: defaults, key: "batchStore", photos: photos) }

    private func seed(_ json: String) {
        defaults.set(Data(json.utf8), forKey: "batchStore")
    }

    private func day(_ n: Double) -> Date { Date(timeIntervalSinceReferenceDate: 800_000_000 + n * 86400) }

    private func image(_ w: CGFloat, _ h: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { ctx in
            UIColor.orange.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
    }

    private func fileCount() -> Int {
        ((try? FileManager.default.contentsOfDirectory(atPath: photoDir.path)) ?? []).count
    }

    // MARK: Migration

    func testMigratesTheOldLastBakeIntoTheFirstEntry() {
        seed(#"{"lastBake":{"settings":{"diameterCm":34,"count":4,"thickness":"Thin","glutenFree":false,"yeast":"Fresh"},"note":"Easy to stretch","date":800000000}}"#)
        let store = makeStore()
        XCTAssertEqual(store.journal.count, 1)
        let entry = store.journal[0]
        XCTAssertEqual(entry.date, day(0))
        XCTAssertEqual(entry.note, "Easy to stretch")
        XCTAssertEqual(entry.settings, DoughSettings(diameterCm: 34, count: 4, thickness: .thin))
        XCTAssertNil(entry.rating)
        XCTAssertEqual(entry.tags, [])
        XCTAssertNil(entry.photo)
        XCTAssertEqual(store.lastBake, entry)

        // The migration is written back once: same entry, same id, on the next launch.
        XCTAssertEqual(makeStore().journal, [entry])
    }

    func testDeletingTheMigratedEntryDoesNotBringItBack() {
        seed(#"{"lastBake":{"settings":{},"note":"x","date":800000000}}"#)
        let store = makeStore()
        store.delete(store.journal[0].id)
        XCTAssertTrue(makeStore().journal.isEmpty)
    }

    func testMigrationKeepsALiveBatch() {
        let old = BatchStore(defaults: defaults, key: "other", photos: photos)
        old.start(DoughSettings(diameterCm: 30), now: day(1))
        let batchJSON = String(data: try! JSONEncoder().encode(old.batch), encoding: .utf8)!
        seed(#"{"batch":\#(batchJSON),"lastBake":{"settings":{"diameterCm":34},"note":"","date":800000000}}"#)
        let store = makeStore()
        XCTAssertEqual(store.batch?.settings, old.batch?.settings)
        XCTAssertEqual(store.batch?.startedAt, old.batch?.startedAt)
        // The old bake is migrated, and the live batch gets its own "in progress" entry.
        XCTAssertEqual(store.journal.map(\.settings.diameterCm), [30, 34])
        XCTAssertEqual(store.journal.map(\.status), [.baking, .baked])
        XCTAssertEqual(store.batch?.entryID, store.journal[0].id)
    }

    // MARK: Tolerant decoding

    func testDecodingSkipsBrokenEntriesAndFillsInMissingFields() {
        seed(#"""
        {"journal":[
          {"date":800000000},
          "not an entry",
          {"id":"3F2504E0-4F89-11D3-9A0C-0305E82C3301","date":800086400,"settings":{"diameterCm":30},
           "rating":9,"note":"Line one\nLine two","tags":["Pale","Something new"],"photo":"a.jpg","futureField":true},
          {"note":"no date"},
          {"date":800172800,"rating":"five","tags":"oops","settings":"broken"}
        ]}
        """#)
        let store = makeStore()
        XCTAssertEqual(store.journal.map(\.date), [day(2), day(1), day(0)], "newest first, broken ones dropped")

        let full = store.journal[1]
        XCTAssertEqual(full.id, UUID(uuidString: "3F2504E0-4F89-11D3-9A0C-0305E82C3301"))
        XCTAssertEqual(full.settings.diameterCm, 30)
        XCTAssertNil(full.rating, "out-of-range rating is dropped")
        XCTAssertEqual(full.tags, ["Pale", "Something new"], "unknown tags are kept")
        XCTAssertEqual(full.photo, "a.jpg")
        XCTAssertEqual(full.noteFirstLine, "Line one")

        let sloppy = store.journal[0]
        XCTAssertNil(sloppy.rating)
        XCTAssertEqual(sloppy.tags, [])
        XCTAssertEqual(sloppy.settings, DoughSettings())

        let bare = store.journal[2]
        XCTAssertEqual(bare.note, "")
        XCTAssertNil(bare.noteFirstLine)
    }

    func testABrokenBatchDoesNotLoseTheJournal() {
        seed(#"{"batch":{"settings":"nope"},"journal":[{"date":800000000,"rating":4}]}"#)
        let store = makeStore()
        XCTAssertNil(store.batch)
        XCTAssertEqual(store.journal.map(\.rating), [4])
    }

    func testGarbageStoreStartsEmpty() {
        seed("not json")
        let store = makeStore()
        XCTAssertNil(store.batch)
        XCTAssertTrue(store.journal.isEmpty)
        XCTAssertNil(store.lastBake)
    }

    // MARK: Add, edit, delete

    func testEndingABatchWithAReviewAddsAnEntry() {
        let store = makeStore()
        store.start(DoughSettings(diameterCm: 36, oven: .pizza), now: day(0))
        var draft = BakeDraft()
        draft.rating = 5
        draft.toggle("Great rise")
        draft.toggle("Pale")
        draft.toggle("Pale")
        draft.note = "  Best so far\n"
        draft.newImage = image(400, 300)

        let entry = store.end(draft: draft, now: day(3))
        XCTAssertNil(store.batch)
        XCTAssertEqual(store.journal, [entry].compactMap { $0 })
        XCTAssertEqual(entry?.rating, 5)
        XCTAssertEqual(entry?.tags, ["Great rise"])
        XCTAssertEqual(entry?.note, "Best so far")
        XCTAssertEqual(entry?.settings.oven, .pizza)
        XCTAssertEqual(entry?.summary, "6 × 36 cm regular")
        XCTAssertEqual(entry?.ratingWord, "Perfect")
        XCTAssertNotNil(entry?.photo.flatMap { photos.image($0) })

        XCTAssertEqual(makeStore().journal, store.journal)
    }

    func testStoppingABatchKeepsItsRecipeAsNotBaked() {
        let store = makeStore()
        store.start(DoughSettings(diameterCm: 30), now: day(0))
        let stopped = store.end(draft: nil, now: day(1))
        XCTAssertNil(store.batch)
        XCTAssertEqual(store.journal, [stopped].compactMap { $0 })
        XCTAssertEqual(stopped?.status, .notBaked)
        XCTAssertEqual(stopped?.settings.diameterCm, 30)
        XCTAssertNil(store.lastBake?.rating)
        XCTAssertEqual(fileCount(), 0)
        // Nothing to end: nothing happens.
        XCTAssertNil(store.end(draft: BakeDraft(), now: day(2)))
        XCTAssertEqual(store.journal.count, 1)
        // A stopped batch can be deleted from the journal.
        store.delete(stopped!.id)
        XCTAssertTrue(store.journal.isEmpty)
    }

    func testJournalIsNewestFirst() {
        let store = makeStore()
        store.add(BakeEntry(date: day(1), settings: DoughSettings(), note: "b"))
        store.add(BakeEntry(date: day(3), settings: DoughSettings(), note: "c"))
        store.add(BakeEntry(date: day(0), settings: DoughSettings(), note: "a"))
        XCTAssertEqual(store.journal.map(\.note), ["c", "b", "a"])
        XCTAssertEqual(store.lastBake?.note, "c")
        XCTAssertEqual(makeStore().journal.map(\.note), ["c", "b", "a"])
    }

    func testEditingAnEntry() {
        let store = makeStore()
        let first = photos.save(image(100, 100))!
        let entry = BakeEntry(date: day(0), settings: DoughSettings(diameterCm: 30), rating: 2, note: "meh", photo: first)
        store.add(entry)
        store.add(BakeEntry(date: day(1), settings: DoughSettings()))

        // Rating, tags and note change; the photo is replaced and the old file removed.
        var draft = BakeDraft(entry)
        XCTAssertEqual(draft.photo, first)
        draft.rating = 4
        draft.tags = ["Burnt bottom"]
        draft.note = "Better than I thought "
        draft.newImage = image(200, 100)
        store.update(entry.id, with: draft)

        let edited = store.entry(entry.id)!
        XCTAssertEqual(edited.rating, 4)
        XCTAssertEqual(edited.tags, ["Burnt bottom"])
        XCTAssertEqual(edited.note, "Better than I thought")
        XCTAssertEqual(edited.date, day(0))
        XCTAssertEqual(edited.settings.diameterCm, 30)
        XCTAssertNotEqual(edited.photo, first)
        XCTAssertNil(photos.image(first))
        XCTAssertNotNil(edited.photo.flatMap { photos.image($0) })
        XCTAssertEqual(store.journal.count, 2)
        XCTAssertEqual(makeStore().entry(entry.id), edited)

        // Removing the photo in the form deletes the file too.
        var cleared = BakeDraft(edited)
        cleared.photo = nil
        cleared.rating = nil
        store.update(entry.id, with: cleared)
        XCTAssertNil(store.entry(entry.id)?.photo)
        XCTAssertNil(store.entry(entry.id)?.rating)
        XCTAssertEqual(fileCount(), 0)

        // Unknown ids are ignored.
        store.update(UUID(), with: draft)
        XCTAssertEqual(store.journal.count, 2)
        XCTAssertEqual(fileCount(), 0)
    }

    func testDeletingAnEntryRemovesItsPhoto() {
        let store = makeStore()
        let name = photos.save(image(100, 100))!
        let entry = BakeEntry(date: day(0), settings: DoughSettings(), photo: name)
        let other = BakeEntry(date: day(1), settings: DoughSettings())
        store.add(entry)
        store.add(other)
        XCTAssertEqual(fileCount(), 1)

        store.delete(entry.id)
        XCTAssertEqual(store.journal, [other])
        XCTAssertEqual(fileCount(), 0)
        XCTAssertNil(store.entry(entry.id))
        store.delete(entry.id) // already gone
        XCTAssertEqual(makeStore().journal, [other])
    }

    func testRatingIsKeptInRange() {
        XCTAssertNil(BakeEntry(date: day(0), settings: DoughSettings(), rating: 0).rating)
        XCTAssertNil(BakeEntry(date: day(0), settings: DoughSettings(), rating: 6).rating)
        XCTAssertEqual(BakeEntry(date: day(0), settings: DoughSettings(), rating: 1).rating, 1)
        XCTAssertEqual(BakeEntry.ratingWords.count, BakeEntry.ratingRange.count)
        var gf = DoughSettings(diameterCm: 28, count: 2); gf.glutenFree = true
        XCTAssertEqual(gf.bakeSummary, "2 × 28 cm gluten-free")
    }

    // MARK: Photos

    func testPhotosAreDownscaledToFilesNotUserDefaults() throws {
        XCTAssertEqual(PhotoStore.scaledSize(for: CGSize(width: 4000, height: 3000)), CGSize(width: 1600, height: 1200))
        XCTAssertEqual(PhotoStore.scaledSize(for: CGSize(width: 3000, height: 4000)), CGSize(width: 1200, height: 1600))
        XCTAssertEqual(PhotoStore.scaledSize(for: CGSize(width: 800, height: 600)), CGSize(width: 800, height: 600))

        let store = makeStore()
        store.start(DoughSettings(), now: day(0))
        var draft = BakeDraft()
        draft.newImage = image(3200, 2400)
        let name = try XCTUnwrap(store.end(draft: draft, now: day(1))?.photo)

        let saved = try XCTUnwrap(photos.image(name))
        XCTAssertEqual(saved.size.width * saved.scale, 1600)
        XCTAssertEqual(saved.size.height * saved.scale, 1200)
        XCTAssertTrue(name.hasSuffix(".jpg"))
        XCTAssertEqual(photos.url(for: name).deletingLastPathComponent().lastPathComponent, suite)
        let thumb = try XCTUnwrap(photos.thumbnail(name, maxSide: 200))
        XCTAssertLessThanOrEqual(max(thumb.size.width, thumb.size.height), 200)

        // Only the file name is in UserDefaults.
        let stored = try XCTUnwrap(defaults.data(forKey: "batchStore"))
        XCTAssertLessThan(stored.count, 2000)
    }
}
