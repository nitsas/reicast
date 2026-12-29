import Foundation
import XCTest
@testable import ReicastCore

final class ReicastCoreTests: XCTestCase {

    func testVersionMatchesVersionFile() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let versionFile = try String(contentsOf: repoRoot.appendingPathComponent("VERSION"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(ReicastVersion.current, versionFile)
    }

    // MARK: - Calculator Tests

    func testCalculatorArithmeticAndPrecedence() {
        XCTAssertEqual(CalculatorEngine.evaluate("2 + 3 * 4")?.numericValue, 14)
        XCTAssertEqual(CalculatorEngine.evaluate("(2 + 3) * 4")?.numericValue, 20)
        XCTAssertEqual(CalculatorEngine.evaluate("2^10")?.numericValue, 1024)
        XCTAssertEqual(CalculatorEngine.evaluate("2 ** 8")?.numericValue, 256)
        XCTAssertEqual(CalculatorEngine.evaluate("5!")?.numericValue, 120)
        XCTAssertEqual(CalculatorEngine.evaluate("2(3 + 4)")?.numericValue, 14)
        XCTAssertEqual(CalculatorEngine.evaluate("1,250 * 4")?.numericValue, 5000)
    }

    func testCalculatorFloatingPointCleanliness() {
        let res = CalculatorEngine.evaluate("0.1 + 0.2")
        XCTAssertNotNil(res)
        XCTAssertEqual(res?.rawAnswer, "0.3")
    }

    func testCalculatorPercentagesAndModulo() {
        XCTAssertEqual(CalculatorEngine.evaluate("15% of 240")?.numericValue, 36)
        XCTAssertEqual(CalculatorEngine.evaluate("200 + 15%")?.numericValue, 230)
        XCTAssertEqual(CalculatorEngine.evaluate("200 - 15%")?.numericValue, 170)
        XCTAssertEqual(CalculatorEngine.evaluate("15% * 240")?.numericValue, 36)
        XCTAssertEqual(CalculatorEngine.evaluate("17 % 5")?.numericValue, 2)
        XCTAssertEqual(CalculatorEngine.evaluate("17 mod 5")?.numericValue, 2)
    }

    func testCalculatorFunctionsAndBases() {
        XCTAssertEqual(CalculatorEngine.evaluate("sqrt(144) + abs(-6)")?.numericValue, 18)
        XCTAssertEqual(CalculatorEngine.evaluate("log(100) + log10(1000)")?.numericValue, 5)
        XCTAssertNil(CalculatorEngine.evaluate("log()"))
        XCTAssertEqual(CalculatorEngine.evaluate("max(12, 45, 9)")?.numericValue, 45)
        XCTAssertEqual(CalculatorEngine.evaluate("0xFF")?.numericValue, 255)
        XCTAssertEqual(CalculatorEngine.evaluate("0b1010 + 5")?.numericValue, 15)
    }

    func testCalculatorUnitConversions() {
        let temp = CalculatorEngine.evaluate("32 f in c")
        XCTAssertNotNil(temp)
        XCTAssertEqual(temp?.numericValue ?? -1, 0, accuracy: 1e-6)

        let data = CalculatorEngine.evaluate("2048 mib in gib")
        XCTAssertNotNil(data)
        XCTAssertEqual(data?.numericValue ?? -1, 2, accuracy: 1e-6)

        let dist = CalculatorEngine.evaluate("5 km to m")
        XCTAssertEqual(dist?.numericValue, 5000)
    }

    func testCalculatorRejectsPlainQueriesAndBareNumbers() {
        XCTAssertNil(CalculatorEngine.evaluate("c"))
        XCTAssertNil(CalculatorEngine.evaluate("e"))
        XCTAssertNil(CalculatorEngine.evaluate("pi"))
        XCTAssertNil(CalculatorEngine.evaluate("chrome"))
        XCTAssertNil(CalculatorEngine.evaluate("42"))
        XCTAssertNil(CalculatorEngine.evaluate("12 + "))
    }

    // MARK: - Search, Aliases & Learning Tests

    private func sampleCatalog() -> [CatalogItem] {
        [
            CatalogItem(id: "app:com.apple.calculator", title: "Calculator", subtitle: "/System/Applications", kind: .application),
            CatalogItem(id: "app:com.apple.iCal", title: "Calendar", subtitle: "/System/Applications", kind: .application),
            CatalogItem(id: "app:com.google.Chrome", title: "Google Chrome", subtitle: "/Applications", kind: .application),
            CatalogItem(id: "app:com.microsoft.VSCode", title: "Visual Studio Code", subtitle: "/Applications", kind: .application),
            CatalogItem(id: "app:com.apple.ActivityMonitor", title: "Activity Monitor", subtitle: "/System/Applications/Utilities", kind: .application),
            CatalogItem(id: "setting:com.apple.Displays-Settings.extension", title: "Displays", subtitle: "System Settings", kind: .systemSetting, keywords: ["monitor", "resolution"]),
            CatalogItem(id: "cmd:lock-screen", title: "Lock Screen", subtitle: "Immediately lock this Mac", kind: .systemCommand),
            CatalogItem(id: "cmd:sleep", title: "Sleep", subtitle: "Put this Mac to sleep", kind: .systemCommand)
        ]
    }

    private func makeTempStore() -> (UsageStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ReicastTests-\(UUID().uuidString)")
        return (UsageStore(storageDirectory: dir), dir)
    }

    func testSingleCharAvoidsInteriorNoiseAndLearnsImmediately() {
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let engine = SearchEngine(usageStore: store)
        let catalog = sampleCatalog()
        let now: TimeInterval = 1_700_000_000

        // Before learning: "c" matches Calculator, Calendar, and Google Chrome (word "Chrome"),
        // but NOT Activity Monitor (interior 'c' in "Activity").
        let initial = engine.search(query: "c", catalog: catalog, now: now)
        let initialIDs = initial.items.map(\.id)
        XCTAssertTrue(initialIDs.contains("app:com.apple.calculator"))
        XCTAssertTrue(initialIDs.contains("app:com.google.Chrome"))
        XCTAssertFalse(initialIDs.contains("app:com.apple.ActivityMonitor"))
        XCTAssertNotEqual(initial.items.first?.id, "app:com.google.Chrome")

        // User selects Google Chrome ONCE after typing "c"
        store.recordSelection(query: "c", itemID: "app:com.google.Chrome", now: now, persistImmediately: true)

        // Immediately, typing "c" ranks Google Chrome #1!
        let learned = engine.search(query: "c", catalog: catalog, now: now + 10)
        XCTAssertEqual(learned.items.first?.id, "app:com.google.Chrome")
        XCTAssertEqual(learned.items.first?.reason, .learned)

        // Reloading store from disk preserves the learned preference
        let reloadedStore = UsageStore(storageDirectory: dir)
        let reloadedEngine = SearchEngine(usageStore: reloadedStore)
        let afterReload = reloadedEngine.search(query: "c", catalog: catalog, now: now + 60)
        XCTAssertEqual(afterReload.items.first?.id, "app:com.google.Chrome")
    }

    func testCustomAliasAlwaysWinsOverFrecencyAndDefaults() {
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let engine = SearchEngine(usageStore: store)
        let catalog = sampleCatalog()
        let now: TimeInterval = 1_700_000_000

        // Even if Calendar was heavily used for "c" in the past...
        for i in 0..<5 {
            store.recordSelection(query: "c", itemID: "app:com.apple.iCal", now: now + Double(i))
        }
        XCTAssertEqual(engine.search(query: "c", catalog: catalog, now: now + 10).items.first?.id, "app:com.apple.iCal")

        // Setting custom alias "c" -> Google Chrome immediately promotes Google Chrome to #1!
        store.parseAndSetAliases("c, chr", for: "app:com.google.Chrome", persistImmediately: true)
        let aliased = engine.search(query: "c", catalog: catalog, now: now + 20)
        XCTAssertEqual(aliased.items.first?.id, "app:com.google.Chrome")
        XCTAssertEqual(aliased.items.first?.reason, .exactAlias("c"))

        // Reassigning "c" to Visual Studio Code transfers the alias cleanly
        store.parseAndSetAliases("c", for: "app:com.microsoft.VSCode", persistImmediately: true)
        XCTAssertEqual(store.aliases(for: "app:com.google.Chrome"), ["chr"])
        XCTAssertEqual(engine.search(query: "c", catalog: catalog, now: now + 30).items.first?.id, "app:com.microsoft.VSCode")
    }

    func testAcronymSettingsKeywordsAndSystemCommands() {
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let engine = SearchEngine(usageStore: store)
        let catalog = sampleCatalog()

        // Acronym matching: "vsc" -> Visual Studio Code, "gc" -> Google Chrome
        XCTAssertEqual(engine.search(query: "vsc", catalog: catalog).items.first?.id, "app:com.microsoft.VSCode")
        XCTAssertEqual(engine.search(query: "gc", catalog: catalog).items.first?.id, "app:com.google.Chrome")

        // System Settings by name and by keyword ("resolution" -> Displays)
        XCTAssertEqual(engine.search(query: "disp", catalog: catalog).items.first?.id, "setting:com.apple.Displays-Settings.extension")
        XCTAssertEqual(engine.search(query: "resolution", catalog: catalog).items.first?.id, "setting:com.apple.Displays-Settings.extension")

        // System commands ("lock" -> Lock Screen, "sleep" -> Sleep)
        XCTAssertEqual(engine.search(query: "lock", catalog: catalog).items.first?.id, "cmd:lock-screen")
        XCTAssertEqual(engine.search(query: "sleep", catalog: catalog).items.first?.id, "cmd:sleep")
    }
}
