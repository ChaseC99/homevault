import SwiftData
import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            Tab("Properties", systemImage: "house") { PropertiesView() }
            Tab("Reports", systemImage: "doc.richtext") { ReportsView() }
        }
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

struct PropertiesView: View {
    @Query(sort: \Home.created, order: .reverse) private var homes: [Home]
    @State private var propertyID: UUID?
    @State private var roomID: UUID?
    @State private var search = ""
    @State private var adding = false
    @State private var settings = false
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var column = NavigationSplitViewColumn.sidebar

    private var home: Home? { homes.first { $0.id == propertyID } }
    private var filtered: [Home] {
        search.isEmpty
            ? homes
            : homes.filter {
                [$0.name, $0.address, $0.client].joined(separator: " ").localizedStandardContains(search)
            }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns, preferredCompactColumn: $column) {
            List(filtered, selection: $propertyID) { property in
                NavigationLink(value: property.id) {
                    PropertyRow(home: property)
                }
            }
            .navigationTitle("Properties")
            .searchable(text: $search, prompt: "Name, address or client")
            .overlay {
                if homes.isEmpty {
                    ContentUnavailableView {
                        Label("Your first property", systemImage: "house.and.flag.fill").foregroundStyle(.tint)
                    } description: {
                        Text(
                            "Photograph each room, label the items, then share a PDF with your client. Your inventory stays on this device."
                        )
                    } actions: {
                        Button("Add Property", systemImage: "plus") { adding = true }
                            .buttonStyle(.borderedProminent)
                    }
                } else if filtered.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gearshape") { settings = true }
                }
                ToolbarItem { WalkthroughButton() }
                ToolbarItem {
                    Button("New Property", systemImage: "plus") { adding = true }
                        .keyboardShortcut("n")
                }
            }
            .onChange(of: propertyID) {
                roomID = nil
                if propertyID != nil { columns = .doubleColumn }
            }
        } content: {
            if let home {
                RoomList(home: home, selection: $roomID)
                    .id(home.id)
            } else {
                ContentUnavailableView {
                    Label("Properties", systemImage: "house")
                } description: {
                    Text(
                        homes.isEmpty
                            ? "Create a property to start your inventory."
                            : "Choose a property from the sidebar.")
                } actions: {
                    Button("Add Property", systemImage: "plus") { adding = true }.buttonStyle(
                        .borderedProminent)
                    if !homes.isEmpty { Button("Show Properties") { columns = .all } }
                }
            }
        } detail: {
            if let room = home?.rooms.first(where: { $0.id == roomID }) {
                RoomView(room: room).id(room.id)
            } else if let home {
                ContentUnavailableView(home.rooms.isEmpty ? "Add a room" : "Select a room", systemImage: "sofa")
            } else {
                ContentUnavailableView(
                    "Casa Central", systemImage: "house",
                    description: Text("Photograph rooms, label belongings and share an inventory report."))
            }
        }
        .navigationSplitViewStyle(.balanced)
        .sheet(isPresented: $adding) {
            PropertyForm(first: homes.isEmpty) { id in
                search = ""
                propertyID = id
                column = .content
            }
        }
        .sheet(isPresented: $settings) { SettingsView() }
    }
}

struct PropertyRow: View {
    @Environment(Storage.self) private var storage
    let home: Home
    var body: some View {
        let _ = storage.revision
        let items = home.items
        let rooms = home.rooms.count
        let remaining = items.filter { !$0.reviewed }.count
        HStack(alignment: .center, spacing: 12) {
            Thumbnail(asset: home.cover, symbol: "house.fill", side: 82)
            VStack(alignment: .leading, spacing: 4) {
                Text(home.name).font(.headline)
                if !home.address.isEmpty {
                    Text(home.address).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Text(
                    "\(rooms) \(rooms == 1 ? "room" : "rooms") · \(items.count) \(items.count == 1 ? "item" : "items")"
                ).font(.caption).foregroundStyle(.secondary)
                Text(home.total.usd).font(.subheadline.bold()).monospacedDigit()
                if home.ready {
                    Label("Report ready", systemImage: "checkmark.circle.fill").foregroundStyle(.tint).font(
                        .caption.bold())
                } else {
                    Label(
                        home.pending + remaining == 0
                            ? "Walkthrough ahead" : "\(home.pending) to label · \(remaining) to review",
                        systemImage: "circle.dashed"
                    ).font(.caption).foregroundStyle(.secondary)
                }
            }
        }.padding(.vertical, 6)
    }
}

struct NamedField: View {
    let name: LocalizedStringKey
    @Binding var value: String
    init(_ name: LocalizedStringKey, text: Binding<String>) {
        self.name = name
        _value = text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(name, text: $value, prompt: Text("Not recorded"))
                .accessibilityLabel(Text(name))
        }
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
                    NamedField("Phone", text: $phone).keyboardType(.phonePad)
                }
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
                    LabeledContent(
                        "Build", value: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "")
                }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
