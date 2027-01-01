import SwiftUI

/// An empty session starts the camera. A picker or a saved scan starts with its own originals.
struct ScanSession: Identifiable {
    let id = UUID()
    let role: Role
    var scans: [Assignment] = []
}

enum ReceiptPrice {
    static func price(cents: Int, units: Int) -> String {
        let each = cents / units + (cents % units * 2 >= units ? 1 : 0)
        return "\(each / 100)." + String(format: "%02d", each % 100)
    }
}

/// All corrections and choices stay here until the user explicitly applies them.
struct ScanDetail: Identifiable {
    enum Field {
        case store, date, price, serial, brand, model

        var path: WritableKeyPath<ItemDraft, String> {
            switch self {
            case .store: \.store
            case .date: \.purchased
            case .price: \.price
            case .serial: \.serial
            case .brand: \.brand
            case .model: \.model
            }
        }

        var title: LocalizedStringResource {
            switch self {
            case .store: "Store"
            case .date: "Purchase date"
            case .price: "Unit price"
            case .serial: "Serial number"
            case .brand: "Brand"
            case .model: "Model"
            }
        }
    }

    let id: Field
    let original: String
    var value: String
    var selected: Bool
    var excluded = false
    var total: Int?
    var quantity = 1

    var alreadySet: Bool {
        if id == .price, let cents = try? ItemDraft.cents(value) {
            return cents == (try? ItemDraft.cents(original))
        }
        return value.trimmed == original.trimmed
    }

    var priceError: String? {
        guard id == .price, selected, !excluded else { return nil }
        do {
            _ = try ItemDraft.cents(value, quantity: quantity)
            return nil
        } catch { return error.localizedDescription }
    }

    var included: Bool {
        selected && !excluded && !value.trimmed.isEmpty && !alreadySet && priceError == nil
    }

    init(_ field: Field, _ suggestion: String, draft: ItemDraft) {
        id = field
        original = draft[keyPath: field.path]
        value = suggestion
        selected = original.trimmed.isEmpty
    }

    static func suggestions(role: Role, text: String, draft: ItemDraft) -> [Self] {
        var rows: [Self] = []
        if role == .receipt {
            let receipt = ReceiptFields(text)
            if let store = receipt.store { rows.append(Self(.store, store, draft: draft)) }
            if let date = receipt.date { rows.append(Self(.date, date, draft: draft)) }
            if let total = receipt.total {
                let quantity = Int(draft.quantity).flatMap { (1...99999).contains($0) ? $0 : nil } ?? 1
                var price = Self(.price, ReceiptPrice.price(cents: total, units: quantity), draft: draft)
                // The basket can contain unrelated purchases even on the first attachment.
                price.selected = false
                price.total = total
                price.quantity = quantity
                rows.append(price)
            }
        } else if role == .serial {
            let label = ProductFieldsScan(text)
            if let serial = label.serial { rows.append(Self(.serial, serial, draft: draft)) }
            if let brand = label.brand { rows.append(Self(.brand, brand, draft: draft)) }
            if let model = label.model { rows.append(Self(.model, model, draft: draft)) }
        }
        return rows
    }

    static func apply(_ details: [Self], to draft: inout ItemDraft) {
        for detail in details where detail.included && draft[keyPath: detail.id.path] == detail.original {
            draft[keyPath: detail.id.path] = detail.value.trimmed
        }
    }
}
