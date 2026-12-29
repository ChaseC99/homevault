# Casa Central for iPhone and iPad

Open [CasaCentral.xcodeproj](CasaCentral.xcodeproj) in Xcode and select the **CasaCentral** scheme. Choose an iPhone or iPad simulator, then run. The project was created with Xcode 27.3 and currently targets iOS 18 or later. All app dependencies are system frameworks. Keep the repository layout intact because the project links to the report fonts, licenses and synthetic test fixtures in the parent directory.

## Try the inventory workflow

1. Choose **Add Property** on first launch. Start typing an address for Apple Maps suggestions or enter it manually. Use **Add Cover Photo** to take a photo or select several from the library. Use **Set as Cover** to choose the first photo for the property and its PDF. Swipe through exteriors in **Overview** or tap the address to open it in Maps. Tap **Properties** next to **Settings** or the property name above the room list to search, switch or add properties. Open **Overview** to edit the current property or **Settings** to edit organizer details. Both phone fields format North American numbers as you type. International numbers with other country codes and extensions keep their entered format.
2. Choose **Add Rooms** beneath the rooms or at the end of **Overview**. Enter a custom name or tap a preset repeatedly for numbered rooms. The plus badge counts rooms in this batch. The home count shows rooms already saved. Remove unwanted entries from the tray and save the batch.
3. Open a room. The header shows its item count and total value. Tap the photo tile beside the name to take or import a room photo. In **Room Photos**, swipe between photos or tap a thumbnail. Double-tap to zoom in or out. Choose **Set as Room Cover** to put a photo first. **More Actions → Convert to Item** moves that photo into **Photos to Sort** and opens **Assign Photos** with it selected. Going back leaves it in **Photos to Sort**. For new belongings, tap **Add Items**, take photos or choose **Import**, then tap **Done**.
4. Tap **Photos to Sort** to start with the first photo, or tap a thumbnail to start with that shot. Pinch a selected photo in **Assign Photos** to inspect it in place. Select other views of the same belonging. Enter a name and choose **Create Item**, or use **Add to Existing Item** and choose a record in the room. Back leaves the photos untouched. In **Photo Actions**, choose **Move to Room Photos** to put the selection in this room’s gallery, or **Move to Another Room** to keep it in Photos to Sort there. With the sidebar open, drag the large selection onto a room and choose its destination. You can also delete selected photos from **Photo Actions**. The section disappears once all photos are sorted.
5. Both actions open **Item Details** directly, as does tapping a saved item. Edits save automatically. You may clear a saved name and fill it in later. Dismiss the keyboard to reach **Done** or select the current room in the sidebar to return to the room. **Add Photos** offers the camera, photo library and any remaining **Photos to Sort**. Drag thumbnails to reorder photos. The first is the cover. Drag a thumbnail to a room in the sidebar to move just that photo to **Room Photos** or **Photos to Sort**. Confirming detaches it from the item and leaves the item and receipts in place. Open a photo to swipe, pinch to zoom, select a new cover or delete the photo with confirmation. Use **Item Actions → Remove Item** to return all photos to the room in capture order and remove the record and receipts after confirmation.
6. Choose **Add Receipt** to attach a receipt from the camera, photo library or Files. On-device text recognition starts automatically. Check the suggested store and date. If the scan differs from your entries, **Set store** and **Set date** apply the suggestions individually. Tap **Set price…** beside the receipt total to choose **Use as Unit Price** or **Divide by** the quantity only if the receipt covers this item alone. Tap **Undo** beside an applied suggestion to restore the previous value for that field. Open the thumbnail to save the original. Use **Receipt Options** to rename, read again, inspect extracted text or delete the receipt. Tap **Scan** beside Serial number to read an existing item photo, the camera or the photo library. Apply suggested serial numbers, brands and models individually. Tap **Undo** to restore a field while the scan is open. Scan-only images stay out of the inventory.
7. Tap **Category** to choose a suggestion such as **Home Fixtures / Equipment** or type your own. A short line in the editor and the room list identifies missing names, photos and prices. Expand **Purchase** or **Brand & model** to choose a field. Expanding **Condition & notes** places the cursor in Notes. In the room, use **Filter items** to find a missing name, photo, price, purchase date, receipt or serial number. Choose **Uncategorized** to find items without a category. **Order added** shows the newest items first in the room and the existing item picker. You can also sort the room by name, quantity or unit price. Unknown prices appear last.
8. Choose **Inventory Report** above the rooms, or **Generate PDF** in **Overview**. Once a property has at least one item, including a draft, choose what to include, generate a preview and save it to Files or use the system share sheet to print or send it. **Close** returns to where you were. A PDF is a client copy. It cannot restore an editable inventory.

## Camera controls

Pinch the viewfinder to zoom in or out. With VoiceOver, select the viewfinder and swipe up or down to adjust zoom. Tap a detail to focus and meter exposure where the device supports it. Use the shutter or a volume button to take a photo. The camera controls sit below the filmstrip in portrait and on the right in landscape.

The controls float over a full-screen viewfinder on iPhone and iPad. New camera photos are cropped at capture resolution to match the scene visible when you press the shutter. The app saves that frame as a high-quality JPEG without the controls. It does not keep the area outside the viewfinder. Existing images and library imports keep their original framing and file format.

When there are no photos for the current destination, the room and photo type appear above the shutter. Once there are photos, the filmstrip and count take their place. **Add Items** counts every photo still to sort, including photos from earlier sessions.

Tap a thumbnail to check the room and see the full photo. Swipe between shots and pinch or double-tap to inspect details. The trash button deletes the current photo after confirmation. Tap **Camera** to keep shooting or **Done** from the viewfinder to leave.

## Data and recovery

Each installation starts empty. The app uses a versioned SwiftData store without CloudKit. The current schema adds optional exterior positions and receipt names. Existing property covers remain available. The web prototype and the native app do not exchange records. Original images and receipt PDFs live in external SwiftData storage. A photo is counted only after a successful save. Keep the capture screen open to retry an unsaved shot. Deleting the app can remove the inventory.

The [transition plan](../IOS_TRANSITION.md) covers product decisions, report checks and the physical-device walkthrough. The app’s bundle identifier is `com.carnarolisoftware.CasaCentral`. Builds installed with the previous identifier keep their inventories in a separate app container.

## Tests

Use **Product → Test** on each device type. The UI test passes `-testInventory` to a Debug build, which uses a separate in-memory store and synthetic camera. Normal launches exercise persistent storage. The unit suite also writes original images into an isolated disk store and reopens it. Xcode results include screenshots and a 16-page sample report.

See the [product label evaluation](ProductLabels.md) for 110 serial, brand and model examples, including 50 consumer electronics labels, results and optional Vision tests.

See the [receipt evaluation](ReceiptCorpus.md) for the 77 labeled documents, results and commands to rerun Vision and the Swift parser. The 62 US retail examples have offline parser tests and optional local downloads for end-to-end OCR.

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
| Camera filmstrip | On iPhone 17e and iPad Pro 11-inch simulators with iOS 27.3, synthetic captures verified bottom controls in portrait, pinch zoom in both directions, seven landscape shots, thumbnail selection, swipe review, return to capture and the sorting count. Real optics, hardware buttons and haptics still require device checks. |
| Room photos and item details | On iPhone 18 Pro and iPad Pro 11-inch simulators running iOS 27.3, UI tests checked swiping both ways, choosing a cover, converting a photo, reopening a saved purchase and filtering by missing price. The tests use synthetic camera images. |
| Capture and labeling | On iPhone 17e and iPad Air 11-inch simulators running iOS 27.3, UI tests covered leaving Assign Photos with and without a typed name, creating an item from two photos, adding the last photo to an existing item, editing and reopening an item, removing an item, and undoing a photo deletion. Both devices also checked disabled PDF generation for empty properties and export with a partially sorted room. |
| Persistence | Disk tests checked original JPEG and PNG bytes, room membership, capture order and the V1 upgrade. A saved draft and its original survived the upgrade. Tests covered failed saves, retry, failed photo assignment, deletion of shared media and a 50-photo sequence. |
| Earlier OS | All 20 inventory tests passed on an iPhone SE simulator with iOS 18.2, including the V1 upgrade, failed creation and retry, and rollback after failed removal. UI tests ran on iOS 27.3. |
| Recognition | Vision read the merchant and total from the synthetic receipt image. The parser and multipage PDF reader ran against the web prototype’s fixtures. |
| Reports | The native layout fixture generated 16 US Letter pages. Tests checked metadata, captions, dates, order and original JPEG bytes. Separate tests covered each inclusion switch, long notes, missing prices, blank and rotated receipt pages, and explicit exclusion of an unreadable PDF. |
| Synthetic scale | On an iPhone 17e simulator, a 10-room store with 150 items, 500 photos and 25 receipts produced 396 pages. A 25-room store with 500 items, 2,000 photos and 100 receipts produced 1,402 pages. Both reopened successfully. The PDF writer reused repeated image data. |
| Build | An unsigned Release build for generic iOS completed. Signing and TestFlight submission remain pending. |

### Before an organizer pilot

- Confirm the deployment target against the organizer’s hardware, reserve the app name, and confirm the signing team and bundle identifier.
- Run the [pilot walkthrough](../IOS_TRANSITION.md#testflight-a-walkthrough) on both physical devices. Check rapid capture, rotation, denied and restored permissions, Maps suggestions and manual address entry, interruption, real HEIC originals and relaunch in airplane mode.
- Check that a volume-button press saves one photo in the live camera and that review and import restore normal button behavior. Verify lens changes, focus, exposure and shutter feedback on supported hardware. Compare objects at each edge of the viewfinder with the saved frame in portrait and landscape at several zoom levels.
- Check large text, VoiceOver, keyboard navigation, resizing during editing, and failed saves on a nearly full device.
- Compare distinct full-resolution photos and receipts on both devices. Measure memory, storage and export limits. Verify filled PDF forms, sharing, printing and opening the exported file in another app.
- Keep a populated test store for future schema upgrade tests. Collect organizer feedback before widening distribution.
