# Testing Casa Central

Use **Product → Test** on each device type. The UI tests pass `-testInventory` to a Debug build, which uses a separate in-memory store and synthetic camera. Normal launches exercise persistent storage. The unit suite also writes original images into an isolated disk store and reopens it. Xcode results include screenshots and a 16-page sample report.

See the [product label evaluation](ProductLabels.md) for 110 serial, brand and model examples, including 50 consumer electronics labels, results and optional Vision tests.

See the [receipt evaluation](ReceiptCorpus.md) for the 77 labeled documents, results and commands to rerun Vision and the Swift parser. The 62 US retail examples have offline parser tests and optional local downloads for end-to-end OCR.

The two Photo Library UI tests use a real system picker. To run them, start an isolated simulator, set `DEVICE_ID` to its UDID and run these commands from the repository root. The tests select the newest photo. The synthetic example contains both receipt and product label text.

```sh
xcrun simctl addmedia "$DEVICE_ID" CasaCentralUITests/ScanExample.png
TEST_RUNNER_CASA_SCAN_LIBRARY=1 xcodebuild test \
  -project CasaCentral.xcodeproj -scheme CasaCentral \
  -destination "platform=iOS Simulator,id=$DEVICE_ID" -parallel-testing-enabled NO \
  -only-testing:CasaCentralUITests/CasaCentralUITests/testImportedScanConfirmation \
  -only-testing:CasaCentralUITests/CasaCentralUITests/testImportedScanConfirmationInsideCamera
```

To reproduce the larger synthetic tests, run the following from the repository root with an available simulator UDID in `DEVICE_ID`.

```sh
TEST_RUNNER_CASA_SCALE=1 xcodebuild test \
  -project CasaCentral.xcodeproj -scheme CasaCentral \
  -destination "platform=iOS Simulator,id=$DEVICE_ID" \
  -parallel-testing-enabled NO -only-testing:CasaCentralTests/ScaleTests
```

The scale tests intentionally reuse synthetic landscape and portrait images. They check record counts, totals, persistence, ordering and export pagination. They cannot predict the size, memory use or speed of a report built from thousands of distinct camera originals.

## Previous verification

| Area | Evidence |
| --- | --- |
| Camera filmstrip | On iPhone 17e and iPad Pro 11-inch simulators with iOS 27.3, synthetic captures verified bottom controls in portrait, pinch zoom in both directions, seven landscape shots, thumbnail selection, swipe review, return to capture and the sorting count. Real optics, hardware buttons and haptics still require device checks. |
| Room photos and item details | On iPhone 18 Pro and iPad Pro 11-inch simulators running iOS 27.3, UI tests checked swiping both ways, choosing a cover, converting a photo, reopening a saved purchase and filtering by missing price. The tests use synthetic camera images. |
| Capture and labeling | On iPhone 17e and iPad Air 11-inch simulators running iOS 27.3, UI tests covered leaving Assign Photos with and without a typed name, creating an item from two photos, adding the last photo to an existing item, editing and reopening an item, removing an item, and undoing a photo deletion. Both devices also checked disabled PDF generation for empty properties and export with a partially sorted room. |
| Persistence | Disk tests checked original JPEG and PNG bytes, room membership, capture order and the V1 upgrade. A saved draft and its original survived the upgrade. Tests covered failed saves, retry, failed photo assignment, deletion of shared media and a 50-photo sequence. |
| Earlier OS | All 20 inventory tests passed on an iPhone SE simulator with iOS 18.2, including the V1 upgrade, failed creation and retry, and rollback after failed removal. UI tests ran on iOS 27.3. |
| Recognition | Vision read the merchant and total from the synthetic receipt image. The parser and multipage PDF reader ran against the [shared fixtures](../CasaCentralTests/Fixtures/). |
| Reports | The native layout fixture generated 16 US Letter pages. Tests checked metadata, captions, dates, order and original JPEG bytes. Separate tests covered each inclusion switch, long notes, missing prices, blank and rotated receipt pages, and explicit exclusion of an unreadable PDF. |
| Synthetic scale | On an iPhone 17e simulator, a 10-room store with 150 items, 500 photos and 25 receipts produced 396 pages. A 25-room store with 500 items, 2,000 photos and 100 receipts produced 1,402 pages. Both reopened successfully. The PDF writer reused repeated image data. |
| Build | An unsigned Release build for generic iOS completed. Signing and TestFlight submission remain pending. |

### Before an organizer pilot

- Confirm the deployment target against the organizer’s hardware, reserve the app name, and confirm the signing team and bundle identifier.
- Run the [pilot walkthrough](#pilot-walkthrough) on both physical devices. Check rapid capture, rotation, denied and restored permissions, Maps suggestions and manual address entry, interruption, real HEIC originals and relaunch in airplane mode.
- Check that a volume-button press saves one photo in the live camera and that review and import restore normal button behavior. Verify lens changes, focus, exposure and shutter feedback on supported hardware. Compare objects at each edge of the viewfinder with the saved frame in portrait and landscape at several zoom levels.
- Check large text, VoiceOver, keyboard navigation, resizing during editing, and failed saves on a nearly full device.
- Compare distinct full-resolution photos and receipts on both devices. Measure memory, storage and export limits. Verify filled PDF forms, sharing, printing and opening the exported file in another app.
- Keep a populated test store for future schema upgrade tests. Collect organizer feedback before widening distribution.

## Pilot walkthrough

Run this separately on iPhone and iPad with a sample property. After the developer verifies the steps, ask the organizer to try the task unaided and compare the result.

1. In airplane mode, create a home with a living room and two bedrooms. Confirm that the second bedroom gets its own number.
2. In the living room, take two overview shots and six item photos. Include a close-up of a serial label. Confirm **2 overviews, 6 photos to sort, 0 items**.
3. Force-quit after the app reports the last save. Reopen, zoom in on the serial, and verify all eight photos are in the same room and in order.
4. Tap photo 3 and go back. Verify all six photos remain and there are no items. Tap photo 3 again, select photo 1, enter a name and choose **Create Item**. The editor should show 1 then 3. Confirm **Remove Item** returns the grid to 1–6. Create the item again and reopen it from the room.
5. Label the other four photos individually. Expect **5 items, no photos to sort** and a return to the room. Verify the other rooms are still empty. On iPad, resize the window while editing.
6. Repeat the capture with camera access denied and then restored. For developer testing, inject a failed write and verify a clear retry path with no false success or duplicate.

After the walkthrough, record time to first photo, pauses between shots, any uncertainty about which room was active or what saved, time to label the six photos, and where the organizer reached for a missing control. Fix any lost, duplicated or misplaced evidence before expanding the pilot.

## Report checks

Run `ReportTests.layoutReference()` and inspect the 16-page `Native-report.pdf` attachment in the Xcode test results. [ReportTests.swift](../CasaCentralTests/ReportTests.swift) builds the sample inventory from [shared fixtures](../CasaCentralTests/Fixtures/). The [PDF mockups](handoff/screens/README.md) show the intended layouts.

- [ ] Check the US Letter page size (612 × 792 points), margins, [report fonts](../CasaCentral/Reports/Fonts/), MM-DD-YYYY dates, page numbering, cover columns, room summaries and totals.
- [ ] Each room table leads directly into its items in table order. Preserve the 4:3 first-page slot, portrait pairs, portrait plus receipt case, receipt-only items and two-per-page continuations. Keep every line of long notes clear of the footer.
- [ ] Preserve full image dimensions and orientation without cropping or added lossy compression. Verify the embedded 3200 × 2400 test JPEG against its original bytes and check repeated uses share one image. Test real HEIC captures separately. Retain original files and use full-size lossless conversion for report formats that need it.
- [ ] Include every selected receipt page, including rotated and blank pages. Preserve vector text and filled form values. For unreadable PDFs, identify the receipt and offer replacement or explicit exclusion.
- [ ] When cover details are enabled, preserve the organizer’s name and business in the PDF author metadata. Use **Casa Central** as the fallback when both are blank. Keep the property name in the title and filename.
- [ ] Compare extracted text, totals, page order, embedded images and rendered pages. Test all four switches independently, missing prices, incomplete drafts and unassigned photos. Open a saved copy outside Casa Central and inspect a serial number at high zoom.

## Device workloads

| Exercise | Suggested inventory per device | What to record |
| --- | --- | --- |
| First pilot | 3 rooms, 8 photos in the guided exercise, then a 50-shot walkthrough | Time to first shot, shutter-to-save time, missed shots, restart recovery and labeling errors |
| Representative home | 10 rooms, 150 items, 500 photos, 25 receipts | Time to open the property, scroll and search, peak memory, disk use, export time and PDF size |
| Large home | 25 rooms, 500 items, 2,000 photos, 100 receipts, including multipage PDFs | Sustained capture, low-space warning, cancellation, recovery and the largest report each device can finish and open |

Use varied, full-resolution photos for load tests. Repeating one small fixture understates cost. At an illustrative 3 MB per original, 2,000 photos take about 6 GB before thumbnails, receipts or exports. If one large report proves impractical, measure the failure point and review a room-by-room export option together. Preserve full quality in the default report.

## Pilot review

Before distribution, record device models, OS versions and free space. Keep sensitive inventory out of fixtures, screenshots and logs. If a build fails, preserve the installed data and test an update against the populated store. Avoid uninstalling or downgrading it.

Compare the phone and tablet walkthroughs, measured job sizes, report examples and open defects with the organizer before widening distribution.
