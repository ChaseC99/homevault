import SwiftUI
import SwiftData

struct PropertyForm: View {
    @Environment(Storage.self) private var storage
    @Environment(\.dismiss) private var dismiss
    var first = false
    var home: Home?
    var saved: (UUID) -> Void
    @State private var name = ""
    @State private var address = ""
    @State private var client = ""
    @State private var email = ""
    @State private var phone = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Property name", text: $name)
                    TextField("Address", text: $address, axis: .vertical).textContentType(.fullStreetAddress)
                } footer: {
                    if first { Text("Properties don’t sync between devices.") }
                }
                Section("Client · Optional") {
                    TextField("Client name", text: $client)
                    TextField("Email", text: $email).textInputAutocapitalization(.never).keyboardType(.emailAddress)
                    TextField("Phone", text: $phone).keyboardType(.phonePad)
                }
            }
            .onAppear {
                if let home {
                    name = home.name
                    address = home.address
                    client = home.client
                    email = home.email
                    phone = home.phone
                }
            }
            .navigationTitle(home == nil ? "New Property" : "Edit Property")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(name.trimmed.isEmpty) }
            }
            .problem($error)
        }
    }

    private func save() {
        do {
            let property = home ?? Home(name.trimmed)
            try storage.write {
                if home == nil { storage.context.insert(property) }
                property.name = name.trimmed
                property.address = address
                property.client = client
                property.email = email
                property.phone = phone
            }
            saved(property.id)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

struct RoomList: View {
    let home: Home
    @Binding var selection: UUID?
    @State private var adding = false
    @State private var editing = false

    var body: some View {
        List(selection: $selection) {
            Section {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Recorded value").font(.subheadline).foregroundStyle(.secondary)
                    Text(home.total.usd).font(.title.bold()).monospacedDigit()
                    Text("\(home.items.count) items · \(home.pending) unlabeled")
                        .font(.subheadline).foregroundStyle(.secondary)
                }.padding(.vertical, 6)
            }
            Section("Rooms") {
                ForEach(home.rooms) { room in
                    NavigationLink(value: room.id) {
                        HStack(spacing: 12) {
                            Thumbnail(asset: room.cover, symbol: RoomForm.symbol(room.kind), side: 44)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(room.name).font(.headline)
                                Text("\(room.items.count) items · \(room.pending.count) unlabeled")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Button("Add Room", systemImage: "plus") { adding = true }
            }
        }
        .navigationTitle(home.name)
        .toolbar {
            Button("Edit Property", systemImage: "pencil") { editing = true }
            Button("New Room", systemImage: "plus") { adding = true }
        }
        .sheet(isPresented: $adding) { RoomForm(home: home) { selection = $0 } }
        .sheet(isPresented: $editing) { PropertyForm(home: home) { _ in } }
    }
}

struct RoomForm: View {
    @Environment(Storage.self) private var storage
    @Environment(\.dismiss) private var dismiss
    let home: Home
    let saved: (UUID) -> Void
    @State private var custom = ""
    @State private var error: String?
    static let types = ["Living Room", "Kitchen", "Bedroom", "Bathroom", "Dining Room", "Office", "Family Room", "Laundry", "Garage", "Basement", "Closet", "Patio / Yard"]
    static func symbol(_ type: String) -> String {
        let symbols = ["sofa", "refrigerator", "bed.double", "shower", "fork.knife", "desktopcomputer", "tv", "washer", "car", "stairs", "hanger", "tree"]
        return types.firstIndex(of: type).map { symbols[$0] } ?? "door.left.hand.open"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("Custom room name", text: $custom)
                        Button("Add") { add("Custom", name: custom) }.disabled(custom.trimmed.isEmpty)
                    }
                }
                Section("Choose a room") {
                    ForEach(Self.types, id: \.self) { kind in
                        Button(kind, systemImage: Self.symbol(kind)) { add(kind) }
                    }
                }
            }
            .navigationTitle("Add Room")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .problem($error)
        }
    }

    private func add(_ type: String, name: String = "") {
        do {
            let id = try storage.write {
                let room = Room(type, in: home, custom: name)
                storage.context.insert(room)
                return room.id
            }
            saved(id)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
