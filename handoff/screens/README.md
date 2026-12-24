# Casa Central · Screen and PDF mockups

Use screens 01–09 to understand the organizer’s tasks and the content on each screen. Follow the [iOS transition plan](../../IOS_TRANSITION.md#proposed-experience) for native iPhone and iPad layouts. Pages 10–12b show the client PDF design to preserve in Casa Central. See the [report checks](../../IOS_TRANSITION.md#report-acceptance) for export requirements.

- Phone screens are 390×844 pt (item record is shown scrolled, 390×1180). PDF pages are 612×792 pt (US letter).
- Styles are inline, so sizes, colors and spacing can be read straight from each element.
- The files were made for a design tool. They load a `support.js` runtime that isn't included, so they won't render correctly if opened in a browser on their own.
  - `{{ ... }}` placeholders, `<sc-for>` / `<sc-if>` tags and the `class Component` script drive the clickable prototype. Treat them as repeated rows and conditional states.
- Grey boxes stand in for photos.
- All names, addresses, prices and dates are sample data.

| File | Screen |
|---|---|
| 01-properties.html | Properties (home) |
| 02-property.html | Property cover + rooms |
| 03-add-rooms.html | Add rooms (auto-numbered) |
| 04-camera.html | Camera (room overview / items) |
| 05-label-photos.html | Label photos (make items) |
| 06-room.html | Room (populated: cover, Overview / Items sections) |
| 06a-room-empty.html | Room (empty, nothing photographed yet) |
| 07-details-session.html | Details session with client + receipts |
| 08-item-record.html | Item record |
| 09-build-report.html | Build report |
| 10-pdf-cover-page.html | PDF cover page |
| 11-pdf-room-page.html | PDF room page |
| 12-pdf-item-page-1-landscape.html | PDF item page, landscape photo 1 |
| 12-pdf-item-page-1-portrait.html | PDF item page, one portrait centred |
| 12-pdf-item-page-2-portraits.html | PDF item page, two portraits side by side |
| 12-pdf-item-page-portrait-receipt.html | PDF item page, portrait + receipt (item fits on one page) |
| 12b-pdf-more-photos-landscape.html | PDF more photos, two landscape stacked |
| 12b-pdf-more-photos-side-by-side.html | PDF more photos, portrait + receipt side by side |
