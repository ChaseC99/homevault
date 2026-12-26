import SwiftData
import SwiftUI

struct WalkthroughButton: View {
    let propertyID: UUID
    @State private var presented = false
    var body: some View {
        Button("Start Walkthrough", systemImage: "camera") { presented = true }
            .fullScreenCover(isPresented: $presented) { WalkthroughChooser(propertyID: propertyID) }
    }
}

private struct WalkthroughChooser: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Home.created, order: .reverse) private var homes: [Home]
    @State private var selected: UUID?
    @State private var capture: Room?
    @State private var addingHome = false
    @State private var addingRooms = false

    init(propertyID: UUID) {
        _selected = State(initialValue: propertyID)
    }

    var body: some View {
        if let capture {
            CaptureFlow(room: capture)
        } else {
            let home = homes.first { $0.id == selected } ?? homes.first
            NavigationStack {
                Form {
                    if let home {
                        Picker("Property", selection: Binding(get: { home.id }, set: { selected = $0 })) {
                            ForEach(homes) { Text($0.name).tag($0.id) }
                        }
                        Section("Choose a room") {
                            ForEach(home.rooms) { room in
                                Button {
                                    capture = room
                                } label: {
                                    Label(room.name, systemImage: "camera")
                                }
                            }
                            Button("Add Rooms", systemImage: "plus") { addingRooms = true }
                        }
                    } else {
                        Button("Add Property", systemImage: "plus") { addingHome = true }
                    }
                }
                .navigationTitle("Walkthrough")
                .toolbar { Button("Cancel") { dismiss() } }
                .sheet(isPresented: $addingRooms) {
                    if let home { RoomForm(home: home) { _ in } }
                }
                .sheet(isPresented: $addingHome) { PropertyForm(first: true) { selected = $0 } }
            }
        }
    }
}

struct CaptureFlow: View {
    let room: Room
    @State private var labeling = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if labeling {
            LabelQueue(room: room)
        } else {
            CaptureView(
                room: room, role: .item,
                finished: {
                    if room.pending.isEmpty { dismiss() } else { labeling = true }
                })
        }
    }
}
