import SwiftData
import SwiftUI

struct AccentButtonStyle: PrimitiveButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role, action: configuration.trigger) {
            if isEnabled {
                configuration.label.foregroundStyle(Color(uiColor: .systemBackground))
            } else {
                configuration.label
            }
        }
        .buttonStyle(.borderedProminent)
    }
}

struct ContentView: View {
    var body: some View {
        PropertiesView()
            .safeAreaInset(edge: .top) { StorageWarning() }
    }
}

struct StorageWarning: View {
    @Environment(Storage.self) private var storage
    @State private var lowSpace = false
    var body: some View {
        VStack {
            if lowSpace {
                Label(
                    "Storage is low. Free up space before capturing photos or exporting.",
                    systemImage: "externaldrive.badge.exclamationmark"
                )
                .foregroundStyle(.orange).font(.footnote).padding(8)
            }
        }
        .task(id: storage.revision) {
            if let bytes = try? URL.documentsDirectory.resourceValues(forKeys: [
                .volumeAvailableCapacityForImportantUsageKey
            ]).volumeAvailableCapacityForImportantUsage {
                lowSpace = bytes < 500_000_000
            }
        }
    }
}

private struct PropertiesView: View {
    @Query(sort: \Home.created, order: .reverse) private var homes: [Home]
    @AppStorage("lastProperty") private var lastProperty = ""
    @State private var selectedID: UUID?
    @State private var lastRooms: [UUID: UUID] = [:]
    @State private var readingPositions: [UUID: UUID] = [:]
    @State private var adding = false
    @State private var settings = false

    private var home: Home? {
        homes.first { $0.id == selectedID } ?? homes.first
    }

    var body: some View {
        Group {
            if let home {
                PropertyWorkspace(
                    home: home, lastRoom: $lastRooms[home.id], readingPositions: $readingPositions,
                    settings: $settings,
                    selectProperty: select
                )
                .id(home.id)
            } else {
                NavigationStack {
                    ContentUnavailableView {
                        Label("Your first property", systemImage: "house.and.flag.fill").foregroundStyle(
                            .tint)
                    } description: {
                        Text(
                            "Photograph each room, label the items, then share a PDF with your client. Your inventory stays on this device."
                        )
                    } actions: {
                        Button { adding = true } label: {
                            Label("Add Property", systemImage: "plus")
                                .font(.headline)
                                .frame(minWidth: 170, minHeight: 28)
                        }
                        .buttonStyle(AccentButtonStyle())
                        .controlSize(.large)
                        .keyboardShortcut("n")
                    }
                    .navigationTitle("Properties")
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        NavigationFooter(settings: $settings)
                    }
                }
            }
        }
        .onChange(of: homes.map(\.id), initial: true) { _, ids in
            let preferred = selectedID ?? UUID(uuidString: lastProperty)
            selectedID = preferred.flatMap { ids.contains($0) ? $0 : nil } ?? ids.first
            lastProperty = selectedID?.uuidString ?? ""
            lastRooms = lastRooms.filter { ids.contains($0.key) }
        }
        .sheet(isPresented: $adding) { PropertyForm(saved: select) }
        .sheet(isPresented: $settings) { SettingsView() }
    }

    private func select(_ id: UUID) {
        selectedID = id
        lastProperty = id.uuidString
    }
}

enum PropertyDestination: Hashable {
    case overview
    case room(UUID)
}

private struct PropertyWorkspace: View {
    let home: Home
    @Binding var lastRoom: UUID?
    @Binding var readingPositions: [UUID: UUID]
    @Binding var settings: Bool
    let selectProperty: (UUID) -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selection: PropertyDestination?
    @State private var roomPath: [RoomDestination] = []
    @State private var report = false
    @State private var editing = false
    @State private var addingRooms = false
    @State private var editorBlocked = false

    private var sidebarSelection: Binding<PropertyDestination?> {
        Binding {
            selection
        } set: { destination in
            guard !editorBlocked else { return }
            // Selecting the current room should also pop its item editor.
            roomPath.removeAll()
            selection = destination
        }
    }

    var body: some View {
        NavigationSplitView {
            RoomList(
                home: home, selection: sidebarSelection, report: $report, settings: $settings, adding: $addingRooms,
                movedSelection: {
                    if case .assignPhotos = roomPath.last { roomPath.removeLast() }
                },
                selectProperty: selectProperty
            )
            .disabled(editorBlocked)
            .navigationSplitViewColumnWidth(min: 270, ideal: 320, max: 410)
            .background(sizeClass == .compact ? Color(uiColor: .systemGroupedBackground) : .clear)
        } detail: {
            if case .room(let id) = selection, let room = home.rooms.first(where: { $0.id == id }) {
                RoomDetail(room: room, readingPosition: $readingPositions[id], path: $roomPath).id(id)
            } else {
                PropertyOverview(home: home, report: $report, adding: $addingRooms)
                    .toolbar {
                        Button("Edit Property", systemImage: "pencil") { editing = true }
                    }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .onPreferenceChange(EditorBlocked.self) { editorBlocked = $0 }
        .onChange(of: sizeClass, initial: true) {
            if selection == nil {
                if let lastRoom, home.rooms.contains(where: { $0.id == lastRoom }) {
                    selection = .room(lastRoom)
                } else if sizeClass == .regular {
                    selection = .overview
                }
            }
        }
        .onChange(of: home.rooms.map(\.id)) { old, ids in
            for id in old where !ids.contains(id) { readingPositions[id] = nil }
            if let lastRoom, !ids.contains(lastRoom) { self.lastRoom = nil }
            if case .room(let id) = selection, !ids.contains(id) {
                selection = sizeClass == .regular ? .overview : nil
            }
        }
        .onChange(of: selection) {
            // Compact back navigation clears the list selection. Keep the last room for this property.
            switch selection {
            case .overview: lastRoom = nil
            case .room(let id): lastRoom = id
            case nil: break
            }
        }
        .sheet(isPresented: $addingRooms) {
            RoomForm(home: home) { rooms in
                if let room = rooms.first, rooms.count == 1 { selection = .room(room.id) }
            }
        }
        .sheet(isPresented: $editing) { PropertyForm(home: home) { _ in } }
        .fullScreenCover(isPresented: $report) {
            NavigationStack {
                ReportScreen(home: home)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Close") { report = false } }
                    }
            }
            .interactiveDismissDisabled()
        }
    }
}

private struct RoomDetail: View {
    let room: Room
    @Binding var readingPosition: UUID?
    @State private var restoreTarget: UUID?
    @Binding var path: [RoomDestination]

    init(room: Room, readingPosition: Binding<UUID?>, path: Binding<[RoomDestination]>) {
        self.room = room
        _readingPosition = readingPosition
        _path = path
        _restoreTarget = State(initialValue: readingPosition.wrappedValue)
    }

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { viewport in
                ScrollViewReader { proxy in
                    RoomView(
                        room: room, path: $path, readingPosition: $readingPosition,
                        viewportCenter: viewport.frame(in: .global).midY
                    )
                    .task {
                        guard let target = restoreTarget else { return }
                        restoreTarget = nil
                        await Task.yield()
                        guard !Task.isCancelled else { return }
                        proxy.scrollTo(target, anchor: .center)
                    }
                }
            }
        }
    }
}

struct NamedField: View {
    let name: LocalizedStringKey
    let prompt: LocalizedStringKey
    @Binding var value: String
    init(_ name: LocalizedStringKey, text: Binding<String>, prompt: LocalizedStringKey = "Optional") {
        self.name = name
        self.prompt = prompt
        _value = text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(name, text: $value, prompt: Text(prompt))
                .accessibilityLabel(Text(name))
        }
    }
}

struct NavigationFooter: View {
    @Binding var settings: Bool
    var showProperties: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacked = typeSize >= .xxLarge
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 12))
        VStack(spacing: 0) {
            Divider()
            layout {
                if let showProperties {
                    Button(action: showProperties) {
                        Label("Properties", systemImage: "house")
                            .frame(minHeight: 50).contentShape(.rect)
                    }
                    if !stacked { Spacer(minLength: 0) }
                }
                Button { settings = true } label: {
                    Label("Settings", systemImage: "gearshape")
                        .frame(minHeight: 50).contentShape(.rect)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .labelStyle(.titleAndIcon)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("organizer") private var organizer = ""
    @AppStorage("business") private var business = ""
    @AppStorage("email") private var email = ""
    @AppStorage("phone") private var phone = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Organizer on reports") {
                    NamedField("Name", text: $organizer)
                    NamedField("Business", text: $business)
                    NamedField("Email", text: $email).keyboardType(.emailAddress).textInputAutocapitalization(
                        .never)
                    PhoneField(number: $phone)
                }
                SupportLinks()
                Section("On this device") {
                    Label("Properties don’t sync between devices.", systemImage: "internaldrive")
                    Text(
                        "Deleting the app can erase your inventory. Export PDFs regularly. A PDF cannot restore editable records."
                    ).font(.footnote).foregroundStyle(.secondary)
                    if let bytes = try? URL.documentsDirectory.resourceValues(forKeys: [
                        .volumeAvailableCapacityForImportantUsageKey
                    ]).volumeAvailableCapacityForImportantUsage {
                        LabeledContent("Available", value: bytes.formatted(.byteCount(style: .file)))
                    }
                    NavigationLink("How Your Data Is Used") { PrivacyOverviewView() }
                    LabeledContent(
                        "Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                    LabeledContent(
                        "Build", value: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "")
                }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

private struct SupportLinks: View {
    private let website = "https://casacentral.carnaroli.software/"

    var body: some View {
        Section("Support and legal") {
            if let url = URL(string: website + "#support") {
                Link(destination: url) { Label("Contact Support", systemImage: "envelope") }
            }
            if let url = URL(string: website + "privacy/") {
                Link(destination: url) { Label("Privacy Policy", systemImage: "hand.raised") }
            }
            if let url = URL(string: website + "terms/") {
                Link(destination: url) { Label("Terms of Service", systemImage: "doc.text") }
            }
        }
    }
}

private struct PrivacyOverviewView: View {
    var body: some View {
        List {
            Section("Your inventory") {
                Text("Casa Central stores properties, client and organizer details, items, photos, receipts and recognized text on this device. The developer does not collect or sell this inventory. The app has no advertising or tracking tools.")
                Text("Camera access is optional. You can also import photos and files you choose. Text recognition runs on this device.")
            }
            Section("Apple Maps") {
                Text("Apple Maps can receive address text for suggestions as you type and a saved address to show its map in Overview. Leave the address blank to avoid those lookups.")
                if let url = URL(string: "https://www.apple.com/legal/privacy/data/en/apple-maps/") {
                    Link("Apple Maps and privacy", destination: url)
                }
            }
            Section("Sharing and backups") {
                Text("When you save or share a report, the destination you choose receives a copy. Check the PDF and its options before sharing. Original photos can contain location metadata. Device backups may also include app data, depending on your settings.")
            }
            Section("Removing data") {
                Text("Records stay on this device until removed. Delete a property to remove its rooms, items and attachments. Shared receipts remain while other items use them. Clear organizer details in Settings. Removing data here does not delete copies in Photos, Files, backups or reports you shared.")
            }
            Section("Questions during the beta") {
                Text("Use Send Beta Feedback in TestFlight to contact the developer. Leave private inventory details out of your feedback and screenshots.")
            }
        }
        .navigationTitle("How Your Data Is Used")
        .navigationBarTitleDisplayMode(.inline)
    }
}
