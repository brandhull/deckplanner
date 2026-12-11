import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Palette

struct Swatch: Identifiable {
    let id: String
    let name: String
    let hex: UInt32
    let darkText: Bool
    var color: Color { Color(hex: hex) }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

enum Palette {
    static let all: [Swatch] = [
        Swatch(id: "slate",  name: "Default", hex: 0x3A3A41, darkText: false),
        Swatch(id: "purple", name: "Purple",  hex: 0x7B4FD6, darkText: false),
        Swatch(id: "blue",   name: "Blue",    hex: 0x2F6FE4, darkText: false),
        Swatch(id: "sky",    name: "Sky",     hex: 0x35AEEA, darkText: false),
        Swatch(id: "teal",   name: "Teal",    hex: 0x1FAE9A, darkText: false),
        Swatch(id: "green",  name: "Green",   hex: 0x3DB561, darkText: false),
        Swatch(id: "yellow", name: "Yellow",  hex: 0xF2C233, darkText: true),
        Swatch(id: "orange", name: "Orange",  hex: 0xF08A2C, darkText: false),
        Swatch(id: "red",    name: "Red",     hex: 0xE5484D, darkText: false),
        Swatch(id: "pink",   name: "Pink",    hex: 0xE0559F, darkText: false),
        Swatch(id: "light",  name: "Light",   hex: 0xE6E6EA, darkText: true),
        Swatch(id: "black",  name: "Black",   hex: 0x0D0D0F, darkText: false),
    ]
    static func swatch(_ id: String) -> Swatch { all.first { $0.id == id } ?? all[0] }
}

// MARK: - Model

struct Tile: Codable, Equatable {
    var text = ""
    var color = "slate"
    var isFolder = false
    var folder: UUID? = nil
    var note = ""            // shown as a tooltip when hovering the tile

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? "slate"
        isFolder = try c.decodeIfPresent(Bool.self, forKey: .isFolder) ?? false
        folder = try c.decodeIfPresent(UUID.self, forKey: .folder)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
    }
}

struct Page: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var tiles = Array(repeating: Tile(), count: Store.cols * Store.rows)
    var cols = Array(repeating: "", count: Store.cols)
    var rows = Array(repeating: "", count: Store.rows)
}

struct Doc: Codable, Equatable {
    var pages: [Page]
    var order: [UUID]          // top-level pages, in order; folder pages are reached via their tile
    init() {
        let p = Page()
        pages = [p]
        order = [p.id]
    }
}

private struct LegacyPlan: Codable {
    var tiles: [Tile]
    var cols: [String]
    var rows: [String]
}

// MARK: - Store

final class Store: ObservableObject {
    static let cols = 8
    static let rows = 4

    @Published var doc: Doc { didSet { scheduleSave() } }
    @Published var path: [UUID]            // [top-level page, folder, subfolder, ...]
    @Published var selection = Set<Int>()
    @Published var editing: Int? = nil

    @Published var notice: String? = nil
    @Published var noteEditing: Int? = nil

    var anchor = 0
    var cursor = 0
    private var editOriginal = ""
    private var saveItem: DispatchWorkItem?

    private static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("DeckPlanner", isDirectory: true).appendingPathComponent("plan.json")
    }

    private static func valid(_ d: Doc) -> Bool {
        !d.pages.isEmpty && !d.order.isEmpty
            && d.pages.allSatisfy { $0.tiles.count == cols * rows && $0.cols.count == cols && $0.rows.count == rows }
            && d.order.allSatisfy { id in d.pages.contains { $0.id == id } }
    }

    init() {
        var d = Doc()
        if let data = try? Data(contentsOf: Store.fileURL) {
            if let loaded = try? JSONDecoder().decode(Doc.self, from: data), Store.valid(loaded) {
                d = loaded
            } else if let old = try? JSONDecoder().decode(LegacyPlan.self, from: data),
                      old.tiles.count == Store.cols * Store.rows, old.cols.count == Store.cols, old.rows.count == Store.rows {
                var p = Page()
                p.tiles = old.tiles; p.cols = old.cols; p.rows = old.rows
                d.pages = [p]; d.order = [p.id]
            }
        }
        doc = d
        path = [d.order[0]]
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.saveNow()
        }
    }

    private func scheduleSave() {
        saveItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    func saveNow() {
        saveItem?.cancel()
        let url = Store.fileURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(doc) { try? data.write(to: url, options: .atomic) }
    }

    // Undo / redo (snapshots of the whole layout set; folder contents come along)

    private var undoStack: [Doc] = []
    private var redoStack: [Doc] = []

    /// Call before changing anything the user would want to take back.
    func checkpoint() {
        undoStack.append(doc)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    func undo() {
        endEdit()
        while let prev = undoStack.popLast() {
            if prev == doc { continue }          // a checkpoint that changed nothing
            redoStack.append(doc)
            restore(prev)
            flash("Undid last change")
            return
        }
        flash("Nothing to undo")
    }

    func redo() {
        endEdit()
        while let next = redoStack.popLast() {
            if next == doc { continue }
            undoStack.append(doc)
            restore(next)
            flash("Redid change")
            return
        }
        flash("Nothing to redo")
    }

    private func restore(_ d: Doc) {
        doc = d
        noteEditing = nil
        var valid = path.prefix { id in d.pages.contains { $0.id == id } }
        if valid.first.map({ d.order.contains($0) }) != true { valid = [d.order[0]] }
        path = Array(valid)
    }

    // Save / open the whole set of layouts as a file

    private static let savedPathKey = "savedLayoutsPath"
    private var savedURL: URL? {
        get { UserDefaults.standard.string(forKey: Store.savedPathKey).map { URL(fileURLWithPath: $0) } }
        set { UserDefaults.standard.set(newValue?.path, forKey: Store.savedPathKey) }
    }

    private func flash(_ text: String) {
        notice = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if self?.notice == text { self?.notice = nil }
        }
    }

    private func encoded() -> Data? {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? enc.encode(doc)
    }

    /// ⌘S writes to the file last saved to; the first time (or Save As) asks where.
    func saveLayouts(askWhere: Bool) {
        endEdit()
        saveNow()
        var url = askWhere ? nil : savedURL
        if url == nil || !FileManager.default.fileExists(atPath: url!.deletingLastPathComponent().path) {
            let panel = NSSavePanel()
            panel.title = "Save All Layouts"
            panel.nameFieldStringValue = savedURL?.lastPathComponent ?? "Stream Deck Layouts.deckplanner"
            panel.allowedContentTypes = [UTType(filenameExtension: "deckplanner") ?? .json]
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let chosen = panel.url else { return }
            url = chosen
        }
        guard let url, let data = encoded() else { return }
        do {
            try data.write(to: url, options: .atomic)
            savedURL = url
            flash("Saved all layouts to \(url.lastPathComponent)")
        } catch {
            flash("Couldn't save: \(error.localizedDescription)")
        }
    }

    func openLayouts() {
        let panel = NSOpenPanel()
        panel.title = "Open Layouts"
        panel.allowedContentTypes = [UTType(filenameExtension: "deckplanner") ?? .json, .json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url),
              let loaded = try? JSONDecoder().decode(Doc.self, from: data), Store.valid(loaded) else {
            flash("That file isn't a DeckPlanner layout set")
            return
        }
        let alert = NSAlert()
        alert.messageText = "Replace what's in the app with \(url.lastPathComponent)?"
        alert.informativeText = "Your current layouts will be replaced. Use Save Layouts first if you want to keep them."
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        checkpoint()
        resetUI()
        doc = loaded
        path = [loaded.order[0]]
        savedURL = url
        flash("Opened \(url.lastPathComponent)")
    }

    // Current page

    private var pageIdx: Int { doc.pages.firstIndex { $0.id == path.last } ?? 0 }
    var page: Page {
        get { doc.pages[pageIdx] }
        set { doc.pages[pageIdx] = newValue }
    }
    var inFolder: Bool { path.count > 1 }
    var topIndex: Int { doc.order.firstIndex(of: path[0]) ?? 0 }

    var breadcrumb: String {
        path.enumerated().map { (n, id) in
            let name = doc.pages.first { $0.id == id }?.name ?? ""
            if !name.isEmpty { return name }
            return n == 0 ? "Page \(topIndex + 1)" : "Folder"
        }.joined(separator: "  ›  ")
    }

    private func resetUI() {
        endEdit()
        noteEditing = nil
        selection = []
        anchor = 0
        cursor = 0
    }

    // Pages

    func goToTop(_ i: Int) {
        guard doc.order.indices.contains(i) else { return }
        resetUI()
        path = [doc.order[i]]
    }
    func nextPage() { if !inFolder { goToTop(topIndex + 1) } }
    func prevPage() { if !inFolder { goToTop(topIndex - 1) } }

    func addPage() {
        guard !inFolder else { return }
        checkpoint()
        resetUI()
        let p = Page()
        doc.pages.append(p)
        doc.order.append(p.id)
        path = [p.id]
    }

    /// Deletes the page being viewed (and any folders inside it).
    /// A folder page reverts its tile to a normal tile; the only remaining page is reset to blank.
    func deleteCurrentPage() {
        checkpoint()
        let id = path[path.count - 1]
        if inFolder {
            removeTree(id)
            path.removeLast()
            resetUI()
            if let i = page.tiles.firstIndex(where: { $0.folder == id }) {
                page.tiles[i].isFolder = false
                page.tiles[i].folder = nil
                selection = [i]; anchor = i; cursor = i
            }
        } else if doc.order.count > 1 {
            let idx = topIndex
            removeTree(id)
            resetUI()
            path = [doc.order[min(idx, doc.order.count - 1)]]
        } else {
            let p = Page()
            removeTree(id)
            doc.pages.append(p)
            doc.order = [p.id]
            resetUI()
            path = [p.id]
        }
    }

    private func removeTree(_ id: UUID) {
        guard let p = doc.pages.first(where: { $0.id == id }) else { return }
        for t in p.tiles { if let f = t.folder { removeTree(f) } }
        doc.pages.removeAll { $0.id == id }
        doc.order.removeAll { $0 == id }
    }

    // Folders

    func toggleFolder() {
        checkpoint()
        let allFolders = selection.allSatisfy { page.tiles[$0].isFolder }
        for i in selection {
            page.tiles[i].isFolder = !allFolders
            if !allFolders && page.tiles[i].folder == nil { page.tiles[i].folder = UUID() }
        }
    }

    func openFolder(_ i: Int) {
        let t = page.tiles[i]
        guard t.isFolder, let fid = t.folder else { return }
        if !doc.pages.contains(where: { $0.id == fid }) {
            var p = Page()
            p.id = fid
            p.name = t.text
            doc.pages.append(p)
        }
        resetUI()
        path.append(fid)
    }

    func back() {
        guard inFolder else { return }
        let from = path.removeLast()
        resetUI()
        if let i = page.tiles.firstIndex(where: { $0.folder == from }) {
            selection = [i]; anchor = i; cursor = i
        }
    }

    // Copy / paste

    private struct Clip {
        var items: [(dr: Int, dc: Int, tile: Tile)]
        var pages: [UUID: Page]
        var signature: String
    }
    private var clip: Clip?

    private func collect(_ id: UUID, into snap: inout [UUID: Page]) {
        guard snap[id] == nil, let p = doc.pages.first(where: { $0.id == id }) else { return }
        snap[id] = p
        for t in p.tiles { if let f = t.folder { collect(f, into: &snap) } }
    }

    private func cloneTree(_ id: UUID, from snap: [UUID: Page]) -> UUID? {
        guard var p = snap[id] else { return nil }
        p.id = UUID()
        for i in p.tiles.indices {
            if let f = p.tiles[i].folder {
                p.tiles[i].folder = cloneTree(f, from: snap)
                if p.tiles[i].folder == nil { p.tiles[i].isFolder = false }
            }
        }
        doc.pages.append(p)
        return p.id
    }

    /// Remembers the selected tiles (with any folder contents) and returns plain text for the system clipboard.
    func copySelection() -> String? {
        guard !selection.isEmpty else { return nil }
        let r0 = selection.map { $0 / Store.cols }.min()!, r1 = selection.map { $0 / Store.cols }.max()!
        let c0 = selection.map { $0 % Store.cols }.min()!, c1 = selection.map { $0 % Store.cols }.max()!
        var items: [(dr: Int, dc: Int, tile: Tile)] = []
        var snap: [UUID: Page] = [:]
        for i in selection.sorted() {
            let t = page.tiles[i]
            items.append((i / Store.cols - r0, i % Store.cols - c0, t))
            if let f = t.folder { collect(f, into: &snap) }
        }
        var text = (r0...r1).map { r in
            (c0...c1).map { c in selection.contains(r * Store.cols + c) ? page.tiles[r * Store.cols + c].text : "" }
                .joined(separator: "\t")
        }.joined(separator: "\n")
        if text.isEmpty { text = " " }
        clip = Clip(items: items, pages: snap, signature: text)
        return text
    }

    func cutSelection() -> String? {
        guard let text = copySelection() else { return nil }
        checkpoint()
        for i in selection {
            if let f = page.tiles[i].folder { removeTree(f) }
            page.tiles[i] = Tile()
        }
        return text
    }

    func paste(pasteboardText: String?) {
        guard !selection.isEmpty else { return }
        checkpoint()
        if let c = clip, c.signature == pasteboardText {
            var targets: [(Int, Tile)] = []
            if c.items.count == 1 {
                for i in selection { targets.append((i, c.items[0].tile)) }
            } else {
                let r0 = selection.map { $0 / Store.cols }.min()!
                let c0 = selection.map { $0 % Store.cols }.min()!
                for it in c.items {
                    let r = r0 + it.dr, col = c0 + it.dc
                    if r < Store.rows && col < Store.cols { targets.append((r * Store.cols + col, it.tile)) }
                }
            }
            for (i, tile) in targets {
                if let old = page.tiles[i].folder { removeTree(old) }
                var t = tile
                if let f = tile.folder {
                    t.folder = cloneTree(f, from: c.pages)
                    if t.folder == nil { t.isFolder = false }
                }
                page.tiles[i] = t
            }
            selection = Set(targets.map { $0.0 })
        } else if let text = pasteboardText, !text.isEmpty {
            for i in selection { page.tiles[i].text = text }
        }
    }

    // Selection

    func rect(_ a: Int, _ b: Int) -> Set<Int> {
        let r0 = min(a / Store.cols, b / Store.cols), r1 = max(a / Store.cols, b / Store.cols)
        let c0 = min(a % Store.cols, b % Store.cols), c1 = max(a % Store.cols, b % Store.cols)
        var s = Set<Int>()
        for r in r0...r1 { for c in c0...c1 { s.insert(r * Store.cols + c) } }
        return s
    }

    func selectColumn(_ c: Int) {
        let s = Set((0..<Store.rows).map { $0 * Store.cols + c })
        select(s, anchor: c)
    }

    func selectRow(_ r: Int) {
        let s = Set((0..<Store.cols).map { r * Store.cols + $0 })
        select(s, anchor: r * Store.cols)
    }

    private func select(_ s: Set<Int>, anchor a: Int) {
        endEdit()
        if NSEvent.modifierFlags.contains(.command) {
            selection = s.isSubset(of: selection) ? selection.subtracting(s) : selection.union(s)
        } else {
            selection = s
        }
        anchor = a
        cursor = a
    }

    func selectAll() {
        endEdit()
        selection = Set(0..<(Store.cols * Store.rows))
    }

    func move(dr: Int, dc: Int, extend: Bool) {
        if selection.isEmpty {
            selection = [cursor]; anchor = cursor
            return
        }
        let r = min(Store.rows - 1, max(0, cursor / Store.cols + dr))
        let c = min(Store.cols - 1, max(0, cursor % Store.cols + dc))
        let n = r * Store.cols + c
        cursor = n
        if extend {
            selection = rect(anchor, n)
        } else {
            anchor = n
            selection = [n]
        }
    }

    // Editing

    func beginEdit(_ i: Int, replacingWith first: String? = nil) {
        endEdit()
        checkpoint()
        selection = [i]; anchor = i; cursor = i
        editOriginal = page.tiles[i].text
        if let first { page.tiles[i].text = first }
        editing = i
    }

    func endEdit(cancel: Bool = false) {
        guard let i = editing else { return }
        if cancel { page.tiles[i].text = editOriginal }
        editing = nil
    }

    func clearText() {
        checkpoint()
        for i in selection { page.tiles[i].text = "" }
    }

    func apply(color: String) {
        checkpoint()
        for i in selection { page.tiles[i].color = color }
    }

    func sharedColor() -> String? {
        let colors = Set(selection.map { page.tiles[$0].color })
        return colors.count == 1 ? colors.first : nil
    }
}

// MARK: - Views

private let gap: CGFloat = 10
private let rowLabelWidth: CGFloat = 124
private let headerHeight: CGFloat = 50

struct ContentView: View {
    @EnvironmentObject var store: Store
    @FocusState private var rootFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            NavBar(refocus: refocus)
            GeometryReader { geo in
                let availW = geo.size.width - 56 - rowLabelWidth - gap
                let availH = geo.size.height - 40 - headerHeight - gap
                let s = max(52, min(132, floor(min((availW - 7 * gap) / 8, (availH - 3 * gap) / 4))))
                VStack(alignment: .leading, spacing: gap) {
                    HStack(spacing: gap) {
                        Color.clear.frame(width: rowLabelWidth, height: 1)
                        ForEach(0..<Store.cols, id: \.self) { c in
                            ColumnHeader(index: c, width: s, refocus: refocus)
                        }
                    }
                    HStack(alignment: .top, spacing: gap) {
                        VStack(spacing: gap) {
                            ForEach(0..<Store.rows, id: \.self) { r in
                                RowHeader(index: r, height: s, refocus: refocus)
                            }
                        }
                        .frame(width: rowLabelWidth)
                        TileArea(size: s, refocus: refocus)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            PaletteBar(refocus: refocus)
        }
        .background {
            Color(nsColor: .windowBackgroundColor)
                .onTapGesture {
                    store.endEdit()
                    store.selection = []
                    refocus()
                }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($rootFocused)
        .onAppear { rootFocused = true }
        .onKeyPress(phases: [.down, .repeat]) { press in handleKey(press) }
        .onCommand(#selector(NSResponder.selectAll(_:))) { store.selectAll() }
        .onCopyCommand { provide(store.copySelection()) }
        .onCutCommand { provide(store.cutSelection()) }
        .onPasteCommand(of: [UTType.plainText]) { _ in
            store.paste(pasteboardText: NSPasteboard.general.string(forType: .string))
        }
    }

    private func refocus() { rootFocused = true }

    private func provide(_ text: String?) -> [NSItemProvider] {
        guard let text else { return [] }
        return [NSItemProvider(object: text as NSString)]
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        guard rootFocused, store.editing == nil else { return .ignored }
        // While any text box (row, column or page name, a tile, a note) is being typed in, those keys are its own.
        if NSApp.keyWindow?.firstResponder is NSText { return .ignored }
        let shift = press.modifiers.contains(.shift)

        if press.modifiers.contains(.command) {
            switch press.key {
            case .downArrow:
                if store.selection.count == 1, let i = store.selection.first { store.openFolder(i) }
                return .handled
            case .upArrow:    store.back(); return .handled
            case .leftArrow:  store.prevPage(); return .handled
            case .rightArrow: store.nextPage(); return .handled
            default: break
            }
        }

        switch press.key {
        case .upArrow:    store.move(dr: -1, dc: 0, extend: shift); return .handled
        case .downArrow:  store.move(dr: 1, dc: 0, extend: shift);  return .handled
        case .leftArrow:  store.move(dr: 0, dc: -1, extend: shift); return .handled
        case .rightArrow: store.move(dr: 0, dc: 1, extend: shift);  return .handled
        case .escape:     store.selection = []; return .handled
        case .return:
            if store.selection.count == 1, let i = store.selection.first { store.beginEdit(i); return .handled }
            return .ignored
        case .delete, .deleteForward:
            store.clearText(); return .handled
        default: break
        }

        if press.modifiers.contains(.command) {
            if press.characters == "a" { store.selectAll(); return .handled }
            return .ignored
        }
        if press.modifiers.contains(.control) { return .ignored }

        // Typing on a single selected tile starts editing it.
        if store.selection.count == 1, let i = store.selection.first,
           let u = press.characters.unicodeScalars.first,
           u.value >= 32, u.value != 127, !(0xF700...0xF8FF).contains(u.value) {
            store.beginEdit(i, replacingWith: press.characters)
            return .handled
        }
        return .ignored
    }
}

enum Appearance {
    static let key = "appearance"   // "system" | "light" | "dark"
    static func scheme(_ v: String) -> ColorScheme? { v == "light" ? .light : v == "dark" ? .dark : nil }
}

struct NavBar: View {
    let refocus: () -> Void
    @EnvironmentObject var store: Store
    @AppStorage(Appearance.key) private var appearance = "system"
    @Environment(\.colorScheme) private var scheme
    @State private var confirmDelete = false

    private func arrow(_ name: String, disabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button { action(); refocus() } label: {
            Image(systemName: name).font(.system(size: 13, weight: .semibold)).frame(width: 26, height: 26)
        }
        .buttonStyle(.borderless)
        .disabled(disabled)
    }

    var body: some View {
        let top = !store.inFolder
        HStack(spacing: 8) {
            // Left
            HStack(spacing: 8) {
                if !top {
                    Button { store.back(); refocus() } label: { Label("Back", systemImage: "chevron.left") }
                        .buttonStyle(.borderless)
                        .help("Back (⌘↑)")
                    Text(store.breadcrumb)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)

            // Center
            HStack(spacing: 6) {
                // Same size as the + button on the other side, so the page title sits dead centre.
                if top { Color.clear.frame(width: 26, height: 26) }
                if top { arrow("chevron.left", disabled: store.topIndex == 0) { store.prevPage() } }
                VStack(spacing: 1) {
                    TextField(top ? "Page \(store.topIndex + 1)" : "Folder",
                              text: Binding(get: { store.page.name }, set: { store.page.name = $0 }))
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 220)
                        .onSubmit(refocus)
                    if top {
                        Text("\(store.topIndex + 1) of \(store.doc.order.count)")
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                if top { arrow("chevron.right", disabled: store.topIndex >= store.doc.order.count - 1) { store.nextPage() } }
                if top {
                    arrow("plus", disabled: false) { store.addPage() }
                        .help("Add a page")
                }
            }

            // Right
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Button { confirmDelete = true } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 14))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.borderless)
                .help(top ? "Delete this page" : "Delete this folder page")
                Button {
                    appearance = scheme == .dark ? "light" : "dark"
                    refocus()
                } label: {
                    Image(systemName: scheme == .dark ? "sun.max" : "moon")
                        .font(.system(size: 14))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.borderless)
                .help(scheme == .dark ? "Switch to light mode" : "Switch to dark mode")
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 20)
        .frame(height: 52)
        .confirmationDialog(top ? (store.doc.order.count > 1 ? "Delete this page and every folder inside it?"
                                                              : "This is your only page. Clear it and every folder inside it?")
                                : "Delete this folder's page and anything nested in it? The folder tile becomes a normal tile.",
                            isPresented: $confirmDelete) {
            Button(top ? (store.doc.order.count > 1 ? "Delete Page" : "Clear Page") : "Delete Folder Page",
                   role: .destructive) { store.deleteCurrentPage() }
        }
    }
}

struct Badge: View {
    let text: String
    let active: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundStyle(active ? Color.white : Color.secondary)
            .frame(minWidth: 18, minHeight: 16)
            .background(Capsule().fill(active ? Color.accentColor : Color.primary.opacity(hover ? 0.14 : 0.07)))
            .contentShape(Capsule())
            .onHover { hover = $0 }
            .onTapGesture(perform: action)
            .help("Select all")
    }
}

struct ColumnHeader: View {
    let index: Int
    let width: CGFloat
    let refocus: () -> Void
    @EnvironmentObject var store: Store

    var body: some View {
        let active = (0..<Store.rows).allSatisfy { store.selection.contains($0 * Store.cols + index) }
        VStack(spacing: 4) {
            Badge(text: "\(index + 1)", active: active) { store.selectColumn(index); refocus() }
            TextField("Name", text: Binding(get: { store.page.cols[index] },
                                            set: { store.page.cols[index] = $0 }))
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .font(.system(size: 13, weight: .medium))
                .onSubmit(refocus)
        }
        .frame(width: width, height: headerHeight, alignment: .bottom)
    }
}

struct RowHeader: View {
    let index: Int
    let height: CGFloat
    let refocus: () -> Void
    @EnvironmentObject var store: Store

    var body: some View {
        let active = (0..<Store.cols).allSatisfy { store.selection.contains(index * Store.cols + $0) }
        HStack(spacing: 8) {
            TextField("Name", text: Binding(get: { store.page.rows[index] },
                                            set: { store.page.rows[index] = $0 }))
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 13, weight: .medium))
                .onSubmit(refocus)
            Badge(text: "\(index + 1)", active: active) { store.selectRow(index); refocus() }
        }
        .frame(width: rowLabelWidth, height: height)
    }
}

/// Centred, two-line tile editor. Return finishes; ⇧↩ or ⌥↩ adds the second line; Esc cancels.
struct TileEditor: NSViewRepresentable {
    @Binding var text: String
    let font: NSFont
    let color: NSColor
    let onCommit: () -> Void
    let onCancel: () -> Void

    final class CenteredTextView: NSTextView {
        override func layout() {
            super.layout()
            recenter()
        }
        func recenter() {
            guard let lm = layoutManager, let tc = textContainer else { return }
            lm.ensureLayout(for: tc)
            let h = lm.usedRect(for: tc).height
            let inset = max(0, (bounds.height - h) / 2)
            if abs(textContainerInset.height - inset) > 0.5 { textContainerInset = NSSize(width: 0, height: inset) }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TileEditor
        init(_ p: TileEditor) { parent = p }

        func textDidChange(_ n: Notification) {
            guard let tv = n.object as? CenteredTextView else { return }
            var t = tv.string
            let lines = t.components(separatedBy: "\n")
            if lines.count > 2 { t = lines.prefix(2).joined(separator: "\n"); tv.string = t }
            parent.text = t
            tv.recenter()
        }

        func textView(_ tv: NSTextView, doCommandBy sel: Selector) -> Bool {
            if sel == #selector(NSResponder.insertNewline(_:)) {
                let f = NSApp.currentEvent?.modifierFlags ?? []
                if f.contains(.shift) || f.contains(.option) {
                    if !tv.string.contains("\n") { tv.insertNewlineIgnoringFieldEditor(nil) }
                } else {
                    parent.onCommit()
                }
                return true
            }
            if sel == #selector(NSResponder.cancelOperation(_:)) { parent.onCancel(); return true }
            return false
        }

        func textDidEndEditing(_ n: Notification) { parent.onCommit() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> CenteredTextView {
        let tv = CenteredTextView()
        tv.delegate = context.coordinator
        tv.drawsBackground = false
        tv.isRichText = false
        tv.allowsUndo = true
        tv.alignment = .center
        tv.font = font
        tv.textColor = color
        tv.insertionPointColor = color
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.isHorizontallyResizable = false
        tv.isVerticallyResizable = false
        tv.string = text
        DispatchQueue.main.async {
            tv.window?.makeFirstResponder(tv)
            tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
            tv.recenter()
        }
        return tv
    }

    func updateNSView(_ tv: CenteredTextView, context: Context) {
        context.coordinator.parent = self
        if tv.string != text { tv.string = text }
        tv.font = font
        tv.textColor = color
        tv.alignment = .center
        tv.recenter()
    }
}

/// Popover for a tile's hover note.
struct NoteEditor: View {
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Note — shown when you hover this tile")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.system(size: 13))
                .focused($focused)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.07)))
                .frame(width: 280, height: 120)
        }
        .padding(14)
        .onAppear { focused = true }
    }
}

struct TileView: View {
    let index: Int
    let size: CGFloat
    let refocus: () -> Void
    @EnvironmentObject var store: Store
    var body: some View {
        let tile = store.page.tiles[index]
        let sw = Palette.swatch(tile.color)
        let radius = size * 0.14
        let fg: Color = sw.darkText ? Color.black.opacity(0.85) : Color.white
        let font = Font.system(size: max(11, size * 0.15), weight: .medium)

        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(sw.color)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)

            if tile.isFolder {
                Image(systemName: "folder.fill")
                    .font(.system(size: max(11, size * 0.14)))
                    .foregroundStyle(fg.opacity(0.65))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(size * 0.09)
            }

            if !tile.note.isEmpty {
                Image(systemName: "text.bubble.fill")
                    .font(.system(size: max(9, size * 0.11)))
                    .foregroundStyle(fg.opacity(0.55))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(size * 0.09)
            }

            if store.editing == index {
                TileEditor(text: Binding(get: { store.page.tiles[index].text },
                                         set: { store.page.tiles[index].text = $0 }),
                           font: NSFont.systemFont(ofSize: max(11, size * 0.15), weight: .medium),
                           color: NSColor(fg),
                           onCommit: { store.endEdit(); refocus() },
                           onCancel: { store.endEdit(cancel: true); refocus() })
                    .padding(8)
            } else {
                Text(tile.text)
                    .font(font)
                    .foregroundStyle(fg)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .padding(8)
            }
        }
        .frame(width: size, height: size)
        .overlay {
            if store.selection.contains(index) {
                RoundedRectangle(cornerRadius: radius + 4, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2.5)
                    .padding(-4)
            }
        }
        .help(tile.note)
        .contextMenu {
            Button(tile.note.isEmpty ? "Add Note…" : "Edit Note…") {
                store.endEdit()
                store.checkpoint()
                store.noteEditing = index
            }
            if !tile.note.isEmpty {
                Button("Remove Note", role: .destructive) {
                    store.checkpoint()
                    store.page.tiles[index].note = ""
                }
            }
        }
        .popover(isPresented: Binding(get: { store.noteEditing == index },
                                      set: { if !$0 && store.noteEditing == index { store.noteEditing = nil } }),
                 arrowEdge: .bottom) {
            NoteEditor(text: Binding(get: { store.page.tiles[index].note },
                                     set: { store.page.tiles[index].note = $0 }))
        }
    }
}

struct TileArea: View {
    let size: CGFloat
    let refocus: () -> Void
    @EnvironmentObject var store: Store

    private struct DragState {
        var anchor: Int
        var base: Set<Int>
        var start: Int
        var toggleOff: Bool
    }
    @State private var drag: DragState?
    @State private var lastClick: (index: Int, at: Date)?

    private func index(at p: CGPoint) -> Int {
        let c = min(Store.cols - 1, max(0, Int(floor(p.x / (size + gap)))))
        let r = min(Store.rows - 1, max(0, Int(floor(p.y / (size + gap)))))
        return r * Store.cols + c
    }

    var body: some View {
        VStack(spacing: gap) {
            ForEach(0..<Store.rows, id: \.self) { r in
                HStack(spacing: gap) {
                    ForEach(0..<Store.cols, id: \.self) { c in
                        TileView(index: r * Store.cols + c, size: size, refocus: refocus)
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged(changed)
                .onEnded(ended)
        )
    }

    private func changed(_ v: DragGesture.Value) {
        let start = index(at: v.startLocation)
        let cur = index(at: v.location)
        if drag == nil {
            if store.editing == start { return }          // let the text field handle it
            store.endEdit()
            let flags = NSEvent.modifierFlags
            let cmd = flags.contains(.command)
            let extend = flags.contains(.shift) && !store.selection.isEmpty
            let anchor = extend ? store.anchor : start
            if !extend { store.anchor = start }
            drag = DragState(anchor: anchor,
                             base: cmd ? store.selection : [],
                             start: start,
                             toggleOff: cmd && store.selection.contains(start))
            refocus()
        }
        guard let d = drag else { return }
        store.cursor = cur
        store.selection = d.base.union(store.rect(d.anchor, cur))
    }

    private func ended(_ v: DragGesture.Value) {
        defer { drag = nil }
        guard let d = drag else { return }
        let moved = hypot(v.translation.width, v.translation.height) > 4
        guard !moved else { return }
        if d.toggleOff {
            store.selection.remove(d.start)
            return
        }
        let now = Date()
        if let l = lastClick, l.index == d.start, now.timeIntervalSince(l.at) < NSEvent.doubleClickInterval {
            lastClick = nil
            if store.page.tiles[d.start].isFolder {
                store.openFolder(d.start)
            } else {
                store.beginEdit(d.start)
            }
        } else {
            lastClick = (d.start, now)
        }
    }
}

struct PaletteBar: View {
    let refocus: () -> Void
    @EnvironmentObject var store: Store

    var body: some View {
        let shared = store.sharedColor()
        let n = store.selection.count
        let allFolders = n > 0 && store.selection.allSatisfy { store.page.tiles[$0].isFolder }
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                if let notice = store.notice {
                    Label(notice, systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                        .lineLimit(1)
                } else {
                    Text(n == 0 ? "Click or drag to select tiles" : "\(n) selected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("⇧ range · ⌘ add · ↩ type · ⇧↩ 2nd line · ⌘S save")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
            .frame(width: 300, alignment: .leading)
            Spacer()
            HStack(spacing: 11) {
                ForEach(Palette.all) { sw in
                    Button {
                        store.apply(color: sw.id)
                        refocus()
                    } label: {
                        Circle()
                            .fill(sw.color)
                            .frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.22), lineWidth: 1))
                            .overlay {
                                if shared == sw.id {
                                    Circle().strokeBorder(Color.accentColor, lineWidth: 2.5).padding(-4)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .help(sw.name)
                }
            }
            .opacity(n == 0 ? 0.35 : 1)
            .disabled(n == 0)
            Spacer()
            Button {
                store.toggleFolder()
                refocus()
            } label: {
                Label("Folder", systemImage: allFolders ? "folder.fill" : "folder")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(allFolders ? Color.white : Color.primary)
                    .padding(.horizontal, 20)
                    .frame(height: 38)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(allFolders ? Color.accentColor : Color.primary.opacity(0.10)))
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .opacity(n == 0 ? 0.4 : 1)
            .disabled(n == 0)
            .help("Turn the selected tiles into folders (⌘↓ opens one)")
            .frame(width: 300, alignment: .trailing)
        }
        .padding(.horizontal, 24)
        .frame(height: 66)
        .overlay(alignment: .top) { Divider() }
    }
}

// MARK: - App

/// While a text box is being typed in, ⌘Z undoes its typing; otherwise it undoes the last tile change.
@MainActor
func forwardOrRun(_ selector: Selector, _ action: () -> Void) {
    if let tv = NSApp.keyWindow?.firstResponder as? NSTextView, let um = tv.undoManager, tv.isEditable {
        if selector == #selector(UndoManager.undo), um.canUndo { um.undo(); return }
        if selector == #selector(UndoManager.redo), um.canRedo { um.redo(); return }
    }
    action()
}

@main
struct DeckPlannerApp: App {
    @StateObject private var store = Store()
    @AppStorage(Appearance.key) private var appearance = "system"

    var body: some Scene {
        WindowGroup("DeckPlanner") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 900, minHeight: 560)
                .preferredColorScheme(Appearance.scheme(appearance))
        }
        .defaultSize(width: 1100, height: 660)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Layouts…") { store.openLayouts() }.keyboardShortcut("o")
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo") { forwardOrRun(#selector(UndoManager.undo)) { store.undo() } }
                    .keyboardShortcut("z")
                Button("Redo") { forwardOrRun(#selector(UndoManager.redo)) { store.redo() } }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save Layouts") { store.saveLayouts(askWhere: false) }.keyboardShortcut("s")
                Button("Save Layouts As…") { store.saveLayouts(askWhere: true) }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
            }
        }
    }
}
