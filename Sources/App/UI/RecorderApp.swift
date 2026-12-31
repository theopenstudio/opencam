import AppKit
import Capture
import Document
import Editing
import Interop
import Render
import SwiftUI

struct RecorderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let model = AppModel.shared

    var body: some Scene {
        Window("OpenCam \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")", id: "main") {
            ContentView(model: model, prompter: model.prompter)
                .preferredColorScheme(.dark)
                .frame(minWidth: Fit.smallest.width, minHeight: Fit.smallest.height)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1500, height: 920)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Script") { model.newScript() }.keyboardShortcut("n")
                Button("Generate Script...") { model.generateScript() }.keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Edit Script") { model.editScript() }.keyboardShortcut("e")
                Button("Open Script...") { model.openScript() }.keyboardShortcut("o")
                RecentScriptsMenu(model: model, scripts: model.scripts)
                Button("Close Script") { model.closeScript() }
                Divider()
                ImportMenu(model: model)
                Button("Library") { model.go(.all) }.keyboardShortcut("l").help(HelpCatalog.tip("The Library"))
            }
            CommandGroup(replacing: .saveItem) { SaveVersionItem(model: model) }
            CommandGroup(replacing: .undoRedo) {
                UndoMenu(model: model)
            }
            CommandGroup(before: .sidebar) { FoldMenu(); LayoutMenu(model: model) }
            CommandMenu("Timeline") { TimelineMenu(model: model) }
            CommandGroup(replacing: .help) {
                Button("How to Use OpenCam") { model.showHelp = true }.help("Or press ?")
                Button("What's New in OpenCam") { model.openWhatsNew() }.help("What changed, the new shape of the app, and how to plan and finish a video.")
                Button("Show Tour") { model.showTour() }.help("A short walk around the window.")
                Button("Show Notes Tour") { model.runTour(.notes) }.help("A short walk through notes. Needs a take open.")
                Button("Copy Camera Details") { model.copyCameraReport() }
            }
            CommandMenu("Take") {
                StopItem(model: model)
                Divider()
                // Only for the take that is open.
                Button("Continue Recording") { model.recordMore() }.disabled(model.edit?.media == nil || model.isTaking)
                    .help(model.edit?.take.ofScreen == true ? HelpCatalog.tip("Continue a screen recording") : HelpCatalog.tip("Continue recording"))
                Button("Move to Trash...") { model.trashOpenTake() }.disabled(model.edit == nil || model.isTaking).help(HelpCatalog.tip("Delete the take you are editing"))
            }
        }

        Settings { SettingsView(model: model, library: model.library, scripts: model.scripts).preferredColorScheme(.dark) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        // Typing --- or quotes in a script must not turn into other characters.
        UserDefaults.standard.set(false, forKey: "NSAutomaticDashSubstitutionEnabled")
        UserDefaults.standard.set(false, forKey: "NSAutomaticQuoteSubstitutionEnabled")
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
        Training.migrate()
        CaptionFonts.register()
        AddOnStore.shared.lookForLost()
        Task { await AgentClient.moveOver(to: AgentSettings.program) }
        SnippetModel.shared.windows.menu.install()
        // The hidden list has to be there before anything shares a screen.
        _ = HiddenFromScreen.shared
    }

    /// Right-click on OpenCam in the Dock.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? { SnippetModel.shared.windows.menu.dock() }

    /// Footage opens the Library when a camera's card is plugged in.
    func application(_ application: NSApplication, open urls: [URL]) { urls.forEach(AppModel.shared.openLink) }

    /// A click on the Dock icon: a window that is only hidden comes back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard AppModel.shared.windowAway else { return true }
        AppModel.shared.showWindow()
        return false
    }

    /// With OpenCam in the menu bar it stays, for the next quick recording. A take goes on without its window.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        let model = AppModel.shared
        // The window is only hidden, and the take goes on.
        if model.present.keepsOpen || model.isTaking || model.windowAway { return false }
        // A call, or a take that is about to start, isn't left running without a window.
        return model.mustFinish || model.call.isOn || model.call.isLive || model.warming || model.countdown != nil || !SnippetMenu.isShown && !SnippetModel.shared.isOn
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // A take runs: it goes on, and the window asks. After a yes this is called again. Also for a log out, a restart and an update.
        if AppModel.shared.holdForTake() { return .terminateCancel }
        let reply = mayQuit(sender)
        // Something else needs you first, so the yes about the take is used up.
        if reply == .terminateCancel, !AppModel.shared.closingCall { AppModel.shared.quitsAnyway = false }
        return reply
    }

    private func mayQuit(_ sender: NSApplication) -> NSApplication.TerminateReply {
        AppModel.shared.endScriptEdit(keep: true)
        if AppModel.shared.prompter.draft?.changed == true {
            let alert = NSAlert()
            alert.messageText = "Your script has unsaved changes"
            alert.addButton(withTitle: "Keep Editing")
            alert.addButton(withTitle: "Quit Without Saving")
            if alert.runModal() == .alertFirstButtonReturn { return .terminateCancel }
        }
        if AppModel.shared.exporting || SnippetModel.shared.isMaking {
            let alert = NSAlert()
            alert.messageText = "A video is still exporting"
            alert.addButton(withTitle: "Keep Exporting")
            alert.addButton(withTitle: "Quit and Stop the Export")
            if alert.runModal() == .alertFirstButtonReturn { return .terminateCancel }
        }
        // A quick recording goes on, and asks by its pill. After a yes it is saved, and then it quits again.
        if SnippetModel.shared.isRecording {
            SnippetModel.shared.ask(.quit)
            return .terminateCancel
        }
        if SnippetModel.shared.isOn {
            SnippetModel.shared.finishThen { sender.terminate(nil) }
            if SnippetModel.shared.isOn { return .terminateCancel }
        }
        // It ends in the app's own time, and then quits again.
        if AppModel.shared.holdQuit() { return .terminateCancel }
        guard AppModel.shared.mustFinish else { return .terminateNow }
        AppModel.shared.finishThen { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) { 
        AppModel.shared.willQuit()
        AddOnStore.shared.quit()
        AppModel.shared.updater.willQuit()
    }
}

/// By yourself it stops. In a room it asks.
private struct StopItem: View {
    @ObservedObject var model: AppModel

    var body: some View { Button(model.inRoom ? "End Recording..." : "Stop") { model.end(.menu) }.keyboardShortcut(".").disabled(!model.isTaking) }
}

private struct TimelineMenu: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let edit = model.isTaking ? nil : model.edit
        Group {
            Button("Zoom In") { if model.isTaking { model.zoomBar(1.6) } else { edit.map { $0.setZoom($0.zoom * 1.6) } } }.keyboardShortcut("=")
            Button("Zoom Out") { if model.isTaking { model.zoomBar(1 / 1.6) } else { edit.map { $0.setZoom($0.zoom / 1.6) } } }.keyboardShortcut("-")
            Button("Show the Whole Take") { if model.isTaking { model.clock.place.showAll() } else { edit?.setZoom(1) } }.keyboardShortcut("0")
            Button("Show or Hide Cuts") { edit?.toggleCuts() }.help("Or press H")
            Divider()
            Button("Duplicate Part") { if let edit, let s = edit.selectedSection { edit.duplicate(s) } }.keyboardShortcut("d")
            if let edit { Divider(); PictureMenu(model: model, edit: edit) }
        }
        .disabled(edit == nil && !model.isTaking)
    }
}

/// Edits save themselves, so Cmd S keeps a version.
private struct SaveVersionItem: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Button("Save Version...") { model.askToSaveVersion() }.keyboardShortcut("s").disabled(model.edit == nil || model.isTaking).help(HelpCatalog.tip("Save a version"))
    }
}

/// Says what it would undo.
private struct UndoMenu: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if let edit = model.edit, !model.isTaking {
            Names(model: model, edit: edit)
        } else {
            Names.items(model, model.livePast.last?.name, model.liveFuture.last?.name)
        }
    }

    struct Names: View {
        let model: AppModel
        @ObservedObject var edit: EditorModel

        var body: some View { Self.items(model, edit.undoName, edit.redoName) }

        @ViewBuilder @MainActor static func items(_ model: AppModel, _ undo: String?, _ redo: String?) -> some View {
            Button(undo.map { "Undo \($0)" } ?? "Undo") { model.menuUndo() }.keyboardShortcut("z")
            Button(redo.map { "Redo \($0)" } ?? "Redo") { model.menuRedo() }.keyboardShortcut("z", modifiers: [.command, .shift])
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: TakeLibrary
    @ObservedObject var scripts: ScriptLibrary
    @AppStorage("undoSteps") private var undoSteps = 10
    @AppStorage("pauseToEdit") private var pauseToEdit = false
    @AppStorage(SnippetMenu.shownKey) private var inMenuBar = true
    @AppStorage(SnippetMenu.keyKey) private var snippetKey = true
    @AppStorage(SettingsTab.key) private var tab = SettingsTab.general

    var body: some View {
        VStack(spacing: 14) {
            KitTabs(tabs: [(.general, "General", "gearshape"), (.cameras, "Cameras", "video"), (.sound, "Sound", "waveform"), (.storage, "Storage", "externaldrive"), (.look, "Look", "paintbrush"), (.ai, "AI", "sparkles"), (.notes, "Notes", "note.text"), (.content, "Content", "folder"), (.calls, "Calls", "phone"), (.addOns, "Add-ons", "puzzlepiece.extension")], picked: $tab)
            Group {
                switch tab {
                case .general: general.settingsPanel()
                case .cameras: CameraSettings(model: model).settingsPanel()
                case .sound: SoundSettings().settingsPanel()
                case .storage:
                    StorageSettings(recordings: library, library: model.footageRoom, backup: model.backups) {
                        if model.page.place == nil || model.edit != nil && model.looking == nil { model.go(.all) }
                        if model.footageRoom.shown != nil {
                            model.footageRoom.showsDrives = true
                            model.window?.makeKeyAndOrderFront(nil)
                        }
                    }.settingsPanel()
                case .look: LookSettings().settingsPanel()
                case .ai: AISettings().glass()
                case .notes: NotesSettings(kits: .shared).glass()
                case .content: ContentSettings().settingsPanel()
                case .calls: CallSettingsView(model: model).settingsPanel()
                case .addOns: AddOnSettings().settingsPanel()
                }
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 20).padding(.top, 40)
        .settingsWindow()
    }

    var general: some View {
        Form {
            Picker("Video codec", selection: $model.codec) {
                ForEach(VideoCodecChoice.allCases) { Text($0.label).tag($0) }
            }
            .help("How the video is saved. HEVC is right for nearly everyone.")
            .disabled(model.state != .idle)
            Text("At 4K, a minute is about 190 MB with HEVC, 450 MB with most detail, and 2 GB or more with ProRes.").font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            LabeledContent("Recordings go in") {
                HStack {
                    Text(library.root.path).lineLimit(1).truncationMode(.middle).help(library.root.path)
                    Button("Choose...") { model.chooseRecordings() }.disabled(model.state != .idle).help("Picks the folder new takes are saved in.")
                }
            }
            .padding(.top, 12)
            Text("Takes you already have stay where they are. Pick the old folder to see them again.")
                .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            Picker("When you stop a take", selection: $model.afterStop) {
                ForEach(AfterStop.allCases) { Text($0.label).tag($0) }
            }
            .howTo("When you stop a take")
            .padding(.top, 12)
            Picker("After each take", selection: $model.afterTake) {
                ForEach(AfterTake.choices) { Text($0.label).tag($0) }
            }
            .help("What happens by itself when a take is saved.")
            .padding(.top, 12)
            afterDetail
            if model.hasFootage {
                Toggle("List takes in Footage", isOn: $model.listInFootage)
                    .help("Footage can find your takes, where they are. Nothing is copied. Footage sends Claude each take's words and four pictures to describe it, with keys and passwords covered.")
                    .padding(.top, 12)
                Toggle("Copy every take to Footage", isOn: $model.autoFootage)
                    .help("Footage keeps a second copy of each take, on this Mac until its drive is plugged in. Off: nothing is copied.")
                    .padding(.top, 12)
            }
            HiddenAppsSettings { model.openHowTo("Hide from your screen, step by step") }
                .padding(.top, 12)
            FindKeysSetting()
                .padding(.top, 12)
            Toggle("Ask before Record over and Insert", isOn: $model.askFirst)
                .help("Off: they start right away, after the countdown.")
                .padding(.top, 12)
            Stepper("Undo steps: \(undoSteps)", value: $undoSteps, in: 1...100)
                .help("How many changes you can take back in each take. They're kept after you quit.")
                .padding(.top, 12)
            LabeledContent("New scripts go in") {
                HStack {
                    Text(scripts.folder.path).lineLimit(1).truncationMode(.middle)
                    Button("Choose...") { scripts.chooseFolder() }.help("Picks the folder new scripts are saved in.")
                }
            }
            .padding(.top, 12)
            Toggle("Pause recording while I edit the script", isOn: $pauseToEdit)
                .help("Off: the recording keeps going while you type.")
            Toggle("Show OpenCam in the menu bar", isOn: $inMenuBar)
                .onChange(of: inMenuBar) { SnippetModel.shared.windows.menu.install() }
                .howTo("Menu bar and the screen recording keys", "For quick screen recordings. OpenCam then stays open when you close its window, until you quit it.")
                .padding(.top, 12)
            Toggle("Record the screen with keys, from any app", isOn: $snippetKey)
                .onChange(of: snippetKey) { SnippetModel.shared.windows.menu.install() }
                .howTo("Menu bar and the screen recording keys", "The same keys again ask before they stop. Turn it off if other apps need them.")
            if snippetKey {
                SnippetKeyField(.record, "Record. In a room also pause and go on")
                SnippetKeyField(.pause, "Pause and go on")
                SnippetKeyField(.marker, "Marker, while you record")
                SnippetKeyField(.presenter, "Presenter mode, on and off")
                SnippetKeyField(.pen, "Draw on the screen")
            }
            LabeledContent("How to") {
                Button("Open How to...") { model.openHowTo() }.help("Opens the How to card in the main window.")
            }
            .padding(.top, 12)
            LabeledContent("What's new") {
                Button("Open the Guide...") { model.openWhatsNew() }.help("What changed, the new shape of the app, and how to plan and finish a video.")
            }
        }
        .padding(24)
        .frame(width: 640)
    }

    @ViewBuilder private var afterDetail: some View {
        switch model.afterTake {
        case .nothing: Text("The take stays in your recordings folder.").font(.callout).foregroundStyle(.quiet)
        case .copy:
            LabeledContent("Copy to") {
                HStack {
                    Text(model.backupFolder?.path ?? "No folder yet").lineLimit(1).truncationMode(.middle)
                    Button("Choose...") { model.chooseBackup() }.help("Picks the folder takes are copied to.")
                }
            }
            Text("A second drive, or a Dropbox, iCloud or Google Drive folder. Each copy is checked against the original.")
                .font(.callout).foregroundStyle(.quiet)
        case .footage: EmptyView()  // has its own switch
        case .command:
            TextField("Command", text: $model.afterCommand).font(.system(size: 13, design: .monospaced))
            Text("You can use {video}, {wav}, {take}, {project} and {folder}. No quotes needed around them.")
                .font(.callout).foregroundStyle(.quiet)
        }
    }
}

/// In the View menu.
private struct LayoutMenu: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Button("Reset Editor Layout") { if let edit = model.edit { EditorTileStore.reset(tall: EditorView.kind(edit) == .tall) } }
            .disabled(model.edit == nil).help(HelpCatalog.tip("Rearrange the editor"))
    }
}

/// In the View menu.
private struct FoldMenu: View {
    @AppStorage(Sidebar.foldedKey) private var folded = false

    var body: some View {
        Button(folded ? "Show Side Panel" : "Fold Side Panel") { folded.toggle() }.keyboardShortcut("s", modifiers: [.command, .control]).help(HelpCatalog.tip("Fold the side panel"))
    }
}
