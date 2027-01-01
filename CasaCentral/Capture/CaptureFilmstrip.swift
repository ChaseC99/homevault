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
                            Thumbnail(asset: link.asset, side: side, rotation: link.previewRotation)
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
