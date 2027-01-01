import SwiftUI

struct ScanDetailRow: View {
    @Binding var detail: ScanDetail
    @FocusState private var editing: Bool

    private var icon: (String, Color) {
        switch detail.id {
        case .serial: ("barcode", .purple)
        case .brand: ("tag", .orange)
        case .model: ("shippingbox", .blue)
        case .store: ("storefront", .blue)
        case .date: ("calendar", .red)
        case .price: ("dollarsign.circle", .green)
        }
    }

    var body: some View {
        let title = String(localized: detail.id.title)
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                DetailIcon(symbol: icon.0, color: icon.1)
                if detail.excluded {
                    Text("\(title) skipped").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Button("Restore") { detail.excluded = false }
                        .accessibilityLabel("Restore \(title)")
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(detail.id.title).font(.caption).foregroundStyle(.secondary)
                        if !detail.selected {
                            if !detail.original.trimmed.isEmpty {
                                Text(formatted(detail.original)).font(.body.weight(.semibold))
                            }
                            if detail.alreadySet {
                                Text("Already set").font(.caption).foregroundStyle(.secondary)
                            } else {
                                Button("Use \(formatted(detail.value))") { detail.selected = true }
                                    .buttonStyle(.bordered).font(.subheadline.weight(.medium))
                                    .accessibilityIdentifier("scan.use.\(detail.id)")
                            }
                        } else if detail.id == .date {
                            Text(formatted(detail.value)).font(.body.weight(.semibold))
                        } else if detail.id == .price {
                            HStack(spacing: 0) {
                                Text("$").accessibilityHidden(true)
                                SelectAllField(title: "Unit price", text: $detail.value, editing: $editing)
                                    .keyboardType(.decimalPad)
                                    .accessibilityIdentifier("scan.edit.price")
                            }
                            .font(.body.weight(.semibold))
                            if let error = detail.priceError {
                                Text(error).font(.caption).foregroundStyle(.red)
                            } else if let total = detail.total, detail.quantity > 1 {
                                Text("\((Decimal(total) / 100).usd) ÷ \(detail.quantity) units")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        } else if detail.id == .serial {
                            SelectAllField(title: "Serial number", text: $detail.value, editing: $editing, axis: .vertical)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .font(.body.monospaced().weight(.semibold))
                                .accessibilityIdentifier("scan.edit.serial")
                        } else {
                            TextField(title, text: $detail.value, axis: .vertical)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .font(.body.weight(.semibold))
                                .focused($editing)
                                .accessibilityIdentifier("scan.edit.\(detail.id)")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if detail.selected && detail.id != .date {
                        Button {
                            editing.toggle()
                        } label: {
                            Image(systemName: editing ? "checkmark" : "pencil")
                                .frame(width: 44, height: 44).contentShape(.rect)
                        }
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(editing ? "Finish editing \(title)" : "Edit \(title)")
                    }
                    Button {
                        editing = false
                        detail.excluded = true
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.title3)
                            .foregroundStyle(.secondary, .quaternary)
                            .frame(width: 44, height: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss \(title) suggestion")
                    .accessibilityIdentifier("scan.dismiss.\(detail.id)")
                }
            }
            .frame(minHeight: 58)
            .padding(.vertical, 2)
        }
    }

    private func formatted(_ value: String) -> String {
        if detail.id == .price, let cents = try? ItemDraft.cents(value) {
            return (Decimal(cents) / 100).usd
        }
        if detail.id == .date, let date = CalendarField.decode(value) {
            return date.formatted(date: .abbreviated, time: .omitted)
        }
        return value
    }
}
