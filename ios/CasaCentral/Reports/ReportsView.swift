import PDFKit
import SwiftData
import SwiftUI

struct ReportsView: View {
    @State private var adding = false
    @Query(sort: \Home.created, order: .reverse) private var homes: [Home]

    var body: some View {
        NavigationStack {
            List(homes) { home in
                NavigationLink(value: home.id) { PropertyRow(home: home) }
            }
            .overlay {
                if homes.isEmpty {
                    ContentUnavailableView {
                        Label("No properties yet", systemImage: "doc.richtext")
                    } description: {
                        Text("Add a property to prepare an inventory report.")
                    } actions: {
                        Button("Add Property") { adding = true }.buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Reports")
            .toolbar { WalkthroughButton() }
            .sheet(isPresented: $adding) { PropertyForm(first: true) { _ in } }
            .navigationDestination(for: UUID.self) { id in
                if let home = homes.first(where: { $0.id == id }) { ReportScreen(home: home) }
            }
        }
    }
}

struct ReportScreen: View {
    @Environment(Storage.self) private var storage
    @AppStorage("organizer") private var organizer = ""
    @AppStorage("business") private var business = ""
    let home: Home
    @State private var options = ReportOptions()
    @State private var file: ReportFile?
    @State private var pdf: PDFDocument?
    @State private var error: String?
    @State private var exporting: Task<Void, Never>?
    @State private var savedRevision = -1
    @State private var previous: ReportOptions?
    @State private var saving = false
    @State private var sharing = false
    @State private var showOptions = false

    private var current: ReportOptions {
        var result = options
        result.organizer = organizer
        result.business = business
        return result
    }
    private var stale: Bool { savedRevision != storage.revision || previous != current }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 750
            let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                if wide || pdf == nil {
                    controls.frame(width: wide ? 330 : nil)
                }
                if let pdf {
                    PDFPreview(document: pdf)
                        .safeAreaInset(edge: .bottom) {
                            if !wide {
                                Button("Report Options", systemImage: "slider.horizontal.3") {
                                    showOptions = true
                                }
                                .buttonStyle(.bordered).padding(8).background(.regularMaterial, in: Capsule())
                                .padding(.bottom, 8)
                            }
                        }
                        .overlay(alignment: .top) {
                            if stale {
                                Text("Preview out of date").font(.headline).padding(10).background(
                                    .regularMaterial, in: Capsule()
                                ).padding()
                            }
                        }
                } else if wide {
                    ContentUnavailableView(
                        "Report preview", systemImage: "doc.richtext",
                        description: Text("Choose what to include, then generate your PDF."))
                }
            }
        }
        .navigationTitle(home.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if file == nil { ToolbarItem { WalkthroughButton().disabled(exporting != nil) } }
            if file != nil {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Save to Files", systemImage: "folder") { saving = true }.disabled(
                        stale || exporting != nil)
                    Button("Print or Share", systemImage: "square.and.arrow.up") { sharing = true }.disabled(
                        stale || exporting != nil)
                }
            }
        }
        .sheet(isPresented: $showOptions) {
            NavigationStack {
                controls.navigationTitle("Report Options").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Done") { showOptions = false }.disabled(exporting != nil) }
            }
            .interactiveDismissDisabled(exporting != nil)
        }
        .sheet(isPresented: $saving) {
            if let file { SaveReport(url: file.url) }
        }
        .sheet(isPresented: $sharing) {
            if let file { ShareReport(url: file.url) }
        }
        .problem($error)
        .onDisappear {
            exporting?.cancel()
            if !saving && !sharing {
                pdf = nil
                file?.remove()
                file = nil
            }
        }
    }

    private var controls: some View {
        ReportControls(
            home: home, options: $options, stale: stale, generated: pdf != nil,
            busy: exporting != nil, generate: generate, cancel: { exporting?.cancel() })
    }

    private func generate() {
        let revision = storage.revision
        let settings = current
        exporting = Task {
            defer { exporting = nil }
            do {
                let result = try await Export.generate(
                    container: storage.container, homeID: home.id, options: settings)
                guard !Task.isCancelled, let document = PDFDocument(url: result.url) else {
                    result.remove()
                    if !Task.isCancelled { error = "Unable to open the report." }
                    return
                }
                showOptions = false
                pdf = document
                file?.remove()
                file = result
                savedRevision = revision
                previous = settings
            } catch is CancellationError {
                return
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct ReportControls: View {
    let home: Home
    @Binding var options: ReportOptions
    let stale: Bool
    let generated: Bool
    let busy: Bool
    @Environment(Storage.self) private var storage
    @State private var labeling: Room?
    @State private var review = false
    let generate: () -> Void
    let cancel: () -> Void

    var body: some View {
        let _ = storage.revision
        let items = home.items
        let needs = items.filter { !$0.reviewed }.count
        let missing = items.filter { $0.cents == nil }.count
        let receipts = items.reduce(0) { $0 + $1.receipts.count }
        let rooms = home.rooms.filter { !$0.pending.isEmpty }
        VStack(spacing: 0) {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent("Inventory value", value: home.total.usd).font(.headline)
                        Text(
                            "\(items.count) \(items.count == 1 ? "item" : "items") · \(missing) without prices · \(receipts) \(receipts == 1 ? "receipt" : "receipts")"
                        )
                        .font(.subheadline).foregroundStyle(.secondary)
                    }.padding(.vertical, 4)
                    if home.ready {
                        Label("Report ready", systemImage: "checkmark.circle.fill").foregroundStyle(.tint)
                    } else if items.isEmpty && rooms.isEmpty {
                        Text("No items yet. Add photos and label them to start your inventory.")
                            .foregroundStyle(.secondary)
                    }
                }
                if let first = rooms.first {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(
                                home.pending == 1
                                    ? "1 photo needs a label" : "\(home.pending) photos need labels"
                            ).font(.headline)
                            Text(
                                "Unlabeled photos don’t count toward totals. When included, they follow each room’s items."
                            )
                            .font(.subheadline).foregroundStyle(.secondary)
                        }
                        if rooms.count == 1 {
                            Button("Label Photos · \(first.name)") { labeling = first }
                        } else {
                            Menu("Label Photos", systemImage: "photo.on.rectangle") {
                                ForEach(rooms) { room in
                                    Button("\(room.name) (\(room.pending.count))") { labeling = room }
                                }
                            }
                        }
                    }.disabled(busy)
                }
                if needs > 0 {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(needs == 1 ? "1 item needs review" : "\(needs) items need review").font(
                                .headline)
                            Text("Drafts include the details you’ve recorded.").font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Button("Finish Details", systemImage: "checklist") { review = true }
                    }.disabled(busy)
                }
                Section("Include") {
                    Toggle("Cover details", isOn: $options.cover)
                    Toggle("Room overviews", isOn: $options.overviews)
                    Toggle("Item and unlabeled photos", isOn: $options.photos)
                    Toggle("Receipts", isOn: $options.receipts)
                }.disabled(busy)
                Section {
                    Text(
                        "Totals include recorded unit prices multiplied by quantity. Unknown prices are excluded."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }.listRowBackground(Color.clear)
            }
            .listSectionSpacing(.compact)
            .sheet(item: $labeling) { room in LabelQueue(room: room) }
            .sheet(isPresented: $review) { ReviewSession(items: items) }
            HStack {
                if busy {
                    ProgressView("Generating PDF…")
                    Spacer()
                    Button("Cancel", action: cancel)
                } else {
                    Button(action: generate) {
                        Label(
                            generated && stale ? "Update Preview" : "Generate PDF", systemImage: "doc.richtext"
                        )
                        .foregroundStyle(Color(uiColor: .systemBackground))
                        .frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                }
            }
            .padding().background(.bar)
        }
    }
}

private struct SaveReport: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting: [url], asCopy: true)
    }
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
}

private struct ShareReport: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
