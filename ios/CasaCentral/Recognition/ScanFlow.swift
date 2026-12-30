import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Keep the camera and its review in a single presentation so the form never flashes between them.
struct ScanFlow: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Storage.self) private var storage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let session: ScanSession
    let item: Belonging
    @Binding var draft: ItemDraft
    let reader: ScanReader
    @State private var scans: [Assignment]
    @State private var index: Int?
    @State private var error: String?

    init(session: ScanSession, item: Belonging, draft: Binding<ItemDraft>, reader: ScanReader) {
        self.session = session
        self.item = item
        _draft = draft
        self.reader = reader
        _scans = State(initialValue: session.scans)
        _index = State(initialValue: session.scans.indices.first)
    }

    private var returnToCamera: (() -> Void)? {
        if session.scans.isEmpty { return { backToCamera() } }
        return nil
    }

    var body: some View {
        Group {
            if let selected = index {
                ScanReview(
                    link: scans[selected], item: item, draft: $draft, reader: reader, index: selected,
                    count: scans.count, camera: returnToCamera,
                    select: { self.index = $0 })
                    .problem($error)
            } else if let room = item.room {
                CaptureView(
                    room: room, role: session.role, item: item,
                    scanSaved: { link in
                        scans.append(link)
                        reader.read(link, storage: storage)
                    }, reviewScans: { reviewCaptured() })
            }
        }
        .animation(reduceMotion ? nil : Animation.easeOut(duration: 0.22), value: index != nil)
    }

    private func reviewCaptured() {
        // The camera roll also contains earlier attachments. Only review this session's surviving shots.
        scans.removeAll { $0.modelContext == nil || $0.isDeleted }
        if scans.isEmpty { dismiss() } else { index = 0 }
    }

    private func backToCamera() {
        do {
            if session.role == .serial {
                // Retake is available only for a new, single-shot label, never a reused item photo.
                try storage.remove(scans)
                scans.removeAll()
            }
            index = nil
        } catch { self.error = error.localizedDescription }
    }
}

private struct ScanReview: View {
    let link: Assignment
    let item: Belonging
    @Binding var draft: ItemDraft
    let reader: ScanReader
    let index: Int
    let count: Int
    let camera: (() -> Void)?
    let select: (Int) -> Void
    @State private var expanded = false
    @State private var choices: [UUID: [ScanDetail]] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ScanNavigation(
                serial: link.role == .serial, index: index, count: count,
                expanded: $expanded, camera: camera,
                select: select)
            GeometryReader { geo in
                let wide = geo.size.width > geo.size.height && geo.size.width > 570
                let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    ScanSource(link: link, compact: !wide && !expanded)
                        .id(link.id)
                        .frame(height: expanded || wide ? nil : max(60, min(geo.size.height * 0.38, geo.size.height - 440)))
                    if !expanded {
                        ScanPanel(
                            link: link, item: item, draft: $draft, reader: reader,
                            multiple: count > 1, choices: $choices[link.id]
                        )
                        .id(link.id)
                        .frame(width: wide ? min(460, geo.size.width * 0.54) : nil)
                        .transition(.move(edge: wide ? .trailing : .bottom))
                    }
                }
            }
        }
        .background(.black)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: expanded)
        .interactiveDismissDisabled()
    }
}

private struct ScanNavigation: View {
    let serial: Bool
    let index: Int
    let count: Int
    @Binding var expanded: Bool
    let camera: (() -> Void)?
    let select: (Int) -> Void

    var body: some View {
        HStack(spacing: 6) {
            if let camera, !expanded {
                Button(action: camera) {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.backward")
                        Text(serial ? "Retake" : "Camera")
                    }
                    .frame(minHeight: 44)
                }
                .font(.subheadline.weight(.medium))
            }
            Spacer(minLength: 0)
            if count > 1 {
                Button("Previous scan", systemImage: "chevron.backward.circle") { select(index - 1) }
                    .disabled(index == 0)
                Text("\(index + 1) of \(count)").font(.subheadline.monospacedDigit())
                Button("Next scan", systemImage: "chevron.forward.circle") { select(index + 1) }
                    .disabled(index == count - 1)
            } else {
                Text(serial ? "Product label" : "Receipt").font(.headline)
            }
            Spacer(minLength: 0)
            Button(
                expanded ? "Back to details" : "Enlarge scan",
                systemImage: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
            ) { expanded.toggle() }
        }
        .labelStyle(.iconOnly)
        .controlSize(.large)
        .frame(minHeight: 52)
        .padding(.horizontal)
        .foregroundStyle(.white)
        .tint(.white)
        .environment(\.colorScheme, .dark)
    }
}

private struct ScanSource: View {
    let link: Assignment
    let compact: Bool
    @State private var scale: CGFloat = 1
    @State private var document: PDFDocument?
    @State private var preview: CGImage?

    var body: some View {
        ZStack {
            if let asset = link.asset {
                if asset.type == UTType.pdf.identifier {
                    if let document { PDFPreview(document: document) }
                } else if compact, let preview {
                    ScrollView {
                        Image(uiImage: link.previewRotation.applying(to: UIImage(cgImage: preview)))
                            .resizable().scaledToFit()
                    }
                    .scrollBounceBehavior(.basedOnSize)
                } else {
                    ZoomablePhoto(asset: asset, scale: $scale, rotation: link.previewRotation)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .task(id: link.id) {
            guard let asset = link.asset, let data = asset.originalData else { return }
            if asset.type == UTType.pdf.identifier {
                document = PDFDocument(data: data)
            } else {
                let result = await Task.detached(priority: .userInitiated) {
                    Original.thumbnail(data, size: 1800)
                }.value
                if !Task.isCancelled { preview = result }
            }
        }
    }
}

private struct ScanPanel: View {
    @Environment(\.dismiss) private var dismiss
    let link: Assignment
    let item: Belonging
    @Binding var draft: ItemDraft
    let reader: ScanReader
    @Environment(Storage.self) private var storage
    let multiple: Bool
    @Binding var choices: [ScanDetail]?
    @GestureState private var drag: CGFloat = 0

    var body: some View {
        let pending = reader.pending.contains(link.id)
        let count = choices?.count(where: \.included) ?? 0
        let serial = link.role == .serial
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                Capsule().fill(.tertiary).frame(width: 38, height: 5)
                HStack(spacing: 12) {
                    Thumbnail(asset: item.cover, symbol: "shippingbox", side: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        Group {
                            if !pending && choices?.isEmpty == true { Text("No details found") }
                            else { Text(serial ? "Use label details?" : "Use receipt details?") }
                        }
                        .font(.title3.bold())
                        Text([item.title, item.room?.name].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.vertical, 10)
            .contentShape(.rect)
            .gesture(DragGesture(coordinateSpace: .global).updating($drag) { value, state, _ in
                state = max(0, value.translation.height)
            }.onEnded { value in
                if value.translation.height > 70 ||
                    (value.translation.height > 20 && value.predictedEndTranslation.height > 150) {
                    dismiss()
                }
            })
            ScrollView {
                VStack(spacing: 0) {
                    if pending {
                        ProgressView("Reading…").padding()
                    } else if choices?.isEmpty == true {
                        if !link.recognitionError.isEmpty {
                            Text(link.recognitionError).foregroundStyle(.secondary)
                        } else {
                            Text("Try a closer photo in good light.").foregroundStyle(.secondary)
                        }
                        Button("Read Again", systemImage: "text.viewfinder") {
                            reader.read(link, storage: storage)
                        }
                        .padding(.vertical)
                    } else if let details = Binding($choices) {
                        if serial && !details.wrappedValue.contains(where: { $0.id == .serial }) {
                            Text("No clear serial number found.").font(.subheadline).foregroundStyle(.secondary)
                        }
                        if multiple {
                            Text("Only details from this receipt will be applied. All photos stay attached.")
                                .font(.footnote).foregroundStyle(.secondary).padding(.bottom, 6)
                        }
                        ForEach(details) { $detail in
                            ScanDetailRow(detail: $detail)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            VStack(spacing: 2) {
                if !pending && count > 0 {
                    Button {
                        ScanDetail.apply(choices ?? [], to: &draft)
                        dismiss()
                    } label: {
                        Group {
                            if count == 1 { Text("Apply 1 detail") }
                            else { Text("Apply \(count) details") }
                        }
                        .fontWeight(.semibold).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(AccentButtonStyle())
                    .controlSize(.large)
                    .disabled(choices?.contains { $0.priceError != nil } == true)
                    .accessibilityIdentifier("scan.apply")
                }
                Button {
                    dismiss()
                } label: {
                    if link.asset?.type == UTType.pdf.identifier { Text("Keep PDF only") }
                    else if multiple { Text("Keep photos only") }
                    else { Text("Keep photo only") }
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("scan.keep")
            }
            .padding(.top, 6)
        }
        .padding(.horizontal, 18)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
                .fill(Color(uiColor: .systemBackground)).ignoresSafeArea(edges: .bottom)
        }
        .offset(y: drag)
        .accessibilityAction(.escape) { dismiss() }
        .onChange(of: pending, initial: true) {
            if pending {
                choices = nil
            } else if choices == nil {
                choices = ScanDetail.suggestions(role: link.role, text: link.recognizedText, draft: draft)
            }
        }
    }
}
