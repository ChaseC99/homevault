# Casa Central

Casa Central is a home inventory app for iPhone and iPad. Photograph a room, group the photos into items, review purchase details and share a PDF. Capture, recognition and reporting work offline. The editable inventory stays on the device.

## Run

Open [CasaCentral.xcodeproj](CasaCentral.xcodeproj) in Xcode, select the **CasaCentral** scheme and choose an iPhone or iPad. The project uses Xcode 27.3, targets iOS 18 and later, and uses Apple frameworks. No dependency installation is needed.

Start with **Add Property**, add a room and choose **Add Items**. In the simulator, use **Import** to select photos. Use a physical device to check camera behavior. The [inventory guide](docs/Inventory.md) covers capture, editing, scanning and reports.

## Project layout

| Location | Contents |
| --- | --- |
| [CasaCentral](CasaCentral/) | SwiftUI app entry point, navigation, assets and privacy manifest |
| [Inventory](CasaCentral/Inventory/) | SwiftData models, storage, properties, rooms and item editing |
| [Capture](CasaCentral/Capture/) | Camera, imports and photo review |
| [Recognition](CasaCentral/Recognition/) | Vision, receipt and product label parsing, and scan review |
| [Reports](CasaCentral/Reports/) | PDF layout, rendering, preview and [licensed fonts](CasaCentral/Reports/Fonts/) |
| [CasaCentralTests](CasaCentralTests/) | Unit and integration tests, [shared fixtures](CasaCentralTests/Fixtures/) and OCR examples |
| [CasaCentralUITests](CasaCentralUITests/) | UI walkthroughs using a synthetic camera and isolated inventory |
| [scripts](scripts/) | Optional Swift tools for preparing original OCR documents |

## Test

Use **Product → Test** for the full scheme. To run just the unit tests, set `DEVICE_ID` to an available simulator UDID from `xcrun simctl list devices available` and run the following from the repository root.

```sh
xcodebuild test -project CasaCentral.xcodeproj -scheme CasaCentral \
  -destination "platform=iOS Simulator,id=$DEVICE_ID" \
  -only-testing:CasaCentralTests
```

The [testing guide](docs/Testing.md) covers optional tests, PDF checks and the physical-device pilot. The [receipt](docs/ReceiptCorpus.md) and [product label](docs/ProductLabels.md) evaluations explain the datasets and how to reproduce the results. See [third-party notices](THIRD_PARTY_LICENSES/) for receipt sources.
