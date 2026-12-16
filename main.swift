// Voice Maker. Copyright (C) 2026 RenaudWay Corp. Free software under the GNU GPL v3 or later (see LICENSE).
// SPDX-License-Identifier: GPL-3.0-or-later
// Voice Maker: a small Mac app around eSpeak NG (bundled inside the app, nothing to install).
// The window shows web/index.html (the Filler Cutter look); this file runs eSpeak, plays and saves.
import AppKit
import AVFoundation
import WebKit

let res = Bundle.main.resourceURL!
let espeak = res.appendingPathComponent("espeak/espeak-ng")
let espeakData = res.appendingPathComponent("espeak")          // holds espeak-ng-data
let prefs = UserDefaults.standard
let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]

/// Run the bundled eSpeak NG; returns (exit status, stdout, stderr).
func runEspeak(_ args: [String]) -> (Int32, String, String) { run(espeak, args) }
func run(_ tool: URL, _ args: [String]) -> (Int32, String, String) {
    let p = Process()
    p.executableURL = tool
    p.arguments = args
    var env = ProcessInfo.processInfo.environment
    env["ESPEAK_DATA_PATH"] = espeakData.path
    p.environment = env
    let out = Pipe(), err = Pipe()
    p.standardOutput = out; p.standardError = err
    do { try p.run() } catch { return (-1, "", "eSpeak couldn't start: \(error.localizedDescription)") }
    let o = out.fileHandleForReading.readDataToEndOfFile()
    let e = err.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: o, as: UTF8.self), String(decoding: e, as: UTF8.self))
}

func columns(_ line: String) -> [String] { line.split(separator: " ", omittingEmptySubsequences: true).map(String.init) }

/// English voices in the order a click on the display steps through them, with their short names.
let englishOrder: [(String, String)] = [("en-gb", "British"), ("en-us", "American"), ("en-gb-scotland", "Scottish"),
    ("en-029", "Caribbean"), ("en-gb-x-rp", "Received Pronunciation"), ("en-gb-x-gbclan", "Lancaster"),
    ("en-gb-x-gbcwmd", "West Midlands"), ("en-us-nyc", "New York")]

func listVoices() -> [[String: String]] {
    var seen = Set<String>(), english: [[String: String]] = [], other: [[String: String]] = []
    for line in runEspeak(["--voices"]).1.split(separator: "\n").dropFirst() {
        let c = columns(String(line))
        guard c.count >= 5, !c[4].hasPrefix("mb/"), !seen.contains(c[1]) else { continue }
        seen.insert(c[1])
        let name = c[3].replacingOccurrences(of: "_", with: " ")
        // the voice's file (e.g. gmw/en) always loads; the language code or short name is what the display shows
        var v = ["id": c[4], "code": c[1], "name": name, "short": c[1]]
        if let k = englishOrder.firstIndex(where: { $0.0 == c[1] }) {
            v["short"] = englishOrder[k].1; v["cycle"] = "1"; v["order"] = String(k); v["group"] = "English"; english.append(v)
        } else if c[1].hasPrefix("en") {
            v["order"] = "99"; v["group"] = "English"; english.append(v)    // e.g. Shavian: in the list, not in the click cycle
        } else { v["group"] = "Other languages"; other.append(v) }
    }
    english.sort { Int($0["order"]!)! < Int($1["order"]!)! }
    other.sort { $0["name"]!.localizedCaseInsensitiveCompare($1["name"]!) == .orderedAscending }
    return english + other
}

func listVariants() -> [[String: String]] {
    let list: [[String: String]] = [["id": "", "name": "Standard", "short": "Standard"]]
    var rest: [[String: String]] = []
    for line in runEspeak(["--voices=variant"]).1.split(separator: "\n").dropFirst() {
        let c = columns(String(line))
        guard c.count >= 5, c[4].hasPrefix("!v/") else { continue }
        let id = String(c[4].dropFirst(3))
        let name = c[3].replacingOccurrences(of: "_", with: " ")
        let g = c[2].hasSuffix("/F") ? " (female)" : c[2].hasSuffix("/M") ? " (male)" : ""
        rest.append(["id": id, "name": name + g, "short": name])
    }
    rest.sort { $0["name"]!.localizedCaseInsensitiveCompare($1["name"]!) == .orderedAscending }
    return list + rest
}

/// Make a WAV of the line with the helper (eSpeak NG library inside), which also says when each word starts.
/// The text goes in through a file so nothing in it is read as an option.
struct Rendered { var error: String?; var text = ""; var words: [[Int]] = [] }
let helper = res.appendingPathComponent("espeak/vm-speak")
func render(_ m: [String: Any], to url: URL) -> Rendered {
    let text = (m["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty { return Rendered(error: "Type a line first.") }
    let voice = (m["voice"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "gmw/en"
    let variant = m["variant"] as? String ?? ""
    let speed = (m["speed"] as? NSNumber)?.intValue ?? 140
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("voice-maker-line.txt")
    do { try text.write(to: tmp, atomically: true, encoding: .utf8) } catch { return Rendered(error: "Couldn't write the line: \(error.localizedDescription)") }
    let spec = variant.isEmpty ? voice : "\(voice)+\(variant)"
    let (status, out, err) = run(helper, [espeakData.path, spec, String(max(80, min(450, speed))), tmp.path, url.path])
    if status != 0 || !FileManager.default.fileExists(atPath: url.path) {
        return Rendered(error: "eSpeak didn't make the sound. " + err.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    var words = out.split(separator: "\n").compactMap { l -> [Int]? in
        let c = l.split(separator: " ").compactMap { Int($0) }; return c.count == 3 ? c : nil }
    // eSpeak NG can't speak slower than 80 words a minute. Below that, the line is made at 80
    // and slowed down afterwards with the pitch kept, and the word timings stretched to match.
    if speed < 80 {
        let rate = Float(max(speed, 20)) / 80
        if let e = stretch(url, rate: rate) { return Rendered(error: "Couldn't slow the sound down: \(e)") }
        words = words.map { [Int(Double($0[0]) / Double(rate)), $0[1], $0[2]] }
    }
    return Rendered(error: nil, text: text, words: words)
}

/// Slow a WAV down in place (rate < 1) without changing its pitch, using macOS's own time-stretch.
func stretch(_ url: URL, rate: Float) -> String? {
    do {
        let input = try AVAudioFile(forReading: url)
        let fmt = input.processingFormat
        let engine = AVAudioEngine(), player = AVAudioPlayerNode(), pitch = AVAudioUnitTimePitch()
        pitch.rate = rate
        pitch.overlap = 16
        engine.attach(player); engine.attach(pitch)
        engine.connect(player, to: pitch, format: fmt)
        engine.connect(pitch, to: engine.mainMixerNode, format: fmt)
        try engine.enableManualRenderingMode(.offline, format: fmt, maximumFrameCount: 4096)
        try engine.start()
        player.scheduleFile(input, at: nil)
        player.play()
        let total = AVAudioFramePosition(Double(input.length) / Double(rate)) + AVAudioFramePosition(fmt.sampleRate * 0.1)
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".voice-maker-slow.wav")
        try? FileManager.default.removeItem(at: tmp)
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: fmt.sampleRate,
            AVNumberOfChannelsKey: fmt.channelCount, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]
        do {
            let output = try AVAudioFile(forWriting: tmp, settings: settings, commonFormat: fmt.commonFormat, interleaved: fmt.isInterleaved)
            let buf = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: engine.manualRenderingMaximumFrameCount)!
            while engine.manualRenderingSampleTime < total {
                let n = min(AVAudioFrameCount(total - engine.manualRenderingSampleTime), buf.frameCapacity)
                let st = try engine.renderOffline(n, to: buf)
                if st == .success { try output.write(from: buf) } else if st == .error { return "render error" }
            }
        }
        player.stop(); engine.stop()
        _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
        return nil
    } catch { return error.localizedDescription }
}

func seconds(_ url: URL) -> Double { (try? AVAudioPlayer(contentsOf: url))?.duration ?? 0 }

/// Set only by the self-test (see the end of this file): save there without the save window.
var testFolder: URL?
func lastFolder() -> URL {
    if let p = prefs.string(forKey: "folder"), FileManager.default.fileExists(atPath: p) { return URL(fileURLWithPath: p) }
    return desktop
}
func folderName(_ f: URL) -> String {
    f.standardizedFileURL.path == desktop.standardizedFileURL.path ? "your Desktop" : f.lastPathComponent
}
func cleanName(_ raw: String) -> String {
    var n = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
    while n.hasPrefix(".") { n.removeFirst() }
    return n.isEmpty ? "voice line" : n
}

/// Make the sound and put it at `target` as WAV or AIFF (AIFF via macOS's own afconvert).
/// It is made next to the target first, so a failed save never spoils an existing file.
func saveSound(_ m: [String: Any], to target: URL, aiff: Bool) -> String? {
    let folder = target.deletingLastPathComponent()
    let wav = folder.appendingPathComponent(".voice-maker-saving.wav")
    let aif = folder.appendingPathComponent(".voice-maker-saving.aiff")
    defer { try? FileManager.default.removeItem(at: wav); try? FileManager.default.removeItem(at: aif) }
    try? FileManager.default.removeItem(at: wav); try? FileManager.default.removeItem(at: aif)
    if let err = render(m, to: wav).error { return err }
    var part = wav
    if aiff {
        let (st, _, e) = run(URL(fileURLWithPath: "/usr/bin/afconvert"), ["-f", "AIFF", "-d", "BEI16", wav.path, aif.path])
        if st != 0 { return "Couldn't make the AIFF: " + e.trimmingCharacters(in: .whitespacesAndNewlines) }
        part = aif
    }
    do {
        if FileManager.default.fileExists(atPath: target.path) { _ = try FileManager.default.replaceItemAt(target, withItemAt: part) }
        else { try FileManager.default.moveItem(at: part, to: target) }
    } catch { return "Couldn't save in \(folderName(folder)): \(error.localizedDescription)" }
    return nil
}

final class App: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKScriptMessageHandlerWithReply, AVAudioPlayerDelegate, NSWindowDelegate {
    var window: NSWindow!
    var web: WKWebView!
    var player: AVAudioPlayer?
    let previewURL = FileManager.default.temporaryDirectory.appendingPathComponent("voice-maker-preview.wav")

    func applicationWillFinishLaunching(_ n: Notification) {
        // A normal Dock app, showing the latest icon even if the Mac's icon cache is old
        NSApp.setActivationPolicy(.regular)
        if let icon = NSImage(contentsOf: res.appendingPathComponent("AppIcon.icns")) { NSApp.applicationIconImage = icon }
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.activate(ignoringOtherApps: true)
        makeMenu()
        let cfg = WKWebViewConfiguration()
        let theme = "light"   // Always opens in light mode, even when the Mac is in dark mode
        cfg.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "vm")
        web = WKWebView(frame: .zero, configuration: cfg)
        web.setValue(false, forKey: "drawsBackground")
        web.navigationDelegate = self

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 690),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Voice Maker"
        window.isRestorable = false   // never bring back last time's text
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 820, height: 640)
        window.contentView = web
        window.delegate = self
        window.setFrameAutosaveName("Voice Maker window")
        if !window.setFrameUsingName("Voice Maker window") { window.center() }
        paint(theme)
        let page = res.appendingPathComponent("web/index.html")
        web.loadFileURL(page, allowingReadAccessTo: res.appendingPathComponent("web"))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The title bar takes the page's colour, so the window looks like one piece.
    func paint(_ theme: String) {
        if theme == "dark" {
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(srgbRed: 0x21/255, green: 0x1f/255, blue: 0x1d/255, alpha: 1)
        } else {
            window.appearance = NSAppearance(named: .aqua)
            window.backgroundColor = NSColor(srgbRed: 0xe7/255, green: 0xe4/255, blue: 0xdf/255, alpha: 1)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }

    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let m = message.body as? [String: Any], let cmd = m["cmd"] as? String else { replyHandler([:], nil); return }
        switch cmd {
        case "init":
            DispatchQueue.global().async {
                var r: [String: Any] = ["voices": listVoices(), "variants": listVariants()]
                // Always open on the standard voice and character at 140 words a minute;
                // nothing from last time is remembered.
                r["settings"] = [String: Any]()
                DispatchQueue.main.async { replyHandler(r, nil) }
            }
        case "set":
            // speed and character are no longer remembered between launches
            replyHandler(["ok": true], nil)
        case "theme":
            paint(m["value"] as? String == "dark" ? "dark" : "light"); replyHandler(["ok": true], nil)
        case "play":
            stop()
            DispatchQueue.global().async {
                let r = render(m, to: self.previewURL)
                DispatchQueue.main.async {
                    if let err = r.error { replyHandler(["error": err], nil); return }
                    do {
                        let p = try AVAudioPlayer(contentsOf: self.previewURL)
                        p.delegate = self
                        self.player = p
                        p.play()
                        replyHandler(["ok": true, "duration": p.duration, "text": r.text, "words": r.words], nil)
                    } catch { replyHandler(["error": "Couldn't play the sound: \(error.localizedDescription)"], nil) }
                }
            }
        case "stop":
            stop(); replyHandler(["ok": true], nil)
        case "save":
            let name = cleanName(m["name"] as? String ?? "")
            if let dir = testFolder {     // self-test: no window
                let aiff = m["format"] as? String == "aiff"
                finishSave(m, dir.appendingPathComponent(name + (aiff ? ".aiff" : ".wav")), aiff, replyHandler); return
            }
            let panel = NSSavePanel()
            panel.title = "Save the voice"
            panel.prompt = "Save"
            panel.canCreateDirectories = true
            panel.directoryURL = lastFolder()
            panel.allowedContentTypes = [.wav]
            panel.nameFieldStringValue = name + ".wav"
            // the one choice: WAV (always picked first) or AIFF
            let pop = NSPopUpButton(frame: .zero, pullsDown: false)
            pop.addItems(withTitles: ["WAV", "AIFF"])
            pop.target = self; pop.action = #selector(formatChanged(_:))
            let label = NSTextField(labelWithString: "Format:")
            let row = NSStackView(views: [label, pop]); row.orientation = .horizontal; row.spacing = 8
            row.edgeInsets = NSEdgeInsets(top: 10, left: 20, bottom: 10, right: 20)
            panel.accessoryView = row
            currentPanel = panel
            panel.beginSheetModal(for: window) { r in
                self.currentPanel = nil
                guard r == .OK, let url = panel.url else { replyHandler(["cancelled": true], nil); return }
                prefs.set(url.deletingLastPathComponent().path, forKey: "folder")
                self.finishSave(m, url, pop.indexOfSelectedItem == 1, replyHandler)
            }
        case "reveal":
            if let p = m["path"] as? String { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]) }
            replyHandler(["ok": true], nil)
        case "snap":
            snap(m["name"] as? String ?? "window"); replyHandler(["ok": true], nil)
        default:
            replyHandler(["error": "Unknown request"], nil)
        }
    }

    func stop() { player?.stop(); player = nil }

    var currentPanel: NSSavePanel?
    @objc func formatChanged(_ pop: NSPopUpButton) {
        guard let p = currentPanel else { return }
        let aiff = pop.indexOfSelectedItem == 1
        p.allowedContentTypes = [aiff ? .aiff : .wav]
        let base = (p.nameFieldStringValue as NSString).deletingPathExtension
        p.nameFieldStringValue = base + (aiff ? ".aiff" : ".wav")
    }

    func finishSave(_ m: [String: Any], _ target: URL, _ aiff: Bool, _ reply: @escaping (Any?, String?) -> Void) {
        DispatchQueue.global().async {
            let err = saveSound(m, to: target, aiff: aiff)
            let dur = err == nil ? seconds(target) : 0
            DispatchQueue.main.async {
                if let err = err { reply(["error": err], nil) }
                else { reply(["ok": true, "file": target.lastPathComponent, "path": target.path,
                              "folder": folderName(target.deletingLastPathComponent()), "duration": dur], nil) }
            }
        }
    }

    // ---- self-test: "Voice Maker" --self-test <folder>  (types a line, plays it, snapshots, saves, quits) ----
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "--self-test"), i + 1 < a.count else { return }
        let dir = URL(fileURLWithPath: a[i + 1]); testFolder = dir
        let dark = a.contains("--dark")
        let js = """
        const sleep = ms => new Promise(r => setTimeout(r, ms)), $ = id => document.getElementById(id);
        const snap = n => window.webkit.messageHandlers.vm.postMessage({cmd: "snap", name: n});
        await sleep(1200);
        const out = {openText: JSON.stringify($("line").value), openTheme: document.documentElement.className, openVoice: $("d-voice").textContent,
                     idle: $("spoken").textContent, cycle: []};
        for (let k = 0; k < 9; k++) { $("d-voice").click(); out.cycle.push($("d-voice").textContent); }
        $("voice").value = "gmw/en"; $("voice").dispatchEvent(new Event("change"));
        if (\(dark)) document.querySelector('.swt[data-t="dark"]').click();
        await sleep(300); snap("idle-" + document.documentElement.className);
        $("line").value = "Hello. This is Voice Maker, speaking one word at a time. ".repeat(3).trim();
        $("line").dispatchEvent(new Event("input"));
        $("play").click();
        const t0 = Date.now(); let lit = [];
        while (Date.now() - t0 < 6000) { if ($("play").classList.contains("down")) { out.started = true; break; } await sleep(30); }
        while ($("play").classList.contains("down") && Date.now() - t0 < 30000) {
          lit.push(document.querySelectorAll("#spoken .said, #spoken .now").length); await sleep(250);
          if (lit.length === 12) snap("playing-" + document.documentElement.className);
        }
        out.lit = lit;
        await sleep(2600); out.backToIdle = $("spoken").textContent;
        $("save").click(); await sleep(2500); out.savedWav = $("warn-text").textContent;
        const r = await window.webkit.messageHandlers.vm.postMessage({cmd: "save", text: $("line").value, voice: "gmw/en",
                    variant: "", speed: 140, name: "selftest aiff", format: "aiff"});
        out.savedAiff = r.file;
        for (const sp of [80, 40]) {
          const q = await window.webkit.messageHandlers.vm.postMessage({cmd: "save", text: $("line").value, voice: "gmw/en",
                    variant: "", speed: sp, name: "selftest speed " + sp, format: "wav"});
          out["saved" + sp] = q.file || q.error;
        }
        out.display = [...document.querySelectorAll(".seg")].map(e => e.textContent);
        return JSON.stringify(out);
        """
        w.callAsyncJavaScript(js, arguments: [:], in: nil, in: .page) { r in
            switch r {
            case .success(let v): print("SELFTEST", v)
            case .failure(let e): print("SELFTEST-ERROR", e)
            }
            fflush(stdout)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
        }
    }
    func snap(_ name: String) {
        guard let dir = testFolder else { return }
        web.takeSnapshot(with: nil) { img, _ in
            guard let img = img, let t = img.tiffRepresentation, let b = NSBitmapImageRep(data: t),
                  let png = b.representation(using: .png, properties: [:]) else { return }
            try? png.write(to: dir.appendingPathComponent("window-\(name).png"))
        }
    }

    func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully ok: Bool) {
        guard p === player else { return }
        player = nil
        web.evaluateJavaScript("window.vmEvent && vmEvent({type:'ended'})")
    }

    // Copy, paste and undo only work in the text box if the app has an Edit menu.
    func makeMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Voice Maker", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Voice Maker", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Voice Maker", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        let winItem = NSMenuItem(); main.addItem(winItem)
        let win = NSMenu(title: "Window")
        win.addItem(withTitle: "Minimise", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        winItem.submenu = win
        NSApp.mainMenu = main
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
