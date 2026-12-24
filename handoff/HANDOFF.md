# Casa Central · Product handoff

Use the [iOS transition plan](../IOS_TRANSITION.md) for the current iPhone and iPad requirements. This handoff describes the original [screen mockups](screens/README.md), [design tokens](design-tokens.md) and client PDF layouts. Where the mockups differ from the [working prototype](../README.md#workflow), follow the transition plan.

## 1. What we're building

Casa Central is a home management app for homeowners and professional organizers. The first feature is an offline inventory. Homeowners can document their own belongings. In the professional workflow, an organizer photographs each room, reviews items and receipts with the client and shares a claim-ready PDF.

- The app user controls the editable inventory for one or more homes.
- An organizer shares the PDF with a client. The client receives no access to the organizer’s records.
- Capture, labeling, receipt recognition and PDF generation must work offline.

## 2. Product decisions (settled — do not change without asking)

| Decision | Detail |
|---|---|
| Homes are the top level | The pilot calls a home a property. Client details are optional. Inventory is the first feature attached to the home. |
| Offline-first, on-device only | Keep each property on one iPhone or iPad. Store the inventory, read receipts and generate PDFs on that device. Sync and in-app backup are out of scope for v1. |
| Receipts are read automatically | When a receipt is scanned, extract **price, date, store** on-device (OCR) and pre-fill the fields. The organizer reviews/corrects. |
| Client gets the PDF only | No client accounts, logins or sharing portal. |
| No replacement cost | Do not collect or show replacement cost anywhere. The insurer handles it. Report shows purchase prices only. |
| Shoot now, label later | The camera does no naming or grouping. Photos are labelled into items afterwards (see §5). The app's word for this step is **Label** (never "sort"). |

## 3. Platform

Build Casa Central as one native SwiftUI app for iPhone and iPad. The [engineering plan](../IOS_TRANSITION.md#engineering-approach) covers storage, capture, recognition and reports.

- Follow the [local storage design](../IOS_TRANSITION.md#local-storage). Keep iCloud sync disabled in v1 and use a versioned SwiftData model compatible with future private sync.
- Store full-resolution image data on `MediaAsset` with `@Attribute(.externalStorage)`. Keep thumbnails in a rebuildable cache.
- Use Vision to read receipts and serial numbers offline.
- Generate US Letter PDFs (8.5 × 11 in) on the device.
- Use the system share sheet for AirDrop, printing, saving to Files and email when online.

## 4. Original mockup data model

For the native app, follow the [current workflow rules](../IOS_TRANSITION.md#what-should-carry-over). Omit the insurance fields shown below, support single-photo drafts and require explicit review.

```
Property
  id
  coverPhoto            (exterior photo; shown as the property's cover)
  name                  (e.g. "Nguyen residence")
  clientName, clientPhone, clientEmail
  address               (street, city, state, ZIP)
  insurer, policyNumber
  agentName, agentPhone
  inventoryStartDate, inventoryEndDate
  createdAt, updatedAt
  └── Room (many, ordered)
        id
        name            (e.g. "Bedroom 2", "Office")
        type            (Bedroom, Bathroom, Kitchen, Living Room, Dining Room,
                         Office, Family Room, Laundry, Garage, Basement, Closet,
                         Patio / Yard, Custom)
        roomPhotos[]    (wide overview shots, ordered)
        coverPhotoId    (optional; defaults to roomPhotos[0], shown as the room header)
        unlabeledPhotos[] (item photos not yet assigned to an item, in capture order)
        └── Item (many, created during Label)
              id
              photos[]  (1..N, ordered; first is the thumbnail)
              status    (needsDetails | complete)
              name
              category  (e.g. Furniture, Electronics, Appliance, Decor…)
              brand, model, serialNumber
              quantity  (default 1)
              purchasePrice (currency)
              purchaseDate
              store     ("where purchased")
              receipts[] (photo or PDF; plus extracted text/fields)
              condition (New | Good | Fair | Worn)
              notes
```

Photo references use the asset ID. SwiftData manages the original image bytes.

Derived values (compute, don't store): item counts, "needs details" counts, room and property purchase totals, unlabeled photo counts.

**Room naming rule:** when adding a room of a type that already exists, auto-number it. First Bedroom is "Bedroom" (or the user can rename it, e.g. "Primary Bedroom"); the next is "Bedroom 2", then "Bedroom 3", etc. Number = existing count of that type + 1.

## 5. Original mockup workflow

1. **Set up** — create a property (cover photo + client/insurance info), add rooms.
2. **Capture (in the home, fast, no typing)** — in each room: add room overview photos and add items (shoot everything). No naming, no grouping. There is no separate "walkthrough" mode; the app only talks about *room overview* and *items*.
3. **Label (later, anywhere)** — in each room, tap the unlabeled photos that show the same thing → "Make item". Repeat until no unlabeled photos remain. New items start as `needsDetails`.
4. **Details session (with the client and their receipts)** — go through the room's `needsDetails` items one at a time. Scan the receipt → price/date/store are pre-filled → fill brand, model/serial, quantity, condition → "Save & next item". Item becomes `complete`.
5. **Report** — generate the PDF for a property and share it.

## 6. Screens

These descriptions follow the [original mockups](screens/README.md). For native controls and navigation, use the [iPhone and iPad layouts](../IOS_TRANSITION.md#proposed-experience). All sample names, prices and dates are placeholders.

### 01 · Properties (home screen)
- Header: "Properties", count of active clients, a **"Works offline"** badge, **New property** button.
- Search field (client name or address).
- One card per property: large exterior cover photo, property name, total purchase value, address · room count · item count, and a status badge ("12 need details", or "Report ready" when nothing is outstanding).
- Bottom tab bar: **Properties** · center **camera** button (opens the camera) · **Reports**.

### 02 · Property
- Full-bleed exterior cover photo with Back and **Retake** buttons on top.
- Name, address, "Info" link (edit client/insurance info).
- Three stats: documented value, items, items needing details (highlighted).
- Rooms list with **+ Add rooms**. Each row: thumbnail (dashed placeholder if no photos yet), name, "18 items · 5 need details" / "all done" / "Not photographed yet".

### 03 · Add rooms
- Grid of room-type tiles, each showing how many already exist. Tapping a tile adds a room using the auto-numbering rule. Tap again to add another.
- "Or name your own" text field for custom rooms.
- List of rooms being added (removable chips). Primary button "Add N rooms".

### 04 · Camera
- Full-screen camera. Top: Done, current room picker, "On phone" indicator.
- Big shutter. Below it a two-way switch: **Room · N** / **Items · N** (counts of photos taken in each mode).
- Strip of recent thumbnails. Hint text: room mode "Wide shots of the whole room"; items mode "Shoot every item. Label them later."
- No naming, no item grouping, no extra prompts. Photos save immediately to the device.

### 05 · Label photos
- Grid of the room's unlabeled item photos in capture order. Tap to select (checkmark + border).
- Bottom bar: "N photos selected" + **Make item** (disabled when nothing selected). Creating an item removes those photos from the unlabeled grid and shows the new item as a chip ("Item 1 · 3 photos").
- "N left to label" counter.

### 06 · Room (`06-room.html` populated, `06a-room-empty.html` empty)
Goal: the items list gets most of the screen. No large capture cards on this page — the camera already has the Room / Items switch.

**Populated**
Two clearly separate sections: **Overview** and **Items**.
- **Cover header (~180 pt):** the room's cover photo (default: first overview shot), full-bleed, with a dark gradient. On top: back to property (left), **•••** menu (Rename, Change cover, Delete). Bottom-left: room name + "18 items · $9,870 documented" in white.
- **Overview section:** a white card (radius 16, `line` border, 20 pt side margin). Header row: house icon (accent) + "Room overview" (15/600) + "4 photos" (muted) on the right. Below it, one row of 52 pt thumbnails (cover ringed in accent, labelled "Cover"), ending in a dashed **+** tile (camera in Room mode).
- **Divider:** 8 pt full-width band (`#E9E5DC`) between the two sections.
- **Items section:** heading "Items" with "18 · $9,870" on the right. Then, in order:
  - **Unlabeled card** (only if > 0): dashed accent-soft border, a small overlapping stack of unlabeled photo thumbnails, "23 unlabeled", **Label** button → Label photos screen.
  - **Filter chips:** "All 18" / "Needs details 5" (filters the list), and a **Start details ›** link (details session) on the right. Hide the needs-details chip and link when 0.
  - **Items list:** needs-details first, with a badge; complete items show brand/receipt status and price.
- **Tab bar:** the center camera button is labelled with the room name and opens the camera for this room (Items mode, or Room mode if there are no overview shots yet).

**Empty (no photos yet)** — same layout as populated, so nothing jumps when the first photo arrives:
- Cover header area with a blank placeholder (`placeholder` bg, dashed bottom edge, faint camera icon); dark text: back, •••, room name, "No photos yet".
- Overview strip: "Overview · 0" and the + tile only (opens camera in Room mode).
- No to-do card.
- Items: dashed empty card, "No items yet" + **Add items** button (opens camera in Items mode).
- Same tab bar.
- Keep copy minimal: short labels, no instructional sentences.

Cover rule: `Room.coverPhoto` defaults to `roomPhotos[0]`; the organizer can pick another via ••• → Change cover.

### 07 · Details session
- Header: Exit, room name, "Item 1 of 5 needing details", Skip. Progress bar.
- The item's photos, name field.
- Receipt card: scan state → "Read on this phone: price, date, store — check them", "+ Another" for multiple receipts.
- Fields: purchase price, date purchased, where purchased, quantity, brand, model/serial #.
- Condition: New / Good / Fair / Worn (single choice).
- Primary button **Save & next item**.

### 08 · Item record
- Photo viewer + thumbnails + add-photo tile.
- Name, category · room · property, status badge.
- Sections: **Purchase** (price, date, store, receipt with "View"), **Identification** (brand, model, serial #, quantity), **Condition & notes**.
- Edit opens the same form as the details session.

### 09 · Build report
- Property picker.
- Warning if items still need details ("They'll appear with photos only") with a link to finish.
- Include toggles: Cover page, Room photos, Item photos, Receipts (shown with each item).
- **Generate PDF**. Notes: "made on this phone, no internet needed"; "Share by AirDrop or print anytime · email when you have signal".

### 10 · PDF page 1 — cover
- Property name (large) and generated date. No "Personal property inventory" label.
- Exterior photo.
- Three blocks in one row: **Homeowner** (name, phone, email), **Property address**, **Inventory taken** (dates, prepared by organizer + business). No insurance block.
- Summary by room table: Room · Items · Purchase total, with a Total row.
- Footer: "Purchase prices from receipts or owner records." + "Page X of Y".

### 11 · PDF room pages
- One section per room (continues across pages, with no "continued" line): room name, item count, room total.
- Room photos row.
- Item table: Photo · Item (name only) · Qty · Purchased (date) · Price · Receipt ("Yes" or "None"). Brand, condition and serial # are on the item pages, not in this table.
- Footer: "Photos and receipts for each item are on the pages after this table." + "Page X of Y".

### 12 · PDF item pages (`12-pdf-item-page-*.html`, `12b-pdf-more-photos-*.html`)
Each item gets its own pages, placed right after its room's table and in the same order as the table. There is **no receipts appendix**: receipt images print with the item's photos, and their data (store, date, price) is listed only once, under Purchase on the item's first page.

**First page: always the same layout.**
- Header: "Room · Item N of M", the item name, and the purchase price on the right.
- **Photo slot:** full content width with a 4:3 (landscape) shape, on the mat. What goes in it:
  - photo 1 is landscape → it fills the slot.
  - photo 1 is portrait and photo 2 is not portrait → photo 1 alone, centred.
  - photos 1 and 2 are both portrait → side by side at equal height.
  - the item has exactly one photo (portrait) and one receipt → photo and receipt side by side. Everything then fits on one page.
- **Below the slot, three columns:**
  - **Purchase:** price, date, store, receipt ("With photos" / "Shown above" / "None").
  - **Identification:** category, brand, model, serial #, quantity.
  - **Condition & notes.**
- Empty fields show "—". A note line names what follows, e.g. "Next pages: 4 more photos and 1 receipt, two per page".

**More-photos pages: two images per page.**
- Take the remaining photos in order, then the receipt images, two at a time.
- If both are portrait (receipts count as portrait), put them side by side at the full page height. Otherwise stack them, each in half the page height.
- Images are never cropped. When images placed together have different shapes, scale them to the same height.
- One image left over at the end gets a page to itself, as large as the page allows.
- Caption under each slot, e.g. "Photo 5 of 5 · Receipt 1 of 1". No receipt data on these pages.

**Full-resolution images:** embed every photo and receipt at its original pixel size, then scale it down to fit its box on the page. Zooming in shows full detail (serial labels, small print).
- Never crop. Fit each image inside a light mat (`bg` #F5F3EE, `divider` border, 6 pt padding).
- Do not recompress. If files get too large to email, a "Smaller file (for email)" export option can come later; the default stays full resolution.

**Dates in the PDF are MM-DD-YYYY** (e.g. 03-14-2024), everywhere: generated date, inventory dates, purchase dates.

## 7. States to handle

- Property with no rooms; room with no photos ("Not photographed yet").
- Room with unlabeled photos but no items; all photos labelled (hide the Unlabeled card).
- Item without receipt (show "None" in the room table and on the item page, "No receipt" in the app).
- Receipt OCR fails or is partial: leave fields empty, keep the image.
- Report generated while items need details: include them with photos and whatever fields exist.
- Low storage on device: warn before the camera starts.

## 8. Out of scope for v1

Cloud sync, in-app backup and restore, proprietary archives, client logins, replacement-cost estimates, client grouping, multiple organizers sharing a property, automatic photo grouping (AI), video capture.

## 9. Suggested build order

1. Home and inventory models, local SwiftData persistence and original image storage.
2. Properties → Property → Add rooms.
3. Camera (room overview / items modes).
4. Label photos → items.
5. Details session + item record + receipt scan with on-device OCR.
6. PDF generation (cover, room pages, item pages with their receipts; full-resolution images) + share.
7. Offline audit: run the whole flow in airplane mode.
