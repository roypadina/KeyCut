// KeyCut demo: the app's REAL views over made-up data. The quick list (QuickPanel + PanelState), Find a Free Shortcut
// (FreeShortcutView in ToolWindows.make) and the name popup (NameHUD.make) are compiled from Sources/KeyCutApp unchanged,
// with AppController, Registry and the conflict engine; the data is the screenshot tests' own Fixture
// (Tests/KeyCutScreenshotTests/Fixtures.swift: Apple apps only, invented notes, fake other-app sources). This file only
// draws them into bitmaps and composes the scenes. Nothing is shown on screen, no key is watched (startsServices: false:
// no event tap, no hot key), no file is read or written (store: nil), the installed app is never launched.
import AppKit
import SwiftUI
import KeyCutCore
@testable import KeyCutApp

private let W = Demo.size.width, H = Demo.size.height

// MARK: - bitmaps of the app's own windows and panels, dark, at the kit's pixel scale

@MainActor private func settle(_ view: NSView) {
    for _ in 0..<4 {
        view.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date(timeIntervalSinceReferenceDate: CFAbsoluteTimeGetCurrent() + 0.15))
    }
}

@MainActor private func snapshot(_ view: NSView) -> CGImage {
    let size = view.bounds.size
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int((size.width * Demo.scale).rounded()),
                               pixelsHigh: Int((size.height * Demo.scale).rounded()), bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    view.cacheDisplay(in: view.bounds, to: rep)
    return rep.cgImage!
}

/// The quick list as QuickPanel draws it (ScreenshotRenderTests.renderPanel): prepare, set the state, capture its content.
@MainActor private func quickList(_ c: AppController, currentApp: String? = "com.apple.Safari",
                                  _ setup: (PanelState) -> Void = { _ in }) -> CGImage {
    let panel = QuickPanel(controller: c)
    panel.prepare(currentApp: currentApp)
    setup(panel.state)
    panel.appearance = NSAppearance(named: .darkAqua)
    let view = panel.contentView!
    settle(view)
    return snapshot(view)
}

@MainActor private func hud(_ k: KeptShortcut) -> CGImage {
    let p = NameHUD.make(k)
    p.appearance = NSAppearance(named: .darkAqua)
    settle(p.contentView!)
    return snapshot(p.contentView!)
}

private func context(_ w: Int, _ h: Int) -> CGContext {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    return c
}

private func scaled(_ img: CGImage, by k: CGFloat) -> CGImage {
    let c = context(Int((CGFloat(img.width) * k).rounded()), Int((CGFloat(img.height) * k).rounded()))
    c.draw(img, in: CGRect(x: 0, y: 0, width: c.width, height: c.height))
    return c.makeImage()!
}

private func ptSize(_ img: CGImage) -> CGSize { CGSize(width: CGFloat(img.width) / Demo.scale, height: CGFloat(img.height) / Demo.scale) }

// MARK: - status item: StatusController.icon (Assets/icons/menubar@2x.png) and badgedIcon (a dot cut into the top-right corner)

private func glyphSlot(_ width: CGFloat) -> String {  // reserves the glyph's width in the kit's status item; the glyph is drawn over it
    var s = ""
    while (s as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width < width { s += " " }
    return s
}

private func glyph(badged: Bool) -> CGImage {  // tinted like a menu bar template image
    let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["KEYCUT_ASSETS"]! + "/menubar@2x.png")
    let img = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil)!
    let ctx = context(img.width, img.height)
    let r = CGRect(x: 0, y: 0, width: img.width, height: img.height)
    ctx.draw(img, in: r)
    if badged {  // StatusController.badgedIcon: d = 42 % of the width, a 1.5 pt clear ring, then the dot (y-up: top = maxY)
        let d = r.width * 0.42, ring = 1.5 * CGFloat(img.width) / 18
        let dot = CGRect(x: r.maxX - d, y: r.maxY - d, width: d, height: d)
        ctx.setBlendMode(.clear); ctx.fillEllipse(in: dot.insetBy(dx: -ring, dy: -ring))
        ctx.setBlendMode(.normal); ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fillEllipse(in: dot)
    }
    ctx.setBlendMode(.sourceIn); ctx.setFillColor(CGColor(gray: 1, alpha: 0.95)); ctx.fill(r)
    return ctx.makeImage()!
}
private let plainGlyph = glyph(badged: false), dotGlyph = glyph(badged: true)
private let glyphSize: CGFloat = 18  // menubar.png is 18x18 pt
private let safariMenus = ["File", "Edit", "View", "History", "Bookmarks", "Window", "Help"]

@MainActor private func drawBar(_ c: Canvas, dot: Bool, active: Bool = false) -> CGRect {
    let f = c.menuBar(app: StatusItem(text: glyphSlot(glyphSize)), appActive: active, appName: "Safari", menus: safariMenus)
    c.draw(dot ? dotGlyph : plainGlyph, in: CGRect(x: f.midX - glyphSize / 2, y: (Demo.barHeight - glyphSize) / 2, width: glyphSize, height: glyphSize))
    return f
}

// MARK: - scenes

@MainActor func keyCutScenes() -> [Scene] {
    // Safari is in front; ⌥⌘L was pressed there twice and waits in Review. Fixture.kept: five made-up shortcuts.
    let safari = Fixture.safari
    let pressed = PendingShortcut(combo: KeyCombo(keyCode: 37, modifiers: [.option, .command]), app: safari,
                                  firstSeen: Date().addingTimeInterval(-300), lastSeen: Date().addingTimeInterval(-20), count: 2)
    let waiting = Fixture.controller(kept: Fixture.kept, pending: [pressed])
    let folded = quickList(waiting)  // Review folded into one row (PanelState.reviewExpanded starts false)
    let open = quickList(waiting) { s in s.reviewExpanded = true; s.selection = .pending(pressed.id) }
    let note = "Show the downloads"
    let form = quickList(waiting) { s in  // Remember… opens the inline editor under its row (PanelState.editingID)
        s.reviewExpanded = true
        s.selection = .pending(pressed.id)
        s.editingID = pressed.id
        s.draftNote = note
        s.draftScope = .app(safari)  // Registry.defaultScope: the app it was pressed in, nothing else owns ⌥⌘L globally
    }
    let kept = Fixture.controller(kept: Fixture.kept, pending: [pressed])
    kept.remember(pressed.id, note: note, scope: .app(safari))  // what Return in the editor does
    let after = quickList(kept)
    let search = quickList(kept) { $0.search = "hyper+c" }

    // Find a Free Shortcut for Hyper, Global, Hyper+C selected (ScreenshotRenderTests.test_renderFinder).
    let finderWindow = ToolWindows.make("Find a Free Shortcut", FreeShortcutView(controller: kept, selected: 8),
                                        min: NSSize(width: 640, height: 400))
    let finder = captureWindow(controller: finderWindow.contentViewController!, title: "Find a Free Shortcut",
                               styleMask: [.titled, .closable])!  // ToolWindows.make: titled + closable, active chrome
    // The name popup for the kept Hyper+C (NameHUD: low on the screen, centred on the pointer's screen).
    let popup = hud(Fixture.kept[0])

    // The quick list is taller than the canvas allows under the caption pill: draw it at k.
    let k: CGFloat = 0.82
    let (pFolded, pOpen, pForm, pAfter, pSearch) = (scaled(folded, by: k), scaled(open, by: k), scaled(form, by: k),
                                                    scaled(after, by: k), scaled(search, by: k))
    let item = Canvas(background: nil).menuBar(app: StatusItem(text: glyphSlot(glyphSize)), appName: "Safari", menus: safariMenus)
    func origin(_ img: CGImage) -> CGPoint {  // QuickPanel.present(below:): centred under the icon, kept on screen
        CGPoint(x: min(item.midX - ptSize(img).width / 2, W - ptSize(img).width - 8), y: Demo.barHeight + 6)
    }
    let o = origin(pFolded)
    func inPanel(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * k, y: o.y + y * k) }
    // Points in the unscaled panel (measured on the captures; see storyboard.md).
    let reviewRow = inPanel(62, 64), rememberButton = inPanel(240, 97), saveSpot = inPanel(469, 201)
    let itemCenter = CGPoint(x: item.midX, y: Demo.barHeight / 2)
    let radius: CGFloat = 14 * k
    let fScaled = scaled(finder, by: 0.80)
    let finderOrigin = CGPoint(x: (W - ptSize(fScaled).width) / 2, y: Demo.barHeight + 30)
    let popupOrigin = CGPoint(x: (W - ptSize(popup).width) / 2, y: H * 0.62)

    // 1. a ⌘/⌃ shortcut KeyCut doesn't know yet: the status icon gets its dot
    let seen = 0.6
    let s1 = Scene(name: "dot", duration: 1.6, caption: "A dot means KeyCut saw a new shortcut") { t in
        let c = Canvas()
        _ = drawBar(c, dot: t >= seen)
        return c.image
    }

    // 2. a click on the icon opens the quick list: Review folded into one row, then the list, most used first
    let open2 = 0.7
    let path2 = CursorPath(start: CGPoint(x: W * 0.55, y: H * 0.45),
                           moves: [.init(t0: 0.05, t1: 0.6, to: itemCenter), .init(t0: 1.6, t1: 2.25, to: reviewRow)], clicks: [open2])
    let s2 = Scene(name: "quick list", duration: 2.4, caption: "Your shortcuts, most used first") { t in
        let c = Canvas()
        let opened = t >= open2
        _ = drawBar(c, dot: true, active: opened)
        if opened { c.panel(pFolded, at: o, radius: radius, alpha: CGFloat(ramp(t, open2, open2 + 0.12))) }
        let click = path2.click(t)
        c.cursor(at: path2.position(t), alpha: CGFloat(ramp(t, 0, 0.15)), press: click.press, pulse: click.pulse)
        return c.image
    }

    // 3. Review opens (⌥⌘L in Safari, Remember… / Dismiss / Ignore Forever); Remember… opens the inline form, ready to save
    let expand3 = 0.2, form3 = 1.1
    let path3 = CursorPath(start: reviewRow, moves: [.init(t0: 0.45, t1: 0.95, to: rememberButton), .init(t0: 1.5, t1: 2.1, to: saveSpot)],
                           clicks: [expand3, form3])
    let s3 = Scene(name: "remember", duration: 2.2, caption: "Remember it in a few words, or ignore it") { t in
        let c = Canvas()
        _ = drawBar(c, dot: true, active: true)
        let img = t >= form3 ? pForm : t >= expand3 ? pOpen : pFolded
        c.panel(img, at: origin(img), radius: radius)
        let click = path3.click(t)
        c.cursor(at: path3.position(t), press: click.press, pulse: click.pulse)
        return c.image
    }

    // 3b. the click on Remember keeps it: the row moves into the list under Safari and the dot goes. The save lands as the
    // previous caption finishes fading out (0.12 s), so "Remember it…" never shows over the saved list.
    let save3 = 0.12
    let path3b = CursorPath(start: saveSpot, moves: [], clicks: [save3])
    let s3b = Scene(name: "kept", duration: 1.2, caption: "Now it's in your list") { t in
        let c = Canvas()
        _ = drawBar(c, dot: t < save3, active: true)
        let img = t >= save3 ? pAfter : pForm
        c.panel(img, at: origin(img), radius: radius)
        let click = path3b.click(t)
        c.cursor(at: saveSpot, alpha: CGFloat(1 - ramp(t, save3 + 0.3, save3 + 0.55)), press: click.press, pulse: click.pulse)
        return c.image
    }

    // 4. the search field matches the keys themselves, in any spelling ("hyper+c")
    let s4 = Scene(name: "search", duration: 2.2, caption: "Search by name, app or the keys") { _ in
        let c = Canvas()
        _ = drawBar(c, dot: false, active: true)
        c.panel(pSearch, at: origin(pSearch), radius: radius)
        return c.image
    }

    // 5. Find a Free Shortcut: every key for Hyper, Global; taken keys carry their owner; Hyper+C's owners listed
    let s5 = Scene(name: "finder", duration: 2.1, caption: "Find a free shortcut before you pick one") { _ in
        let c = Canvas()
        _ = drawBar(c, dot: false)
        c.window(fScaled, at: finderOrigin, radius: 16)
        return c.image
    }

    // 6. a press of a kept shortcut with "Show its name when I press it": the name popup, low on the screen, for a moment
    let s6 = Scene(name: "name popup", duration: 1.8, caption: "Its name pops up when you press it") { t in
        let c = Canvas()
        _ = drawBar(c, dot: false)
        let a = ramp(t, 0.3, 0.45) * (1 - ramp(t, 1.45, 1.65))
        if a > 0 { c.draw(popup, at: popupOrigin, alpha: CGFloat(a)) }
        return c.image
    }
    return [s1, s2, s3, s3b, s4, s5, s6]
}

@main struct KeyCutDemo {
    @MainActor static func main() { Demo.run(scenes: keyCutScenes()) }
}
