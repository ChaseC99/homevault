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
                        Text("Create a property to photograph rooms and keep an inventory of what’s inside.")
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
                            ? "Create a property to start your inventory." : "Choose a property from the sidebar.")
                } actions: {
                    Button("Add Property", systemImage: "plus") { adding = true }.buttonStyle(.borderedProminent)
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
    let home: Home
    var body: some View {
        HStack(spacing: 12) {
            Thumbnail(asset: home.cover, symbol: "house.fill", side: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(home.name).font(.headline)
                Text("\(home.rooms.count) \(home.rooms.count == 1 ? "room" : "rooms") · \(home.total.usd)")
                    .font(.subheadline).foregroundStyle(.secondary)
                if !home.items.isEmpty || home.pending != 0 {
                    Label(
                        home.ready
                            ? "Reviewed"
                            : "\(home.pending) unlabeled · \(home.items.filter { !$0.reviewed }.count) to review",
                        systemImage: home.ready ? "checkmark.circle.fill" : "circle.dashed"
                    )
                    .font(.caption).foregroundStyle(.tint)
                }
            }
        }
        .padding(.vertical, 4)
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
                    TextField("Name", text: $organizer)
                    TextField("Business", text: $business)
                    TextField("Email", text: $email).keyboardType(.emailAddress).textInputAutocapitalization(
                        .never)
                    TextField("Phone", text: $phone).keyboardType(.phonePad)
                }
                Section("On this device") {
                    Label("Properties don’t sync between devices.", systemImage: "internaldrive")
                    if let bytes = try? URL.documentsDirectory.resourceValues(forKeys: [
                        .volumeAvailableCapacityForImportantUsageKey
                    ]).volumeAvailableCapacityForImportantUsage {
                        LabeledContent("Available", value: bytes.formatted(.byteCount(style: .file)))
                    }
                    LabeledContent("Build", value: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "")
                }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
