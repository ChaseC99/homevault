# Casa Central · Native iPhone and iPad transition

Casa Central is a home management app for homeowners and professional organizers. **Inventory is the first feature.** The person using the app controls the editable inventory for each home. An organizer can share a PDF with a client.

**Can the organizer photograph a room quickly, come back later and label every photo with confidence?** Test that workflow first in a single SwiftUI app for **iPhone and iPad**. Keep building the rest of the inventory workflow during the pilot.

[Milestones](#delivery-plan) · [Pilot walkthrough](#testflight-a-walkthrough) · [Device layouts](#proposed-experience) · [Workflow rules](#what-should-carry-over) · [Engineering](#engineering-approach) · [Storage](#local-storage) · [PDF checks](#report-acceptance) · [Rollout](#validation-and-rollout)

## Decisions

| Decision | Effect on the project |
| --- | --- |
| Start fresh | The PWA contains only test data. The native app starts empty. Skip the IndexedDB exporter, importer and migration rehearsal. |
| Support both devices from the first build | Test each milestone independently on a phone and a tablet. Both devices will eventually support the entire job. |
| Keep each home on one device in v1 | Choose the working device at the start of a job. Use local SwiftData with iCloud sync off. No sign-in, developer-hosted database or editable handoff between devices. |
| Redesign around native Apple controls | Preserve tasks and business rules. Replace the PWA's custom navigation and controls with standard system components. |
| Keep the existing PDF design | Preserve the client-facing layout, full-resolution images and receipt pages. Redesign only the app interface. |
| Defer in-app backup and restore | A PDF cannot restore an editable inventory. No custom archive format. JSON import and export can be considered separately later. |
| Pilot before wider release | Measure the organizer's experience in a real workflow before investing in public distribution. |

## Delivery plan

**AI builds continuously. Each milestone describes a workflow the running app must demonstrate.** Build a small change, run the relevant tests, fix failures and continue with the next available task. Prioritize reliable photo capture and labeling so the organizer can try it while the rest of the app takes shape.

| Milestone | Build | Demonstrate |
| --- | --- | --- |
| 1. Save a photo offline | Create the universal Xcode project, versioned SwiftData store and image models. Build navigation, home and room setup, camera capture and photo import. | Save an original, quit, reopen offline and verify its bytes, room and position. Run in compact and wide layouts. |
| 2. Capture and label a room | Separate overview and item photos. Add zoom, thumbnails, single-photo naming, grouping, undo and draft autosave. | Run the [pilot walkthrough](#testflight-a-walkthrough) on iPhone and iPad. Preserve this build as the first TestFlight candidate. |
| 3. Manage inventory | Complete property setup, location, covers, item editing, moves, search, filters, review, deletion and totals. | Two units at $380 total $760. Moving an item preserves its receipts. Undo, failed saves and deletion leave unrelated data intact. |
| 4. Review receipts and serial numbers | Add on-device text recognition, multipage PDF import and preview. Present suggestions for review. | Failed recognition preserves the original. Late results leave manual edits intact. |
| 5. Deliver the client report | Reproduce the existing PDF design, inclusion options, preview, Save to Files, print and share. | Create a home offline, capture, label, review a receipt, then export and open the report. Compare the result with the [PDF checks](#report-acceptance). |
| 6. Validate for wider release | Test realistic inventories on both device types, fix defects and repeat affected workflows. | Record recovery, memory use and export results for the [proposed workloads](#proposed-workloads). Review the organizer’s feedback and measured limits before deciding how to distribute the app. |

**Keep independent work moving.** Use the existing TypeScript rules, synthetic receipts and 16-page report as inputs for Swift tests. Once the inventory model is stable, test recognition and PDF generation independently of camera access. Use SwiftUI previews and the simulator to check both layouts.

**Track verification separately.** At each milestone, record what passed in the simulator, what passed on physical devices and what remains unverified. If hardware, signing or external review is pending, record the gap and continue with work that does not depend on it. Submit the capture pilot once the walkthrough, signing and release checks pass. Keep that build available while integrating the remaining features.

### TestFlight A walkthrough

Run this separately on iPhone and iPad with a sample property. After the developer verifies the steps, ask the organizer to try the task unaided and compare the result.

1. In airplane mode, create a home with a living room and two bedrooms. Confirm that the second bedroom gets its own number.
2. In the living room, take two overview shots and six item photos. Include a close-up of a serial label. Confirm **2 overviews, 6 photos to sort, 0 items**.
3. Force-quit after the app reports the last save. Reopen, zoom in on the serial, and verify all eight photos are in the same room and in order.
4. Tap photo 3 and go back. Verify all six photos remain and there are no items. Tap photo 3 again, select photo 1, enter a name and choose **Create Item**. The editor should show 1 then 3. Confirm **Remove Item** returns the grid to 1–6. Create the item again and reopen it from the room.
5. Label the other four photos individually. Expect **5 items, no photos to sort** and a return to the room. Verify the other rooms are still empty. On iPad, resize the window while editing.
6. Repeat the capture with camera access denied and then restored. For developer testing, inject a failed write and verify a clear retry path with no false success or duplicate.

**After A**, record time to first photo, pauses between shots, any uncertainty about which room was active or what saved, time to label the six photos, and where the organizer reached for a missing control. Fix any lost, duplicated or misplaced evidence before expanding the pilot.

## Proposed experience

The organizer picks a device for a home, captures the rooms without typing, labels the photos later, reviews details with the client and shares a PDF. Explain the choice once when creating the first property with **“Properties don’t sync between devices.”** Keep core work usable in airplane mode.

| Task | iPhone or narrow window | Wide iPad window |
| --- | --- | --- |
| Find a property | Tap the property name above the room list to search or add properties in a sheet. Open Overview to edit the property. | The sidebar title opens a searchable popover. Select a home to see Overview, Inventory Report and its rooms. |
| Work in a room | The header groups the room photo tile, name, item count, value and Add Items. Photos to Sort appears above the item list when needed. | Keep the room list visible while browsing room photos or editing items. Keep search, filters and sorting beside Items. |
| Capture | Full-screen viewfinder, room name, zoom, last shot, count, shutter and Done. | Use the available preview area, with controls reachable in landscape and portrait. Keep the room in view. |
| Label and edit | Open Photos to Sort in Assign Photos. Creating or choosing an item opens Item Details. Back returns to the room. | Keep the property sidebar alongside the room and its item editor. |
| Review and share | Open Inventory Report from the selected home's room list, choose options, then preview and share. | Open Inventory Report from the sidebar. Show options alongside the generated preview. Mark the preview stale after options or inventory change. |

Use system typography, colors, SF Symbols, native search, menus and confirmation dialogs. Keep the property picker in the top bar and Settings pinned below the room list. Show property totals in the picker and Overview. Keep Add Rooms at the end of the list and capture items and overviews from inside each room. Use [adaptive navigation](https://developer.apple.com/documentation/swiftui/navigationsplitview) so resizing a window keeps the same room, selection and draft. Validate light and dark appearance, large text, VoiceOver labels and keyboard navigation.

## What should carry over

Use the working [PWA](README.md#workflow) at `e3c678e` and its tests for behavior. Treat the [screen references](handoff/screens/README.md) as examples of content and states. Where the older [handoff](handoff/HANDOFF.md) differs, follow the working flow unless we agree to change it.

| Workflow | Behavior to preserve | Reference |
| --- | --- | --- |
| Setup | A home can have an exterior photo, address, walkthrough dates and optional client details. Offer Maps address suggestions, allow manual entry offline and open the saved address in Maps. Omit insurance fields. Keep organizer details available for reports. | [Setup](src/components/Setup.tsx) |
| Rooms | Add numbered presets or custom rooms in order. Change the cover, rename, search, filter and sort. Confirm deletion by name and preserve files still used elsewhere. | [Inventory journeys](tests/e2e/inventory.spec.ts) |
| Camera | Start room capture from the current room. Offer the camera wherever photos can be imported. Separate overview and item capture. Save each shot immediately. Photos to Sort contribute no item or dollar value. | [Capture](src/components/Capture.tsx) |
| Label | Select photos in Assign Photos. Only **Create Item** with a name or **Add to Existing Item** assigns them. Confirm **Remove Item** before removing the record and its receipts and returning the photos to the room in capture order. Undoing an append keeps the existing item. | [Labeling tests](tests/e2e/sorting.spec.ts) |
| Item details | Require a name at creation. Autosave valid edits and retain invalid edits for correction. Show saved values in expandable groups and let the organizer filter by missing details. Support adding photos, category suggestions, cover changes and moves with receipts between rooms in the same property. | [Editor](ios/CasaCentral/Inventory/ItemEditor.swift) |
| Money | Store USD cents per unit and multiply once by quantity. An unknown price differs from zero. Include recorded draft values. An inventory is ready when it has items and no photos await sorting. | [Model tests](ios/CasaCentralTests/EditingTests.swift) |
| Receipts and serials | Keep originals and text even if recognition fails. Offer suggestions for human review. Never infer a unit price from a total. Support multipage PDF preview and retry. | [Parsing](src/lib/receipt-parser.ts) · [Workflow tests](tests/e2e/workflow.spec.ts) |
| Reports | Enable PDF generation once the home has an item, including a draft. Keep capture and editing in the room. Cover, room overview photos, item and unassigned photos, and receipts are independent options. Include recorded details on partial items. Print unassigned photos after that room's items when enabled. | [Report builder](src/components/Reports.tsx) · [PDF tests](tests/report.test.ts) |

Retire the web-specific installation, cache checks, update prompts and storage persistence requests in the native app. Keep a visible build number, local storage status and actionable low-space warnings.

## Engineering approach

Use **Casa Central** for the app’s display name, permission prompts and TestFlight materials. Create the universal project at `ios/CasaCentral.xcodeproj` with `CasaCentral` as the target, scheme and Swift module. Add `CasaCentralTests` and `CasaCentralUITests`. Group code by workflow and share domain rules, storage, capture, recognition and report generation across layouts.

Keep the [web prototype](README.md#web-prototype) runnable with its existing branding, storage keys and URL during the pilot. The local project folder is `casa-central`. The GitHub repository and [Pages workflow](.github/workflows/deploy.yml) stay in place. Every push to `main` currently deploys the web app.

| Area | Proposed implementation | Check before relying on it |
| --- | --- | --- |
| Inventory | Use the [local SwiftData model](#local-storage). Store calendar dates without time-zone conversion. Derive totals and readiness. | Reopen a populated store after a schema upgrade. Equal capture timestamps must preserve order. |
| User interface | Keep selection and draft state close to the relevant views. Use stable record IDs across compact and wide navigation. Serialize writes so an older autosave cannot undo a later explicit save. | Resize or navigate during a save. A failed save leaves the draft editable, including after an attempted sidebar change. |
| Media | Use SwiftData [external storage](https://developer.apple.com/documentation/swiftdata/schema/attribute/option/externalstorage) for image bytes. Generate replaceable thumbnails with Image I/O and load them on demand. | Clear the thumbnail cache and rebuild it. Measure memory while scrolling a gallery and exporting full-size images. |
| Capture | Use [AVFoundation](https://developer.apple.com/documentation/avfoundation/photo-capture) for stills, PhotosPicker for library imports and Files for documents. Ask for access at point of use. | Check focus on a real serial label, orientation, zoom, permission denial, interruption and partial import retry on both device types. |
| Recognition | Use [Vision](https://developer.apple.com/documentation/vision/recognizing-text-in-images) locally. Extract embedded PDF text where usable, otherwise recognize pages individually. Port the receipt and serial parsing rules to Swift. | Delayed results cannot overwrite manual edits. Failed reads leave the original available. |
| Reports | Plan the page order from a saved inventory snapshot. Render to a temporary file with Core Graphics, preview with PDFKit and use the system share sheet. Keep large work off the main thread. | Verify the finished file before sharing. Cancellation or a storage failure leaves the inventory intact and removes partial output. |

## Local storage

Use one versioned SwiftData store per installation. Create the container in one place with `ModelConfiguration(cloudKitDatabase: .none)`. Keep iCloud and CloudKit capabilities off in v1. [System device backups](https://developer.apple.com/documentation/foundation/optimizing-your-app-s-data-for-icloud-backup) are a separate user setting.

### What belongs to a home

- **Home** is the top-level record. The pilot UI calls it a property. A homeowner can start with one home and skip client details. Organizers can manage several. Future warranties, maintenance history, projects, documents and service providers can link directly to a home. Add those models only when the features ship.
- **Inventory** belongs to the home through rooms and items. An item can have receipts. Keep receipt text and recognition results separate from the original attachment. A room can have photographs before it has any items.
- **MediaAsset** belongs to one home. Store a stable UUID, content type, capture time, dimensions and the original image bytes in `@Attribute(.externalStorage) var originalData: Data?`. This covers exterior photos, room overviews, item photos and receipt images. Preserve original quality and let SwiftData manage the backing files. Keep file paths out of the model.
- **Photo assignments** link an asset to its role and display position. Keep capture sequence separate from display order. Grouping, moving, undoing or selecting a cover changes references without copying the image. Enforce same-home links on every write.
- **Thumbnails** live in Caches, keyed by asset ID and size. Rebuild them from originals as needed. Load full image data only for tasks that need it, such as zoom, recognition or export. Render report PDFs to temporary storage.

### How to save a photograph safely

1. Reserve the capture ID, room, role and sequence at shutter time. Validate the original image. Serialize saves so rapid shots retain their intended order.
2. Insert the asset, original data and assignment in one dedicated SwiftData context. Explicitly save before incrementing the saved count. Generate thumbnails after success.
3. If the save fails, roll back that operation, keep the pending image available for retry and check its ID before retrying. On relaunch verify saved assets and report missing originals. A failed store read must never look like an empty home.
4. Delete an asset through SwiftData only after confirming no remaining reference, undo operation or active export needs it. Never manipulate SwiftData’s backing files directly.
5. Test interrupted saves, rapid capture, low storage, duplicate retries, relaunch and deletion with shared images. Run the [500- and 2,000-photo workloads](#proposed-workloads) on both device types.

A local Mac check saved a sample JPEG and PNG, then reopened the store in a separate process. Both originals matched byte for byte and retained their home relationship. Capture performance and memory use on iPhone and iPad still need measurement.

### Preparing for optional iCloud sync

Follow [Apple’s SwiftData schema guidance](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices) from the first version.

- Give records stable UUIDs. Supply defaults or make attributes optional. Use optional relationships with explicit inverses. Validate required associations in the app and tolerate temporarily incomplete relationships when reading.
- Avoid uniqueness constraints and the `.deny` delete rule. Persist ordering values and use the UUID to break ties deterministically. Version the schema and test migrations with populated stores and original images.
- Keep storage configuration out of views. The first build must work in airplane mode without an iCloud account.

**Later**, target the [user’s private CloudKit database](https://developer.apple.com/documentation/cloudkit/ckcontainer/privateclouddatabase) for their own iPhone, iPad and potentially Mac. Before activation, validate the CloudKit schema and test enabling sync on devices that already hold inventories. Cover duplicate prevention, conflicting edits, propagated deletions, account changes, exhausted quota and images arriving after item records. Warn before exporting a report with missing evidence.

## Report acceptance

The report is a client deliverable. Compare it to [the existing generator](src/lib/report.ts), [media handling](src/lib/report-media.ts) and [report tests](tests/report.test.ts). Use the same [synthetic files](tests/fixtures/) in both apps. Run `npm test` to regenerate the 16-page example in `artifacts/report-layouts.pdf` and the rotation example in `artifacts/report-orientation.pdf`.

- [ ] Match US Letter at 612 × 792 points, margins, fonts, dates in MM-DD-YYYY, page numbering, three cover columns, room summaries and totals. Reuse [report fonts](public/fonts/) with the [Inter license](public/fonts/Inter-LICENSE.txt) and [Space Grotesk license](THIRD_PARTY_LICENSES/space-grotesk-OFL.txt).
- [ ] Each room table leads directly into its items in table order. Preserve the 4:3 first-page slot, portrait pairs, portrait plus receipt case, receipt-only items and two-per-page continuations. Keep every line of long notes clear of the footer.
- [ ] Preserve full image dimensions and orientation without cropping or added lossy compression. Verify the embedded 3200 × 2400 test JPEG against its original bytes and check repeated uses share one image. Test real HEIC captures separately. Retain original files and use full-size lossless conversion for report formats that need it.
- [ ] Include every selected receipt page, including rotated and blank pages. Preserve vector text and filled form values. For unreadable PDFs, identify the receipt and offer replacement or explicit exclusion.
- [ ] Preserve the organizer’s name and business in the PDF author metadata. Use **Casa Central** as the fallback when both are blank. Keep the property name in the title and filename.
- [ ] Compare extracted text, totals, page order, embedded images and rendered pages. Test all four switches independently, missing prices, incomplete drafts and unassigned photos. Open a saved copy outside Casa Central and inspect a serial number at high zoom.

The earlier Mac feasibility check preserved one JPEG, kept both sample receipt pages readable and recognized the sample receipt text. Repeat those checks on device. The Mac result gives no performance guarantee for a full home.

## Validation and rollout

### Proposed workloads

Actual home size and the oldest devices are unknown. These are starting points for measurement. Set supported limits from observations, and keep the minimum OS open until we know which devices the organizer can test.

| Exercise | Suggested inventory per device | What to record |
| --- | --- | --- |
| First pilot | 3 rooms, 8 photos in the guided exercise, then a 50-shot walkthrough | Time to first shot, shutter-to-save time, missed shots, restart recovery and labeling errors |
| Representative home | 10 rooms, 150 items, 500 photos, 25 receipts | Time to open the property, scroll and search, peak memory, disk use, export time and PDF size |
| Large home | 25 rooms, 500 items, 2,000 photos, 100 receipts, including multipage PDFs | Sustained capture, low-space warning, cancellation, recovery and the largest report each device can finish and open |

Use varied, full-resolution photos for load tests. Repeating one small fixture understates cost. At an illustrative 3 MB per original, 2,000 photos take about 6 GB before thumbnails, receipts or exports. If one large report proves impractical, measure the failure point and review a room-by-room export option together. Preserve full quality in the default report.

### Release checklist

- [ ] **At setup** check the availability of **Casa Central** in App Store Connect, confirm the signing team and choose a stable bundle ID. Identify a real phone and tablet for testing. Record OS versions and free space. Keep sensitive inventory out of fixtures, screenshots and logs.
- [ ] **Before each submission** run Swift unit and UI tests for the delivered workflows. Use deterministic camera and OCR test inputs in automation, then exercise real capture, offline recognition where applicable, interrupted saves, window resizing and upgrades on physical devices. Retain an older populated test store for migration checks.
- [ ] **For the organizer** distribute privately. If the organizer is an external tester, create the internal group first, then an external group, supply beta review notes and invite by email after [Apple’s first external build review](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/). Replace the build before [it expires](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/).
- [ ] **If a build fails** pause new testing on that build. Preserve the installed data and issue an update with a tested repair. Avoid uninstalling or downgrading a populated store. The PWA remains available for comparison, with no access to native records.
- [ ] **At the pilot review** compare the two device walkthroughs, measured job sizes, report examples and open defects. Decide how to distribute the next release. Leave the PWA and its hosting unchanged until that decision.

## Where to start

Build the smallest working path from an empty property to a saved photo that survives relaunch. Use SwiftUI previews to inspect the room when empty, with photos to sort, and partially sorted on both devices. Walk through the shutter, Done, Create Item and Add to Existing Item actions in the running app and adjust control placement from that review.
