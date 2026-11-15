import SwiftUI
import ResinroomCore

/// Adding a printer, network first. It opens searching this Mac's Wi-Fi: a printer found there is one click away
/// (then a name). Typing its IP address is for networks that hide printers from searches. Setting one up manually,
/// with no connection (export only), is the quiet way out at the bottom.
///
/// `connecting` is a printer set up manually: the same search, for its model only, gives it an address.
struct AddPrinterSheet: View {
    @ObservedObject var store: PrinterStore
    var connecting: PrinterConfig? = nil
    @Environment(\.dismiss) private var dismiss
    @StateObject private var discovery = PrinterDiscovery()

    enum Page: Equatable { case find, address, manual, chooseModel(host: String, kind: PrinterDefinition.Connection.Kind, source: String), name(Candidate) }
    struct Candidate: Equatable {
        let model: PrinterModel
        let host: String
        let note: String?
        /// How it was found, under the title on the name page.
        let source: String
    }
    @State private var page = Page.find
    @State private var waitedLong = false
    @State private var name = ""
    @State private var password = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch page {
            case .find: findPage
            case .address: AddressPage(model: connecting?.model, back: { page = .find }) { choose($0, source: "Found at this address.") }
            case .manual: ManualPage(back: { page = .find }) { model in
                store.add(model: model, name: model.defaultName, host: ""); dismiss()
            }
            case .chooseModel(let host, let kind, let source):
                ModelPickPage(host: host, kind: kind, back: { page = .find }) { model in
                    name = model.defaultName
                    page = .name(Candidate(model: model, host: host, note: nil, source: source))
                }
            case .name(let candidate): namePage(candidate)
            }
        }
        .padding(24).frame(width: 460, height: 520, alignment: .top)
        .interfaceFont(13)
        .onAppear { discovery.start() }
        .onDisappear { discovery.stop() }
        // Keeps looking while the dialog is open: a printer that's just been switched on still turns up.
        .onChange(of: discovery.scanning) { _, scanning in
            guard !scanning else { return }
            Task { try? await Task.sleep(for: .seconds(2)); if !Task.isCancelled, page == .find { discovery.start(keeping: true) } }
        }
        .onChange(of: page) { _, page in if page == .find, !discovery.scanning { discovery.start(keeping: true) } }
        .task { try? await Task.sleep(for: .seconds(30)); waitedLong = true }
    }

    // MARK: Find

    /// Printers found, without ones already added (unless they're the model being connected) or of another model.
    private var found: [PrinterDiscovery.Found] {
        discovery.found.filter { printer in
            if let connecting { return printer.matches(connecting.model) }
            return true
        }
    }
    private func alreadyAdded(_ printer: PrinterDiscovery.Found) -> PrinterConfig? {
        store.printers.first { $0.host == printer.host && !printer.host.isEmpty }
    }

    private var findPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(connecting.map { "Connect \($0.name)" } ?? "Add a printer").interfaceFont(20, weight: .semibold)
            HStack(spacing: 6) {
                if !found.isEmpty || waitedLong { ProgressView().controlSize(.mini) }
                Text(subtitle).foregroundStyle(AppTheme.secondaryLabel)
            }
            .interfaceFont(12).padding(.top, 3).padding(.bottom, 16)

            if discovery.blocked { blockedNote }
            ScrollView {
                VStack(spacing: 8) {
                    if found.isEmpty {
                        SearchRings(size: 96).frame(maxWidth: .infinity).padding(.top, 6)
                        if !waitedLong {
                            Text("Turn your printer on and connect it to the\nsame network as this Mac.")
                                .multilineTextAlignment(.center).foregroundStyle(AppTheme.secondaryLabel).interfaceFont(12)
                                .frame(maxWidth: .infinity).padding(.bottom, 6)
                        }
                        if waitedLong { tipsCard } else { PlaceholderCard() }
                    } else {
                        ForEach(found) { printer in foundCard(printer) }
                    }
                    if !found.isEmpty || waitedLong {
                        DashedRow(icon: "network", text: found.isEmpty ? "Connect by IP address" : "Not listed? Connect by IP address") { page = .address }
                    }
                }
            }
            .scrollIndicators(.never)
            HStack {
                DialogActionButton(title: "Cancel", kind: .plain) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if connecting == nil {
                    Button { page = .manual } label: {
                        HStack(spacing: 4) { Text("Set up manually"); Image(systemName: "arrow.right").interfaceFont(10) }
                    }
                    .buttonStyle(.plain).foregroundStyle(AppTheme.secondaryLabel).interfaceFont(12)
                    .help("Choose the model yourself, to export print files without connecting")
                }
            }.padding(.top, 12)
        }
    }

    private var subtitle: String {
        if !found.isEmpty { return "Still looking. This can take up to 30 seconds." }
        if waitedLong { return "No printers found yet. Still looking." }
        return "Looking for printers on your Wi-Fi. This can take up to 30 seconds."
    }

    private var blockedNote: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("macOS is blocking Resinroom from your local network, so it can’t look for printers. Turn on Resinroom in Privacy & Security → Local Network.")
                .foregroundStyle(AppTheme.warning).fixedSize(horizontal: false, vertical: true)
            Button("Open Local Network Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") { NSWorkspace.shared.open(url) }
            }.controlSize(.small)
        }
        .interfaceFont(12).padding(.bottom, 12)
    }

    private func foundCard(_ printer: PrinterDiscovery.Found) -> some View {
        let added = alreadyAdded(printer)
        let usable = printer.usable && added == nil
        let detail = [printer.host, added.map { "Already added as \($0.name)" } ?? printer.note].compactMap { $0 }.joined(separator: " · ")
        return Button {
            guard usable else { return }
            choose(printer, source: "Found on your Wi-Fi.")
        } label: {
            PrinterCard(title: printer.model?.rawValue ?? printer.name, lines: [detail], chevron: usable)
        }
        .buttonStyle(CardButtonStyle())
        .disabled(!usable)
        .help(usable ? "Add this printer" : added != nil ? "This printer is already added" : "Resinroom doesn’t support this printer yet")
    }

    private var tipsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "questionmark.circle")
                Text("Can’t find your printer?")
            }
            .padding(.horizontal, 12).frame(height: 40)
            do {
                VStack(alignment: .leading, spacing: 8) {
                    tip("power", "It’s on and its screen shows Wi-Fi connected.")
                    tip("wifi", "It’s on the same network as this Mac, not a guest one.")
                    tip("gearshape", "Anycubic: LAN Mode is on in its network settings.")
                    tip("lock.shield", "Resinroom is allowed in System Settings → Privacy & Security → Local Network.")
                }
                .padding(.leading, 38).padding(.trailing, 12).padding(.bottom, 12)
            }
        }
        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
    private func tip(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).frame(width: 14)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel)
    }

    private func choose(_ printer: PrinterDiscovery.Found, source: String) {
        // A Halot or ChiTu board doesn't say which model it is: the one being connected, or chosen next.
        if let kind = printer.choose, connecting == nil { page = .chooseModel(host: printer.host, kind: kind, source: source); return }
        guard let model = printer.model ?? connecting.flatMap({ printer.matches($0.model) ? $0.model : nil }) else { return }
        name = connecting?.name ?? model.defaultName
        page = .name(Candidate(model: model, host: printer.host, note: printer.note, source: source))
    }

    // MARK: Name

    private func namePage(_ candidate: Candidate) -> some View {
        NamePage(candidate: candidate, name: $name, password: $password, connecting: connecting != nil, back: { page = .find }) {
            let chosen = name.trimmingCharacters(in: .whitespaces)
            let secret = candidate.model.needsPassword ? password : nil
            if var printer = connecting {
                printer.host = candidate.host
                if !chosen.isEmpty { printer.name = chosen }
                store.update(printer, password: secret); store.select(printer.id)
            } else {
                store.add(model: candidate.model, name: chosen, host: candidate.host, password: secret)
            }
            dismiss()
        }
    }
}

// MARK: Pages

/// Give the printer a name, see what it is, and what to change on it before it can connect.
private struct NamePage: View {
    let candidate: AddPrinterSheet.Candidate
    @Binding var name: String
    @Binding var password: String
    let connecting: Bool
    let back: () -> Void
    let add: () -> Void
    @FocusState private var focused: Bool
    @FocusState private var passwordFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageTitle(connecting ? "Connect a printer" : "Add a printer", back: back)
            Text("Give it a name, then \(connecting ? "connect" : "add") it.").interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel)
                .padding(.top, 3).padding(.bottom, 16)
            Text("Name").interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel).padding(.bottom, 5)
            TextField("", text: $name)
                .textFieldStyle(.plain).interfaceFont(14)
                .padding(.horizontal, 10).frame(height: 34)
                .modifier(PanelInputSurface(focused: focused))
                .focused($focused).onSubmit { if passwordOK { add() } }
            Text("Shown in the printer menu.").interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel).padding(.top, 6)
            if candidate.model.needsPassword {
                Text("Network password").interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel).padding(.top, 14).padding(.bottom, 5)
                SecureField("", text: $password)
                    .textFieldStyle(.plain).interfaceFont(14)
                    .padding(.horizontal, 10).frame(height: 34)
                    .modifier(PanelInputSurface(focused: passwordFocused))
                    .focused($passwordFocused).onSubmit { if passwordOK { add() } }
                Text("On the printer’s screen, in its network settings. Kept in this Mac’s Keychain.")
                    .interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel).padding(.top, 6)
            }
            PrinterCard(title: candidate.model.rawValue,
                        lines: [[candidate.host, candidate.note].compactMap { $0 }.joined(separator: " · "), candidate.model.details])
                .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.top, 16)
            if candidate.model.connection == .anycubicLAN {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "info.circle")
                    Text("On the printer, open Settings → Network and turn on LAN Mode, so Resinroom can send prints and show the camera. While it’s on, the Anycubic cloud app can’t reach the printer.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.subtleSurface.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.top, 8)
            }
            Spacer()
            HStack {
                DialogActionButton(title: "Back", kind: .plain, action: back).keyboardShortcut(.cancelAction)
                Spacer()
                DialogActionButton(title: connecting ? "Connect" : "Add", kind: .primary, action: add).keyboardShortcut(.defaultAction)
                    .disabled(!passwordOK)
            }
        }
        .onAppear { focused = true }
    }

    /// A HALOT's password is 1 to 8 characters.
    private var passwordOK: Bool { !candidate.model.needsPassword || (1...8).contains(password.count) }
}

/// A Halot or ChiTu board found on the network doesn't say which model it is: pick it from the maker's.
private struct ModelPickPage: View {
    let host: String
    let kind: PrinterDefinition.Connection.Kind
    let back: () -> Void
    let next: (PrinterModel) -> Void
    @State private var selection: PrinterModel?
    private var models: [PrinterModel] { PrinterModel.allCases.filter { $0.connection == kind } }
    private var maker: String { models.first?.brand ?? "printer" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageTitle("Which \(maker) is it?", back: back)
            Text("Found a \(maker) printer at \(host). Choose its model.").interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 3).padding(.bottom, 14)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(models) { model in
                        Button { selection = model } label: {
                            HStack(spacing: 8) {
                                Text(model.modelName).lineLimit(1)
                                Spacer(minLength: 12)
                                Text(model.summary).interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel).lineLimit(1)
                            }
                            .padding(.horizontal, 8).frame(height: 30).contentShape(Rectangle())
                        }
                        .buttonStyle(SurfaceButtonStyle(cornerRadius: 7, selected: selection == model, quietSelection: true))
                        .simultaneousGesture(TapGesture(count: 2).onEnded { next(model) })
                    }
                }
            }
            HStack {
                DialogActionButton(title: "Back", kind: .plain, action: back).keyboardShortcut(.cancelAction)
                Spacer()
                DialogActionButton(title: "Next", kind: .primary) { if let selection { next(selection) } }
                    .keyboardShortcut(.defaultAction).disabled(selection == nil)
            }.padding(.top, 12)
        }
    }
}

/// Ask one address what printer is there. Its answer is the same card as a printer found by searching.
private struct AddressPage: View {
    /// Only this model is wanted (connecting a printer set up manually).
    let model: PrinterModel?
    let back: () -> Void
    let choose: (PrinterDiscovery.Found) -> Void
    @State private var host = ""
    @State private var state = Lookup.idle
    @State private var lookup: Task<Void, Never>?
    @FocusState private var focused: Bool
    enum Lookup: Equatable { case idle, checking, found(PrinterDiscovery.Found), message(String) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageTitle("Connect by IP address", back: back)
            Text("Find it on the printer’s screen, under network or Wi-Fi.").interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel)
                .padding(.top, 3).padding(.bottom, 16)
            HStack(spacing: 8) {
                Image(systemName: "network").foregroundStyle(AppTheme.secondaryLabel)
                TextField("192.168.1.50", text: $host).textFieldStyle(.plain).interfaceFont(14)
                    .focused($focused).onSubmit(check)
                switch state {
                case .checking: ProgressView().controlSize(.mini); Text("Checking").interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel)
                case .found: Image(systemName: "checkmark").foregroundStyle(AppTheme.secondaryLabel); Text("Found").interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel)
                default: EmptyView()
                }
            }
            .padding(.horizontal, 10).frame(height: 34)
            .modifier(PanelInputSurface(focused: focused))
            switch state {
            case .found(let printer):
                Text("At this address").interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel).padding(.top, 14).padding(.bottom, 6)
                Button { choose(printer) } label: {
                    PrinterCard(title: printer.model?.rawValue ?? printer.name, lines: [[printer.host, printer.note].compactMap { $0 }.joined(separator: " · ")],
                                chevron: printer.usable)
                }
                .buttonStyle(CardButtonStyle()).disabled(!printer.usable)
            case .message(let text):
                Text(text).interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            default:
                Text("Resinroom looks for a printer there as soon as the address is complete.").interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel).padding(.top, 10)
            }
            Spacer()
            HStack {
                DialogActionButton(title: "Back", kind: .plain, action: back).keyboardShortcut(.cancelAction)
                Spacer()
            }
        }
        .onAppear { focused = true }
        // Looks as soon as it's a whole address, after a moment's pause in typing (so 192.168.1.1 on the way to
        // 192.168.1.195 isn't asked).
        .onChange(of: host) { _, _ in
            lookup?.cancel(); state = .idle
            let address = host.trimmingCharacters(in: .whitespaces)
            guard !address.isEmpty, PrinterStore.validate(host: address) == nil else { return }
            lookup = Task {
                try? await Task.sleep(for: .milliseconds(600))
                if !Task.isCancelled { check() }
            }
        }
        .onDisappear { lookup?.cancel() }
    }

    private func check() {
        let address = host.trimmingCharacters(in: .whitespaces)
        guard !address.isEmpty else { return }
        if let problem = PrinterStore.validate(host: address) { state = .message(problem); return }
        lookup?.cancel(); state = .checking
        lookup = Task {
            let printer = await PrinterDiscovery.lookUp(host: address)
            guard !Task.isCancelled else { return }
            guard let printer else { state = .message("No supported printer answered at that address. Check it’s on and the address is right."); return }
            if let model, !printer.matches(model) {
                state = .message("That’s \(printer.model?.rawValue ?? printer.name), not \(model.rawValue).")
            } else { state = .found(printer) }
        }
    }
}

/// Pick the model yourself: for exporting files with no connection. Search narrows the list; it stays grouped by maker.
private struct ManualPage: View {
    let back: () -> Void
    let add: (PrinterModel) -> Void
    @State private var search = ""
    @State private var selection: PrinterModel?
    @FocusState private var focused: Bool

    private var groups: [(brand: String, models: [PrinterModel])] {
        let words = search.lowercased().split(separator: " ")
        let matching = PrinterModel.allCases.filter { model in
            let text = (model.rawValue + " " + model.details).lowercased()
            return words.allSatisfy { text.contains($0) }
        }
        return Dictionary(grouping: matching, by: \.brand).map { ($0.key, $0.value) }.sorted { $0.brand < $1.brand }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageTitle("Set up manually", back: back)
            Text("For exporting print files to copy over by USB. You can connect it to your network later.")
                .interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 3).padding(.bottom, 14)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(AppTheme.secondaryLabel)
                TextField("Search printers", text: $search).textFieldStyle(.plain).focused($focused)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(AppTheme.secondaryLabel)
                }
            }
            .padding(.horizontal, 10).frame(height: 32)
            .modifier(PanelInputSurface(focused: focused))
            .padding(.bottom, 6)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(groups, id: \.brand) { group in
                        Text(group.brand.uppercased()).interfaceFont(10.5, weight: .medium).foregroundStyle(AppTheme.secondaryLabel)
                            .padding(.top, 12).padding(.bottom, 5).padding(.leading, 8)
                        // Each maker's printers in their own panel, like the cards in Printer settings.
                        VStack(spacing: 0) { ForEach(group.models) { model in row(model) } }
                            .padding(4)
                            .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    if groups.isEmpty {
                        Text("No printers match “\(search)”.").interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel).padding(.top, 16).padding(.leading, 8)
                    }
                }
            }
            .scrollIndicators(.automatic)
            HStack {
                DialogActionButton(title: "Back", kind: .plain, action: back).keyboardShortcut(.cancelAction)
                Spacer()
                DialogActionButton(title: "Add", kind: .primary) { if let selection { add(selection) } }
                    .keyboardShortcut(.defaultAction).disabled(selection == nil)
            }.padding(.top, 12)
        }
        .onAppear { focused = true }
        .onChange(of: search) { _, _ in
            if let selection, !groups.contains(where: { $0.models.contains(selection) }) { self.selection = nil }
        }
    }

    private func row(_ model: PrinterModel) -> some View {
        Button { selection = model } label: {
            HStack(spacing: 8) {
                Text(model.modelName).lineLimit(1)
                Spacer(minLength: 12)
                Text(model.summary).interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel).lineLimit(1)
            }
            .padding(.horizontal, 8).frame(height: 30).contentShape(Rectangle())
        }
        .buttonStyle(SurfaceButtonStyle(cornerRadius: 7, selected: selection == model, quietSelection: true))
        .simultaneousGesture(TapGesture(count: 2).onEnded { add(model) })
    }
}

// MARK: Pieces

private struct PageTitle: View {
    let title: String
    let back: () -> Void
    init(_ title: String, back: @escaping () -> Void) { self.title = title; self.back = back }
    var body: some View {
        HStack(spacing: 4) {
            Button(action: back) {
                Image(systemName: "chevron.left").interfaceFont(15, weight: .semibold)
                    .frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .buttonStyle(SurfaceButtonStyle(cornerRadius: 8)).help("Back")
            .padding(.leading, -8) // The arrow lines up with the text below; its target reaches past it.
            Text(title).interfaceFont(20, weight: .semibold)
        }
    }
}

/// A printer: icon, name, a line or two of detail, and an arrow when it leads on.
private struct PrinterCard: View {
    let title: String
    let lines: [String]
    var chevron = false
    var body: some View {
        HStack(spacing: 12) {
            ResinPrinterIcon(size: 26).foregroundStyle(AppTheme.secondaryLabel)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).interfaceFont(13, weight: .semibold)
                ForEach(lines.filter { !$0.isEmpty }, id: \.self) { Text($0).interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel) }
            }
            Spacer(minLength: 0)
            if chevron { Image(systemName: "chevron.right").foregroundStyle(AppTheme.secondaryLabel) }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }
}

private struct CardButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(enabled && (hovered || configuration.isPressed) ? AppTheme.controlSelection : AppTheme.subtleSurface,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .opacity(enabled ? 1 : 0.55)
            .onHover { hovered = $0 }
    }
}

/// A smaller way in: an outline, not a filled card.
private struct DashedRow: View {
    let icon: String
    let text: String
    let action: () -> Void
    @State private var hovered = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                Text(text)
                Spacer()
                Image(systemName: "chevron.right")
            }
            .interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel)
            .padding(.horizontal, 12).frame(height: 40)
            .background(hovered ? AppTheme.subtleSurface : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(AppTheme.secondaryLabel.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hovered = $0 }
    }
}

/// Rings spreading out from the Wi-Fi mark while the search runs.
private struct SearchRings: View {
    let size: CGFloat
    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(0..<3) { i in
                    let phase = (t / 2.4 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                    Circle().strokeBorder(AppTheme.secondaryLabel, lineWidth: 1.5)
                        .scaleEffect(0.35 + 0.65 * phase).opacity(0.9 * (1 - phase))
                }
                Image(systemName: "wifi").interfaceFont(size > 80 ? 24 : 20).foregroundStyle(AppTheme.label)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Searching")
    }
}

/// Where the first printer will appear, fading in and out while nothing has.
private struct PlaceholderCard: View {
    var body: some View {
        TimelineView(.animation) { context in
            let pulse = 0.55 + 0.45 * (0.5 + 0.5 * cos(context.date.timeIntervalSinceReferenceDate * .pi / 0.8))
            HStack(spacing: 12) {
                ResinPrinterIcon(size: 26).foregroundStyle(AppTheme.secondaryLabel.opacity(0.4))
                VStack(alignment: .leading, spacing: 6) {
                    Capsule().fill(AppTheme.secondaryLabel.opacity(0.25)).frame(width: 170, height: 9)
                    Capsule().fill(AppTheme.secondaryLabel.opacity(0.18)).frame(width: 100, height: 7)
                }
                Spacer()
            }
            .padding(12)
            .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .opacity(pulse)
        }
        .accessibilityHidden(true)
    }
}

extension PrinterModel {
    /// The maker: the first word of its full name ("Anycubic", "Elegoo").
    var brand: String { String(rawValue.split(separator: " ").first ?? "") }
    /// Its name without the maker.
    var modelName: String { String(rawValue.dropFirst(brand.count)).trimmingCharacters(in: .whitespaces) }
    /// Screen and size, for the manual list ("14K · 223 × 126 × 230 mm").
    var summary: String {
        details.components(separatedBy: " · ").filter { !$0.localizedCaseInsensitiveContains("vat") }
            .map { $0.replacingOccurrences(of: " mono LCD", with: "") }.joined(separator: " · ")
    }
}
