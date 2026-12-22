import ClipCore
import ServiceManagement
import SwiftUI

enum SettingsPage: String, CaseIterable {
    case panel = "Panel", shortcut = "Shortcut", history = "History", privacy = "Privacy", effects = "Effects", general = "General"
    var symbol: String {
        switch self {
        case .panel: "macwindow"; case .shortcut: "keyboard"; case .history: "clock.arrow.circlepath"
        case .privacy: "hand.raised.fill"; case .effects: "sparkles"; case .general: "gearshape.fill"
        }
    }
    var tint: Color {
        switch self { case .panel: .blue; case .shortcut: .indigo; case .history: .teal; case .privacy: .green; case .effects: .pink; case .general: .gray }
    }
}

@Observable final class SettingsModel {
    var page = SettingsPage.panel
    var isRecording = false
    var recordingHint: String?
    var shortcutFailed = false
    var isConfirmingClear = false
    @ObservationIgnored private var monitor: Any?

    func startRecording(app: AppController) {
        guard !isRecording else { return }
        isRecording = true
        recordingHint = nil
        app.hotKey.unregister()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 { self.stopRecording(app: app); return nil }
            guard let shortcut = Shortcut(event) else { self.recordingHint = "Add ⌘, ⌥ or ⌃"; return nil }
            app.settings.shortcut = shortcut
            self.stopRecording(app: app)
            return nil
        }
    }

    func stopRecording(app: AppController) {
        guard isRecording else { return }
        isRecording = false
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        app.applyShortcut()
    }
}

struct SettingsView: View {
    let app: AppController
    @Bindable var settings: Settings
    @Bindable var model: SettingsModel
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(SettingsPage.allCases, id: \.self) { page in
                    let isOn = model.page == page
                    Button { model.stopRecording(app: app); withAnimation(Motion.slide) { model.page = page } } label: {
                        HStack(spacing: 9) {
                            Image(systemName: page.symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).frame(width: 23, height: 23)
                                .background(RoundedRectangle(cornerRadius: 6.5, style: .continuous).fill(page.tint.gradient))
                            Text(page.rawValue).font(.system(size: 13, weight: isOn ? .semibold : .regular))
                            Spacer()
                        }
                        .padding(6)
                        .background { if isOn { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Ink.raised).matchedGeometryEffect(id: "page", in: pill) } }
                    }
                    .buttonStyle(Squish()).accessibilityAddTraits(isOn ? .isSelected : [])
                }
                Spacer()
            }
            .padding(.horizontal, 10).padding(.top, 46).frame(width: 172).background(Color.black.opacity(0.22))
            Form { page }.formStyle(.grouped).scrollContentBackground(.hidden).padding(.top, 14)
                .id(model.page).transition(Motion.isReduced ? .opacity : .opacity.combined(with: .offset(y: 10)))
        }
        .background(Color(red: 0.105, green: 0.11, blue: 0.125)).environment(\.colorScheme, .dark).ignoresSafeArea()
    }

    @ViewBuilder private var page: some View {
        switch model.page {
        case .panel: panelPage
        case .shortcut: shortcutPage
        case .history: historyPage
        case .privacy: privacyPage
        case .effects: effectsPage
        case .general: generalPage
        }
    }

    @ViewBuilder private var panelPage: some View {
        Section {
            Picker("Opens", selection: $settings.opensAtTop) { Text("At the cursor").tag(false); Text("Top of the screen").tag(true) }.pickerStyle(.segmented).disabled(!settings.usesTopEdge)
            Toggle(isOn: $settings.usesTopEdge) {
                Text("Use the notch and top edge")
                Text("Hover or click the top centre to open, and drag files there to park them.")
            }
            .onChange(of: settings.usesTopEdge) { app.applyTopEdge() }
        }
        Section {
            Picker("Size", selection: $settings.size) { ForEach(PanelSize.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }.pickerStyle(.segmented)
            LabeledContent("Extra height at the cursor") { Slider(value: $settings.extraHeight, in: 0...320).frame(width: 170) }
        }
        Section {
            Picker("Style", selection: $settings.glass) { Text("Dark").tag(false); Text("Glass").tag(true) }.pickerStyle(.segmented)
            if settings.glass { LabeledContent("Transparency") { Slider(value: $settings.transparency, in: 0...1).frame(width: 170) } }
        } footer: { note("In the notch the panel is always black, so it blends into the screen.") }
    }

    private func note(_ text: String) -> some View { Text(text).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }

    private var isCustom: Bool { ![.optionV, .optionC, .doubleTapOption].contains(settings.shortcut) }

    @ViewBuilder private var shortcutPage: some View {
        Section {
            option(.optionV, note: nil)
            option(.optionC, note: nil)
            option(.doubleTapOption, note: "Tap ⌥ twice. Also works in password fields. Needs the paste permission.")
            HStack {
                choice(isCustom, title: "Custom", note: model.isRecording ? model.recordingHint ?? "Press your shortcut. Esc cancels." : nil) { model.startRecording(app: app) }
                Spacer()
                if isCustom, !model.isRecording { ForEach(settings.shortcut.keys, id: \.self) { KeyCap(text: $0) } }
                Button(model.isRecording ? "Listening…" : "Record") { model.isRecording ? model.stopRecording(app: app) : model.startRecording(app: app) }
            }
        } header: { Text("Open the panel with") } footer: {
            if model.shortcutFailed { Text("Another app already uses this shortcut. Pick a different one.").foregroundStyle(.orange) }
        }
        Section { PermissionRow() } header: { Text("Pasting for you") }
    }

    private func option(_ shortcut: Shortcut, note: String?) -> some View {
        HStack {
            choice(settings.shortcut == shortcut, title: shortcut.isDoubleTap ? "Double-tap ⌥" : shortcut.keys.joined(separator: " "), note: note) {
                model.stopRecording(app: app); settings.shortcut = shortcut; app.applyShortcut()
            }
            Spacer()
        }
    }
    private func choice(_ isOn: Bool, title: String, note: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: isOn ? "largecircle.fill.circle" : "circle").foregroundStyle(isOn ? Ink.accent : Ink.secondary).contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder private var historyPage: some View {
        Section {
            Picker("Keep history for", selection: $settings.keep) { ForEach(KeepHistory.allCases, id: \.self) { Text($0.label).tag($0) } }.onChange(of: settings.keep) { app.expire() }
            Picker("When you pick a clip", selection: $settings.pastesOnSelect) { Text("Paste it").tag(true); Text("Only copy it").tag(false) }
        } footer: { note("Older clips are deleted for good. Pinned clips are always kept.") }
        Section {
            LabeledContent("Saved on this Mac") { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.store.folder]) } }
            LabeledContent("Clear history") {
                Button(model.isConfirmingClear ? "Click again to clear" : "Clear…", role: .destructive) {
                    if model.isConfirmingClear { try? app.store.clear(); app.panel.historyChanged() }
                    model.isConfirmingClear.toggle()
                }
            }
        } footer: { note("Clearing keeps your pinned clips.") }
    }

    @ViewBuilder private var privacyPage: some View {
        Section {
            if settings.excluded.isEmpty { Text("No excluded apps").foregroundStyle(.secondary) }
            ForEach(settings.excluded, id: \.self) { id in
                HStack(spacing: 9) {
                    if let icon = AppIcons.icon(id) { Image(nsImage: icon).resizable().frame(width: 22, height: 22) }
                    Text(AppIcons.name(id))
                    Spacer()
                    Button { withAnimation(Motion.slide) { settings.excluded.removeAll { $0 == id } } } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(Squish()).accessibilityLabel("Stop excluding \(AppIcons.name(id))")
                }
            }
            Button("Add app…", action: addApps)
        } header: { Text("Excluded apps") } footer: { note("Nothing you copy in these apps is saved.") }
        Section {
            Label("Passwords that a password manager marks as confidential are never saved.", systemImage: "key.fill")
            Label("Everything stays on this Mac. \(AppInfo.name) never goes online.", systemImage: "wifi.slash")
        }
    }

    private func addApps() {
        let open = NSOpenPanel()
        open.directoryURL = URL(fileURLWithPath: "/Applications")
        open.allowedContentTypes = [.application]
        open.allowsMultipleSelection = true
        open.prompt = "Exclude"
        guard open.runModal() == .OK else { return }
        let ids = open.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }.filter { !settings.excluded.contains($0) }
        withAnimation(Motion.slide) { settings.excluded += ids }
    }

    @ViewBuilder private var effectsPage: some View {
        Section {
            Toggle(isOn: $settings.animatesPaste.animation(Motion.slide)) { Text("Paste animation"); Text("The clip flies to your text cursor.") }
            Toggle(isOn: $settings.playsSound.animation(Motion.slide)) { Text("Paste sound"); Text("Plays when the clip lands.") }
            if settings.playsSound {
                Picker("Sound", selection: $settings.sound) { Text("Soft").tag(PasteSound.soft); Text("Wood").tag(PasteSound.wood) }.pickerStyle(.segmented)
                    .onChange(of: settings.sound) { app.sounds.play(settings.sound) }
            }
            LabeledContent("See and hear it") { Button("Try it") { app.panel.tryEffects(from: NSEvent.mouseLocation) }.disabled(!settings.animatesPaste && !settings.playsSound) }
        } header: { Text("When you paste") } footer: { note("Pasting is just as fast with these on.") }
        Section {
            Toggle(isOn: $settings.haptics) { Text("Trackpad feedback"); Text("A light tap on trackpads that support it.") }
        }
    }

    @ViewBuilder private var generalPage: some View {
        Section { LoginToggle() }
        Section {
            LabeledContent("Version", value: AppInfo.version)
            LabeledContent("Licence", value: "MIT, open source")
            Button("Show the welcome window again") { app.setWelcomePage(0); app.showWelcome() }
        }
    }
}

private struct LoginToggle: View {
    @StateObject private var isOn = Local(SMAppService.mainApp.status == .enabled)
    @StateObject private var problem = Local<String?>(nil)
    var body: some View {
        Toggle(isOn: Binding(get: { isOn.value }, set: change)) {
            Text("Open at login")
            if let problem = problem.value { Text(problem).foregroundStyle(.orange) }
        }
    }
    private func change(_ on: Bool) {
        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister(); problem.value = nil } catch { problem.value = error.localizedDescription }
        isOn.value = SMAppService.mainApp.status == .enabled
    }
}

/// Shows the real state, checked every second, so it changes by itself once the user has allowed pasting.
struct PermissionRow: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let allowed = Paster.isAllowed
            HStack(spacing: 11) {
                Image(systemName: allowed ? "checkmark.circle.fill" : "exclamationmark.circle.fill").font(.system(size: 20)).foregroundStyle(allowed ? .green : .orange).contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                    Text(allowed ? "Pasting is allowed" : "Pasting is not allowed yet")
                    Text(allowed ? "Picking a clip pastes it straight away." : "Without it, picking a clip copies it and you press ⌘V yourself.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if !allowed {
                    Button("Reset entry") { Paster.resetPermission() }.help("If the switch is on in System Settings but nothing happens")
                    Button("Allow…") { Paster.askPermission() }.buttonStyle(.borderedProminent)
                }
            }
            .animation(Motion.slide, value: allowed)
        }
    }
}
