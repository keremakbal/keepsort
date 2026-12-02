import XCTest
@testable import Keepsort
import KeepsortCore

/// Reads the String Catalog source and the Swift sources, so a missing translation fails the build.
final class LocalizationTests: XCTestCase {
    private let appDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Keepsort")

    private func catalog() throws -> [String: [String: Any]] {
        let data = try Data(contentsOf: appDir.appendingPathComponent("Localizable.xcstrings"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["sourceLanguage"] as? String, "en")
        return try XCTUnwrap(json["strings"] as? [String: [String: Any]])
    }

    private func value(_ unit: Any?) -> String? {
        ((unit as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String
    }

    /// Texts of one language entry: a plain value or the plural variations.
    private func texts(_ loc: Any?, key: String, lang: String) -> (plain: String?, plural: [String: String]) {
        guard let dict = loc as? [String: Any] else { return (nil, [:]) }
        if let v = value(dict) { return (v, [:]) }
        let variations = ((dict["variations"] as? [String: Any])?["plural"] as? [String: Any]) ?? [:]
        return (nil, variations.compactMapValues { value($0) })
    }

    private func placeholders(_ s: String) -> [String] {
        let re = try! NSRegularExpression(pattern: "%(?:(\\d+)\\$)?(lld|@|d)")
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            let pos = m.range(at: 1).location == NSNotFound ? "" : ns.substring(with: m.range(at: 1))
            return pos + ":" + (ns.substring(with: m.range(at: 2)) == "d" ? "lld" : ns.substring(with: m.range(at: 2)))
        }.sorted()
    }

    func testEveryKeyHasEnglishAndTurkishAndPluralsAreComplete() throws {
        let strings = try catalog()
        XCTAssertGreaterThan(strings.count, 200)
        for (key, entry) in strings.sorted(by: { $0.key < $1.key }) {
            let locs = try XCTUnwrap(entry["localizations"] as? [String: Any], key)
            let en = texts(locs["en"], key: key, lang: "en"), tr = texts(locs["tr"], key: key, lang: "tr")
            if let plain = en.plain {
                XCTAssertFalse(plain.isEmpty, "\(key): empty English")
                XCTAssertFalse((tr.plain ?? "").isEmpty, "\(key): missing Turkish value")
                XCTAssertEqual(placeholders(plain), placeholders(tr.plain ?? ""), "\(key): placeholders differ")
            } else {
                for cat in ["one", "other"] { XCTAssertFalse((en.plural[cat] ?? "").isEmpty, "\(key): English plural '\(cat)' missing") }
                XCTAssertFalse((tr.plural["other"] ?? "").isEmpty, "\(key): Turkish plural 'other' missing")
                for (_, v) in tr.plural { XCTAssertEqual(placeholders(v), placeholders(en.plural["other"] ?? ""), "\(key): placeholders differ") }
            }
        }
    }

    func testEveryKeyUsedInCodeExistsInTheCatalog() throws {
        let strings = try catalog()
        let files = try FileManager.default.contentsOfDirectory(at: appDir, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        let re = try NSRegularExpression(pattern: "\\bt\\(\"([A-Za-z0-9.]+)\"")
        var used = Set<String>()
        for f in files {
            let text = try String(contentsOf: f, encoding: .utf8)
            for m in re.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)) {
                used.insert((text as NSString).substring(with: m.range(at: 1)))
            }
        }
        XCTAssertGreaterThan(used.count, 100)
        for key in used where !key.hasSuffix(".") && key != "key" { XCTAssertNotNil(strings[key], "used in code but missing from the catalog: \(key)") }
        // Keys built from a prefix at run time.
        let dynamic: [String: [String]] = [
            "stage.": ["setup", "review", "apply", "verify"],
            "group.": ["attention", "documents", "media", "archives", "installers", "apps", "duplicates", "secrets", "other"],
            "filter.": ["all", "attention", "duplicates", "secrets", "changed", "problems"],
            "sort.": ["name", "size", "goesTo"],
            "rule.": ["credential", "duplicate", "folder", "extension", "other", "skipped"],
        ]
        for (prefix, names) in dynamic { for n in names { XCTAssertNotNil(strings[prefix + n], prefix + n) } }
    }

    func testTurkishFollowsTheGlossaryAnchors() {
        let tr = Strings(language: .tr), en = Strings(language: .en)
        XCTAssertEqual(tr.t("stage.apply"), "Uygula")
        XCTAssertEqual(tr.t("undo.confirm"), "Geri al")
        XCTAssertEqual(tr.t("verify.button"), "Doğrula")
        XCTAssertEqual(tr.t("setup.scan"), "Tara")
        XCTAssertEqual(tr.t("footer.never"), "keepsort hiçbir dosyayı silmez veya üzerine yazmaz.")
        XCTAssertEqual(en.t("footer.never"), "keepsort never deletes or overwrites.")
        XCTAssertFalse(tr.footer(.dryRun).localizedCaseInsensitiveContains("kuru"))
        XCTAssertTrue(tr.footer(.dryRun).hasPrefix("Henüz hiçbir şey taşınmadı."))
    }

    func testNumbersStaySingularInTurkishAndEnglishPluralsWork() {
        let tr = Strings(language: .tr), en = Strings(language: .en)
        XCTAssertEqual(tr.t("footer.moved", 1), "1 dosya taşındı.")
        XCTAssertEqual(tr.t("footer.moved", 3), "3 dosya taşındı.")
        XCTAssertEqual(en.t("footer.moved", 1), "Moved 1 item.")
        XCTAssertEqual(en.t("footer.moved", 3), "Moved 3 items.")
        XCTAssertEqual(en.t("blocked.rows", 1), "1 row has problems.")
        XCTAssertEqual(en.t("blocked.rows", 2), "2 rows have problems.")
    }

    func testTurkishAvoidsAddressedImperativeForms() throws {
        // Neutral tone: no "-in/-ın/-un/-ün" polite imperatives for the verbs that were used in drafts.
        let banned = ["seçin", "yazın", "girin", "tıklayın", "bırakın", "kontrol edin", "deneyin", " siz ", " sen "]
        for (key, entry) in try catalog() {
            let locs = entry["localizations"] as? [String: Any]
            let t = texts(locs?["tr"], key: key, lang: "tr")
            for v in ([t.plain].compactMap { $0 } + Array(t.plural.values)) {
                for b in banned { XCTAssertFalse(v.lowercased().contains(b), "\(key): \"\(v)\" contains \(b)") }
            }
        }
    }

    func testNoCoreEnglishReachesTheUserForKnownValues() {
        let tr = Strings(language: .tr)
        let text = tr.error(KeepsortError.crossVolume) + tr.problem(.sizeChanged) + tr.reason(.skipped(.symlink)) + tr.verifyIssue(.hashDiffers)
        for word in ["Source and destination", "changed since", "not followed", "differs from"] { XCTAssertFalse(text.contains(word), word) }
    }
}

@MainActor
final class SettingsTests: XCTestCase {
    func testLanguageAndAppearanceAreRememberedAndApplyAtOnce() {
        let suite = "keepsort-settings-\(UUID().uuidString)"
        let saved = Localizer.defaults
        Localizer.defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); Localizer.defaults = saved; NSApp?.appearance = nil }
        let first = Localizer()
        XCTAssertEqual(first.language, .system)
        XCTAssertEqual(first.appearance, .system)
        first.language = .tr
        XCTAssertEqual(first.strings.t("stage.apply"), "Uygula")
        first.language = .en
        XCTAssertEqual(first.strings.t("stage.apply"), "Apply")
        first.language = .tr
        first.appearance = .dark
        let second = Localizer()
        XCTAssertEqual(second.language, .tr)
        XCTAssertEqual(second.appearance, .dark)
        XCTAssertEqual(second.strings.t("stage.apply"), "Uygula")
    }
}
