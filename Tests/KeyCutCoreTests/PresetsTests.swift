import Foundation
import Testing
@testable import KeyCutCore

@Suite("Presets")
struct PresetsTests {
    private let rows = BuiltinCatalog.all
    private var copy: BuiltinShortcut { rows.first { $0.title == "Copy" }! }
    private var paste: BuiltinShortcut { rows.first { $0.title == "Paste" }! }
    private var newFolder: BuiltinShortcut { rows.first { $0.title == "New Folder" }! }

    @Test("15. visibility: category shown, item hidden inside it, item shown alone, Show All, Hide All; sets stay clean")
    func visibility() {
        var p = Preset(id: "x", name: "X")
        #expect(!p.isShown(copy))
        p.setShown(category: BuiltinCatalog.general, true, rows: rows)
        #expect(p.isShown(copy) && p.isShown(paste))
        p.setShown(copy, false)
        #expect(!p.isShown(copy) && p.isShown(paste) && p.hiddenItems == [copy.id])
        p.setShown(newFolder, true)
        #expect(p.isShown(newFolder) && p.shownItems == [newFolder.id])
        p.setShown(copy, true)
        #expect(p.isShown(copy) && p.hiddenItems.isEmpty && p.shownItems == [newFolder.id])
        p.setShown(category: BuiltinCatalog.general, false, rows: rows)
        #expect(!p.isShown(copy) && p.shownItems.isDisjoint(with: p.hiddenItems))
        p.setAllShown(true, categories: BuiltinCatalog.categories.map(\.id))
        #expect(rows.allSatisfy(p.isShown) && p.shownItems.isEmpty && p.hiddenItems.isEmpty)
        p.setAllShown(false, categories: BuiltinCatalog.categories.map(\.id))
        #expect(!rows.contains(where: p.isShown))
    }

    @Test("19. presets file: missing → Default and three built-in; unknown active → Default; unknown ids kept")
    func file() throws {
        let empty = try JSONDecoder().decode(PresetState.self, from: Data("{}".utf8))
        #expect(empty.activePreset.id == Preset.defaultID)
        #expect(empty.all.map(\.id) == [Preset.defaultID, Preset.newToMacID, Preset.onlyMineID])
        let json = #"{"active":"gone","presets":[{"id":"u1","name":"Coding","shownCategories":["xcode","futureCategory"],"shownItems":["999-8-any"]}]}"#
        let s = try JSONDecoder().decode(PresetState.self, from: Data(json.utf8))
        #expect(s.activePreset.id == Preset.defaultID)
        let coding = try #require(s.all.first { $0.id == "u1" })
        #expect(coding.shownCategories.contains("futureCategory") && coding.shownItems == ["999-8-any"])
        #expect(coding.searchHidden && !coding.pcKeys)
        let again = try JSONDecoder().decode(PresetState.self, from: JSONEncoder().encode(s))
        #expect(again == s, "unknown ids stay in the file")
    }

    @Test("19. an edited built-in preset is stored, Reset removes it; built-ins can't be deleted or renamed away")
    func editReset() {
        var s = PresetState()
        var d = s.activePreset
        d.setShown(copy, true)
        s.update(d)
        #expect(s.isEdited(Preset.defaultID) && s.activePreset.isShown(copy))
        s.reset(Preset.defaultID)
        #expect(!s.isEdited(Preset.defaultID) && !s.activePreset.isShown(copy))
        s.delete(Preset.newToMacID)
        #expect(s.all.count == 3)
        let made = s.duplicate(Preset.newToMacID, name: "Coding", newID: "u2")
        #expect(made?.shownCategories.contains(BuiltinCatalog.general) == true && s.active == "u2")
        s.delete("u2")
        #expect(s.active == Preset.defaultID && s.all.count == 3)
        // an edit back to the code form stops being stored
        var back = s.activePreset
        back.setShown(copy, true); s.update(back)
        back.setShown(copy, false); s.update(back)
        #expect(!s.isEdited(Preset.defaultID))
    }

    @Test("built-in presets: Default shows nothing; New to Mac shows the basics with PC keys; Only Mine never searches hidden")
    func builtIns() {
        let byID = Dictionary(uniqueKeysWithValues: Preset.builtIn.map { ($0.id, $0) })
        #expect(!rows.contains(where: byID[Preset.defaultID]!.isShown))
        #expect(byID[Preset.newToMacID]!.isShown(copy) && byID[Preset.newToMacID]!.pcKeys)
        #expect(!byID[Preset.newToMacID]!.isShown(rows.first { $0.category == BuiltinCatalog.edit }!))
        #expect(!byID[Preset.onlyMineID]!.searchHidden)
    }
}
