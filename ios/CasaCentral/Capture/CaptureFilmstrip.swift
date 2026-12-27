import SwiftUI

/// The gallery can lead with a chosen cover. Capture always ends with the newest photo.
struct CaptureRoll {
    let photos: [Assignment]

    init(room: Room?, role: Role, item: Belonging?) {
        let source = item == nil ? room?.assignments : item?.links
        photos = (source ?? []).filter {
            $0.role == role && $0.item?.id == item?.id && $0.asset?.type != "com.adobe.pdf"
        }.sorted(by: Assignment.earlier)
    }
}

struct CaptureFilmstrip: View {
    let photos: [Assignment]
    var selection: UUID?
    let inspect: (Assignment) -> Void
    private let side: CGFloat = 48
    private let spacing: CGFloat = 8

    var body: some View {
        let current = selection ?? photos.last?.id
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: spacing) {
                    ForEach(Array(photos.enumerated()), id: \.element.id) { index, link in
                        let latest = index == photos.count - 1
                        Button {
                            inspect(link)
                        } label: {
                            Thumbnail(asset: link.asset, side: side)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 11)
                                        .strokeBorder(Color.accentColor, lineWidth: current == link.id ? 2.5 : 0)
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(latest ? Text("Last saved photo") : Text("Saved photo \(index + 1)"))
                        .accessibilityValue(latest ? Text("\(photos.count) saved") : Text("\(index + 1) of \(photos.count)"))
                        .accessibilityAddTraits(selection == link.id ? .isSelected : [])
                        .id(link.id)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.trailing)
            .frame(maxWidth: max(0, CGFloat(photos.count) * (side + spacing) - spacing))
            .frame(height: side)
            .onChange(of: current, initial: true) {
                if let current { proxy.scrollTo(current, anchor: selection == nil ? .trailing : .center) }
            }
        }
    }
}

struct CaptureReview: View {
    let photos: [Assignment]
    let room: String?
    let purpose: LocalizedStringKey
    @Binding var selected: Assignment?

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button("Camera", systemImage: "chevron.backward") { selected = nil }
                    .frame(minHeight: 44)
                Spacer()
                VStack(spacing: 2) {
                    if let room {
                        Text(room).font(.headline).truncationMode(.middle)
                            .accessibilityIdentifier("capture.room")
                    }
                    Text(purpose).font(.caption).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .layoutPriority(-1)
                Spacer()
                if let index = photos.firstIndex(where: { $0.id == selected?.id }) {
                    Text("\(index + 1) of \(photos.count)").monospacedDigit()
                }
            }
            .padding(.horizontal)
            TabView(selection: $selected) {
                ForEach(photos) { photo in
                    Tab(value: Optional(photo)) {
                        PhotoPage(asset: photo.asset, selected: photo.id == selected?.id)
                    }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            CaptureFilmstrip(photos: photos, selection: selected?.id) { selected = $0 }
                .padding(.horizontal)
        }
        .padding(.bottom, 8)
        .background(.black)
    }
}
