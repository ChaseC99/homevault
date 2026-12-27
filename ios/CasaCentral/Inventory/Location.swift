import MapKit
import SwiftUI

@MainActor @Observable
private final class AddressSearch: NSObject, MKLocalSearchCompleterDelegate {
    private let completer = MKLocalSearchCompleter()
    private(set) var suggestions: [MKLocalSearchCompletion] = []
    private(set) var unavailable = false

    override init() {
        super.init()
        completer.resultTypes = .address
        completer.delegate = self
    }

    func search(_ text: String) {
        suggestions = []
        unavailable = false
        if text.trimmed.isEmpty {
            completer.cancel()
        }
        completer.queryFragment = text.trimmed
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        guard !completer.queryFragment.isEmpty else { return }
        unavailable = false
        suggestions = Array(completer.results.prefix(5))
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        guard !completer.queryFragment.isEmpty else { return }
        suggestions = []
        unavailable = true
    }
}

struct AddressField: View {
    @Binding var address: String
    @State private var search = AddressSearch()
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Address").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Address", text: $address, axis: .vertical)
                .textContentType(.fullStreetAddress)
                .accessibilityLabel("Address")
                .focused($focused)
                .onChange(of: address) { if focused { search.search(address) } }
                .onChange(of: focused) { if !focused { search.search("") } }
            if focused {
                if search.unavailable {
                    Text("Maps suggestions unavailable. You can still enter the address.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(search.suggestions, id: \.self) { result in
                    Button {
                        focused = false
                        address = [result.title, result.subtitle].filter { !$0.isEmpty }.joined(
                            separator: ", ")
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Divider()
                            Text(result.title).font(.subheadline.bold())
                            if !result.subtitle.isEmpty {
                                Text(result.subtitle).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }
}
