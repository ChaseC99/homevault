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

    var body: some View {
        Group {
            if let selected = index {
                ScanReview(
                    link: scans[selected], item: item, draft: $draft, reader: reader, index: selected,
                    count: scans.count, captured: !session.scans.contains(scans[selected]),
                    camera: { index = nil },
                    select: { self.index = $0 })
                    .problem($error)
            } else if let room = item.room {
                CaptureView(
                    room: room, role: session.role, item: item,
                    scanSaved: didSave, reviewScans: reviewCaptured)
            }
        }
        .animation(reduceMotion ? nil : Animation.easeOut(duration: 0.22), value: index != nil)
    }

    private func reviewCaptured() {
        // The camera roll also contains earlier attachments. Only review this session's surviving shots.
        scans.removeAll { $0.modelContext == nil || $0.isDeleted }
        if scans.isEmpty { dismiss() } else { index = 0 }
    }

    private func didSave(_ link: Assignment) {
        if session.role == .serial {
            // Only retire a shot taken here, and only once its replacement is safely saved.
            // A cancelled retake or a scan from an existing photo keeps the original.
            if let previous = scans.first, !session.scans.contains(previous) {
                do { try storage.remove([previous]) }
                catch { self.error = error.localizedDescription }
            }
            scans = [link]
        } else {
            scans.append(link)
        }
        reader.read(link, storage: storage)
    }
}

private struct ScanReview: View {
    let link: Assignment
    let item: Belonging
    @Binding var draft: ItemDraft
    let reader: ScanReader
    let index: Int
    let count: Int
    let captured: Bool
    let camera: () -> Void
    let select: (Int) -> Void
    @State private var collapsed = false
    @State private var choices: [UUID: [ScanDetail]] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric private var detailsHeight: CGFloat = 420
    @ScaledMetric private var emptyHeight: CGFloat = 270

    var body: some View {
        let serial = link.role == .serial
        let missingSerial = serial && choices[link.id]?.contains(where: { $0.id == .serial }) == false
        let empty = choices[link.id]?.isEmpty == true
        VStack(spacing: 0) {
            ScanNavigation(
                serial: serial, index: index, count: count,
                camera: captured && !missingSerial ? camera : nil,
                select: select)
            GeometryReader { geo in
                let wide = geo.size.width > geo.size.height && geo.size.width > 570
                let previewHeight = max(60, geo.size.height - (empty ? emptyHeight : detailsHeight))
                let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    ScanSource(link: link)
                        .id(link.id)
                        .frame(height: collapsed || wide ? nil : previewHeight)
                    if !collapsed {
                        ScanPanel(
                            link: link, item: item, draft: $draft, reader: reader,
                            multiple: count > 1, choices: $choices[link.id],
                            retake: missingSerial ? camera : nil, captured: captured,
                            collapse: { collapsed = true }
                        )
                        .id(link.id)
                        .frame(width: wide ? min(460, geo.size.width * 0.54) : nil)
                        .transition(.move(edge: wide ? .trailing : .bottom))
                    }
                }
            }
            if collapsed {
                Button { collapsed = false } label: {
                    Label("Show details", systemImage: "chevron.up")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(.white)
                        .contentShape(.rect)
                }
                .gesture(DragGesture().onEnded { if $0.translation.height < -24 { collapsed = false } })
                .transition(.move(edge: .bottom))
            }
        }
        .background(.black)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: collapsed)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: empty)
        .interactiveDismissDisabled()
    }
}

private struct ScanNavigation: View {
    @Environment(\.dismiss) private var dismiss
    let serial: Bool
    let index: Int
    let count: Int
    let camera: (() -> Void)?
    let select: (Int) -> Void

    var body: some View {
        HStack(spacing: 6) {
            if let camera {
                Button(action: camera) {
                    HStack(spacing: serial ? 6 : 3) {
                        Image(systemName: serial ? "arrow.clockwise.circle.fill" : "chevron.backward")
                            .font(serial ? .title2 : .subheadline.weight(.medium))
                            .accessibilityHidden(true)
                        Text(serial ? "Retake" : "Camera")
                            .font(.subheadline.weight(.medium))
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
            }
            Spacer(minLength: 0)
            if count > 1 {
                Button("Previous scan", systemImage: "chevron.backward.circle") { select(index - 1) }
                    .disabled(index == 0)
                Text("\(index + 1) of \(count)").font(.subheadline.monospacedDigit())
                Button("Next scan", systemImage: "chevron.forward.circle") { select(index + 1) }
                    .disabled(index == count - 1)
            } else if !serial {
                Text("Receipt").font(.headline)
            }
            Spacer(minLength: 0)
            Button { dismiss() } label: {
                Label("Close review", systemImage: "xmark.circle.fill")
                    .font(.title2)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .accessibilityHint("Keeps the attachment without applying details.")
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
    @State private var scale: CGFloat = 1
    @State private var document: PDFDocument?

    var body: some View {
        ZStack {
            if let asset = link.asset {
                if asset.type == UTType.pdf.identifier {
                    if let document { PDFPreview(document: document) }
                } else {
                    ZoomablePhoto(asset: asset, scale: $scale, rotation: link.previewRotation)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .onChange(of: link.asset?.id, initial: true) {
            if let asset = link.asset, asset.type == UTType.pdf.identifier, let data = asset.originalData {
                document = PDFDocument(data: data)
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
    let multiple: Bool
    @Binding var choices: [ScanDetail]?
    let retake: (() -> Void)?
    let captured: Bool
    let collapse: () -> Void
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
                    Button(action: collapse) {
                        Label("Hide details", systemImage: "chevron.down")
                            .labelStyle(.iconOnly).frame(width: 44, height: 44).contentShape(.rect)
                    }
                }
            }
            .padding(.vertical, 10)
            .contentShape(.rect)
            .gesture(DragGesture(coordinateSpace: .global).updating($drag) { value, state, _ in
                state = max(0, value.translation.height)
            }.onEnded { value in
                if value.translation.height > 70 ||
                    (value.translation.height > 20 && value.predictedEndTranslation.height > 150) {
                    collapse()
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
                    } else if let details = Binding($choices) {
                        if let retake {
                            Text("No clear serial number found.").font(.subheadline).foregroundStyle(.secondary)
                            Button(captured ? "Retake" : "Scan New Label", systemImage: "camera", action: retake)
                                .buttonStyle(.bordered).padding(.vertical, 6)
                        }
                        if multiple {
                            Text("Only details from this receipt will be applied. All photos stay attached.")
                                .font(.footnote).foregroundStyle(.secondary).padding(.bottom, 6)
                        }
                        if link.sharedReceipt {
                            Text("This receipt is on multiple items. Check the unit price before using the total.")
                                .font(.footnote).foregroundStyle(.secondary).padding(.bottom, 6)
                        } else if choices?.contains(where: { $0.id == .price }) == true {
                            Text("The suggested price uses the whole receipt. Check the item’s price before choosing Use.")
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
                if !pending, choices?.isEmpty == true, let retake {
                    Button(action: retake) {
                        Label(captured ? "Retake" : "Scan New Label", systemImage: "camera.fill")
                            .fontWeight(.semibold).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(AccentButtonStyle())
                    .controlSize(.large)
                } else if !pending && count > 0 {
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
                    Group {
                        if link.asset?.type == UTType.pdf.identifier { Text("Keep PDF only") }
                        else if multiple { Text("Keep photos only") }
                        else { Text("Keep photo only") }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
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
