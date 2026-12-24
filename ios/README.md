# Casa Central for iPhone and iPad

Open [CasaCentral.xcodeproj](CasaCentral.xcodeproj) in Xcode and select the **CasaCentral** scheme. Choose an iPhone or iPad simulator, then run. The project was created with Xcode 27.3 and currently targets iOS 18 or later. All app dependencies are system frameworks. Keep the repository layout intact because the project links to the report fonts, licenses and synthetic test fixtures in the parent directory.

## Try the inventory workflow

1. Under **Properties**, add a property, then a room. Use **Add Overview** for the room and **Add Items** for belongings. Use **Import** on a simulator without a camera.
2. Tap a photo to start a draft. To combine photos, choose **Select**, tap them in any order and choose **Group as One Item**. The app uses capture order. **Undo Grouping** returns them to the grid and keeps any entered details.
3. Enter a price per unit and a quantity. **Save** keeps a draft. **Mark Reviewed** confirms it. Editing the item clears its review.
4. Attach a receipt from the camera, photo library or Files. Use **Read Text** to extract suggestions on device. A receipt total is never applied as a unit price. For serial numbers, read the relevant item photo.
5. Under **Reports**, choose the property and inclusion options. Generate the PDF, then save it to Files or use the system share sheet to print or send it. A PDF is a client copy. It cannot restore an editable inventory.

## Data and recovery

Each installation starts empty. The app uses a versioned SwiftData store without CloudKit. The web prototype and the native app do not exchange records. Original images and receipt PDFs live in external SwiftData storage. A photo is counted only after a successful save. Keep the capture screen open to retry an unsaved shot. Deleting the app can remove the inventory.

The [transition plan](../IOS_TRANSITION.md) covers product decisions, report checks and the physical-device walkthrough. The app target currently uses the provisional bundle identifier `com.casacentral.CasaCentral`. No team or distribution credentials are checked in.

## Tests

Use **Product → Test** on each device type. The UI test passes `-testInventory` to a Debug build, which uses a separate in-memory store and synthetic camera. Normal launches exercise persistent storage. The unit suite also writes original images into an isolated disk store and reopens it. Xcode results include screenshots and a 16-page sample report.

To reproduce the larger synthetic tests, run the following from the repository root with an available simulator UDID in `DEVICE_ID`.

```sh
TEST_RUNNER_CASA_SCALE=1 xcodebuild test \
  -project ios/CasaCentral.xcodeproj -scheme CasaCentral \
  -destination "platform=iOS Simulator,id=$DEVICE_ID" \
  -parallel-testing-enabled NO -only-testing:CasaCentralTests/ScaleTests
```

The scale tests intentionally reuse synthetic landscape and portrait images. They check record counts, totals, persistence, ordering and export pagination. They cannot predict the size, memory use or speed of a report built from thousands of distinct camera originals.

## Verification record

| Area | Evidence |
| --- | --- |
| Capture and labeling | The iPhone 17e and iPad Air 11-inch simulators on iOS 27.3 ran through property and room creation, two simulated shots, grouping in reverse selection order, undo, naming one photo and opening the generated report. |
| Persistence | A disk test reopened a store and compared original JPEG and PNG bytes, room membership and capture order. Tests covered failed saves, retry, failed grouping, deletion of shared media and a 50-photo sequence. |
| Earlier OS | On an iPhone SE simulator with iOS 18.2, the failed-save and retry regression tests passed after adding recovery for stale in-memory relationships. The UI test runner stalled on that simulator. |
| Recognition | Vision read the merchant and total from the synthetic receipt image. The parser and multipage PDF reader ran against the web prototype’s fixtures. |
| Reports | The native layout fixture generated 16 US Letter pages. Tests checked metadata, captions, dates, order and original JPEG bytes. Separate tests covered each inclusion switch, long notes, missing prices, blank and rotated receipt pages, and explicit exclusion of an unreadable PDF. |
| Synthetic scale | On an iPhone 17e simulator, a 10-room store with 150 items, 500 photos and 25 receipts produced 396 pages. A 25-room store with 500 items, 2,000 photos and 100 receipts produced 1,402 pages. Both reopened successfully. The PDF writer reused repeated image data. |
| Build | An unsigned Release build for generic iOS completed. Signing and TestFlight submission remain pending. |

### Before an organizer pilot

- Confirm the deployment target against the organizer’s hardware, reserve the app name, and confirm the signing team and bundle identifier.
- Run the [pilot walkthrough](../IOS_TRANSITION.md#testflight-a-walkthrough) on both physical devices. Check rapid capture, rotation, denied and restored permissions, outdoor GPS, interruption, real HEIC originals and relaunch in airplane mode.
- Check large text, VoiceOver, keyboard navigation, resizing during editing, and failed saves on a nearly full device.
- Compare distinct full-resolution photos and receipts on both devices. Measure memory, storage and export limits. Verify filled PDF forms, sharing, printing and opening the exported file in another app.
- Keep a populated test store for future schema upgrade tests. Collect organizer feedback before widening distribution.
