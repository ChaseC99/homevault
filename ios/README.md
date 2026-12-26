# Casa Central for iPhone and iPad

Open [CasaCentral.xcodeproj](CasaCentral.xcodeproj) in Xcode and select the **CasaCentral** scheme. Choose an iPhone or iPad simulator, then run. The project was created with Xcode 27.3 and currently targets iOS 18 or later. All app dependencies are system frameworks. Keep the repository layout intact because the project links to the report fonts, licenses and synthetic test fixtures in the parent directory.

## Try the inventory workflow

1. Choose **Add Property** on first launch. Tap the property name above the room list to switch or add properties. Search by name, address or client. The checkmark shows the active home. The picker and **Overview** show property totals. Open **Overview** to edit property details or **Settings** at the bottom left to edit organizer details.
2. Choose **Add Rooms** beneath the rooms and tap a preset repeatedly for numbered rooms or enter custom names. Remove unwanted entries from the tray and save the batch. Open a room and use **Add Overview** for the room or **Add Items** for belongings. Use **Import** on a simulator without a camera. Tap the zoom value to adjust magnification. The thumbnail count includes previously saved photos in that collection.
3. **Done** after item capture opens **Label Photos**. Tap a photo to start a draft, or select several to group them in capture order. **Move Photos** can append to an existing item, move to another room or make overviews. Open an overview and choose **Move to Item Photos** to return it to the queue. **Undo Grouping** preserves entered details. The final save returns you to the previous screen.
4. In an item, use **Choose Additional Room Photos** to append previously captured photos. Open a photo to change the cover or remove it. Undo removal before leaving the editor. The selected cover leads both the photo strip and the PDF.
5. Attach a receipt from the camera, photo library or Files. On-device text recognition starts automatically. Check the suggested store and date. Choose **Use as Unit Price** or **Divide by** the quantity only if the receipt covers this item alone. Open a receipt to save its original. **Scan Serial Number** reads a temporary close-up without adding it to the report. Existing item photos can also be read.
6. Search, filter by category and review status, or sort by name, quantity or unit price. Unknown prices appear last. **Review Items** starts with unreviewed items. Skip or save a draft to leave the item for later. **Mark as Draft** reopens a reviewed item. Editing details clears review automatically.
7. Choose **Inventory Report** above the rooms, or **Build Inventory Report** in **Overview**. Follow the outstanding photo and review links, check missing prices, then choose what to include. Generate the PDF and save it to Files or use the system share sheet to print or send it. A PDF is a client copy. It cannot restore an editable inventory.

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
