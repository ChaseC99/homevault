# Receipt evaluation

[Expected fields](../CasaCentralTests/Receipts/ExpectedValues/receipts.json) were recorded from the documents before running the Swift parser. The original 15 fixtures and their [saved text](../CasaCentralTests/Receipts/Fixtures/receipt-text.json) work offline. The next 12 have [US labels and source links](../CasaCentralTests/Receipts/ExpectedValues/us-receipts.json) and [redacted OCR excerpts](../CasaCentralTests/Receipts/Fixtures/us-receipt-text.json). The newest 50 have their own [labels and sources](../CasaCentralTests/Receipts/ExpectedValues/retail-receipts.json) and [redacted excerpts](../CasaCentralTests/Receipts/Fixtures/retail-receipt-text.json). Original US documents are optional local test inputs. The app ships none of these fixtures.

## Test layout

The [Receipts folder](../CasaCentralTests/Receipts/) belongs to the iOS unit test target. [ReceiptParsingTests.swift](../CasaCentralTests/Receipts/ReceiptParsingTests.swift) tests individual parsing rules. [ReceiptCorpusTests.swift](../CasaCentralTests/Receipts/ReceiptCorpusTests.swift) checks the saved text on every run and the original documents when enabled.

- [Fixtures](../CasaCentralTests/Receipts/Fixtures/) contains the 15 redistributable originals and saved text for all 77 purchases.
- [ExpectedValues](../CasaCentralTests/Receipts/ExpectedValues/) contains the independently labeled fields, source manifests and known errors.
- `LocalOriginals/` holds the optional downloads for the 62 US retail purchases. Git ignores this directory.

Xcode copies test resources into a single bundle. Keep resource filenames unique across the test target.

## Run the tests

Run the unit tests normally for offline parser coverage. To measure all 77 originals, set `DEVICE_ID` to an available iOS simulator UDID and run the following from the repository root on macOS. The two preparation commands download the retail sources. Run them once per checkout.

```sh
swift scripts/prepare-us-receipts.swift
swift scripts/prepare-us-receipts.swift --retail
TEST_RUNNER_CASA_RETAIL_OCR=1 TEST_RUNNER_CASA_US_RECEIPT_OCR=1 TEST_RUNNER_CASA_RECEIPT_OCR=1 xcodebuild test \
  -project CasaCentral.xcodeproj -scheme CasaCentral \
  -destination "platform=iOS Simulator,id=$DEVICE_ID" \
  -parallel-testing-enabled NO \
  -only-testing:CasaCentralTests/ReceiptCorpusTests \
  -only-testing:CasaCentralTests/ReceiptParsingTests \
  -only-testing:CasaCentralTests/RecognitionTests
```

- **Saved text** calls `ReceiptFields` with rows captured on iOS 27.3. US excerpts omit unrelated lines and replace personal details and identifiers with placeholders. They preserve the relevant OCR errors, competing dates and prices.
- **Original documents** calls `Recognition.read` and then the same parser. The three flags independently enable the newest 50, the prior US 12 and the original 15. Tests never download anything. Scores count every miss, including known issues. [Recorded errors](../CasaCentralTests/Receipts/ExpectedValues/receipt-known-issues.json) identify the specific wrong values or missing fields (empty strings) allowed by the test suite. A different error or a previously correct field going missing fails the test.
- **US preparation** uses [a macOS script](../scripts/prepare-us-receipts.swift) to check each public file against its SHA-256 digest. For the first US set it preserves three native email PDFs, extracts the Walmart web order as a PDF page and renders scanned pages to PNG using PDFKit. Only the left receipt of the two side-by-side Costco purchases is used. Pages in the manifest are one-based. If a source changes, review the new document before changing its digest or labels.
- **Privacy** matters even for public filings. Original US receipts can contain contact, order and payment details. Keep `CasaCentralTests/Receipts/LocalOriginals/` out of version control and avoid sharing test bundles that include it. Remove that local folder when done with live OCR.
- **Adding a receipt** requires a unique filename and an independent check of the printed fields before measuring the parser. For redistributable documents include the source, terms and uncorrected rows. For local-only documents add the public source, checksum and a redacted test excerpt. Check for personal or payment details before committing.

## Additional 50 US purchases

The [manifest](../CasaCentralTests/Receipts/ExpectedValues/retail-receipts.json) contains 39 store receipts, five printed emails, three web orders and three invoices from 41 merchants. Of these, 44 purchases are from 36 merchants outside the original six US chains. The photos lean toward grocery stores. The receipts also cover electronics, office supplies, auto parts, hardware, furniture and other purchases.

The 36 photos are original JPEG and WebP contributions to [Open Prices](https://huggingface.co/datasets/openfoodfacts/open-prices). See the [attribution and license notice](../THIRD_PARTY_LICENSES/open-prices-NOTICE.md). The other 14 purchases come from public grant and municipal records, including [Staples orders](https://www.matchinggrants.org/district/pdf/doc4996-27416.pdf#page=4) and a [Best Buy confirmation](https://www.stwa.org/documents/1553/042721_packet.pdf#page=143). The preparation script keeps native PDF text and renders scanned pages as PNG. A digest applies to the full source file, so multiple pages of the same packet share a digest.

Each purchase has an independently transcribed store, order or transaction date and total in cents. The printed receipt takes precedence over amounts or dates entered by contributors. For Stop & Shop the clearer payment timestamp supports January 5, 2026. For IKEA the year-first reading of `26/01/19` agrees with the source record. Neither decision uses the parser output.

### Measurement

Before tuning, 10 receipts from merchants absent from the other 40 were set aside. The split samples seven photos and three public-record pages from retailers appearing once in this batch. The manifest records the split. Both rounds ran through the iOS 27.3 simulator with the same source documents and labels.

| Stage | Store | Date | Total | All fields | Complete receipts |
| --- | ---: | ---: | ---: | ---: | ---: |
| Before (`fd95c16`), all 50 | 14/50 | 40/50 | 24/50 | 78/150 | 6/50 |
| After tuning on 40, development only | 39/40 | 37/40 | 37/40 | 113/120 | 34/40 |
| First evaluation on the 10 held back | 4/10 | 8/10 | 6/10 | 18/30 | 2/10 |
| Final, all 50 | 49/50 | 45/50 | 47/50 | 141/150 | 41/50 |

The initial score on the 10 held back was 17/30 fields and 2/10 complete. The first round improved one total on that subset. Subsequent work used those misses too. The final results of 34/40 and 7/10 complete are regression scores. A new batch is needed to estimate accuracy on unseen receipts.

| Format | Complete before | Complete after |
| --- | ---: | ---: |
| Store | 6/39 | 32/39 |
| Email | 0/5 | 5/5 |
| Web | 0/3 | 2/3 |
| Invoice | 0/3 | 2/3 |

Vision sometimes returned just a few fragments from large WebP photos. Decoding these with ImageIO at up to 1,800 pixels on the longest edge recovered more lines. The parser now recognizes split headers, issuing domains and some additional retailer names. It distinguishes register balances from partial card charges, favors order totals over intermediate amounts and checks the arithmetic of stacked invoice prices. For example, a Fred Meyer receipt shows $70.00 cash plus a $3.90 card payment. The purchase total is $73.90.

Nine receipts still miss one field each. Five dates are unclear or missing in the extracted text (Stop & Shop, Target, Sam's Club, H-E-B and IKEA). Three totals cannot be established reliably (Albertsons, Castro Valley Natural Grocery and Sprouts). The Signaworks invoice lacks a usable merchant header in its PDF text. The tests retain these failures to show where another OCR pass or manual review may help.

## US retailers

Each retailer has two documents. This set contains six register receipts, four printed emails and two web order summaries. Label the retailer issuing the order, the purchase or order date, and the full transaction total in cents. A shipment date, print date, individual payment or savings amount can differ. Compare store names without regard to case, using the brand names in the manifest. For example, Amazon.com maps to Amazon.

| Retailer | First example | Second example |
| --- | --- | --- |
| The Home Depot | Register slip with a slogan above the sale | Email with an estimated delivery window |
| Lowe's | Multipage Gmail order with split charges | Tilted register slip |
| Target | Small electronics slip on a full scan | Household purchase with a graphic logo |
| Walmart | Highlighted register receipt | Order with savings and total in separate columns |
| Costco | Warehouse slip with a damaged total | Forwarded order confirmation |
| Amazon | Scanned confirmation email | Web order with a later card charge |

Both versions ran on the same 12 original documents on an iPhone 18 Pro simulator with iOS 27.3.

| Version | Store | Purchase date | Total | All three |
| --- | ---: | ---: | ---: | ---: |
| Before US changes (`0f6c2aa`) | 2/12 | 8/12 | 8/12 | 1/12 |
| After US changes | 12/12 | 12/12 | 12/12 | 12/12 |

The last three examples in the manifest were set aside during the first round. The intermediate parser matched 7 of their 9 fields on the initial OCR text. It missed the Lowe's total and the Target merchant. Subsequent work used these examples too, so the final numbers measure regression coverage. Use fresh samples to estimate performance on unseen receipts.

Vision now retries a small, isolated block of text when the first pass lacks a date or total. This recovered the Target electronics date and total and the Lowe's total. The retry uses the detected bounds with padding and must recover a missing value without changing any previously extracted field. The original attachment stays intact.

## First 15 documents

Store names use the merchant header, including legal suffixes where printed. For the IKEA Cheras receipt this means the issuing company, IKANO HANDEL SDN BHD. Ignore casing, outer punctuation and registration numbers when labeling. Tests compare the resulting store name case-insensitively. Dates use YYYY-MM-DD. Ambiguous numeric dates default to month-first unless the receipt indicates Malaysia. Totals are the final purchase amount in hundredths of the document's currency, including tax and rounding. There is no currency conversion. The invoice lists $110 in current charges and $500 carried forward, so its expected total is 11000.

The same 15 originals ran through both versions on an iPhone 18 Pro simulator with iOS 27.3. The first 12 examples were used to iterate. The last three were evaluated after tuning, and all nine fields matched. This is a small regression set weighted toward Malaysian shop receipts and a single US sample vendor. It cannot estimate accuracy for all stores or camera conditions.

| Version | Store | Purchase date | Total | All three |
| --- | ---: | ---: | ---: | ---: |
| Original at `5268cc9` | 8/15 | 5/15 | 1/15 | 1/15 |
| Revised | 13/15 | 14/15 | 15/15 | 12/15 |

Two stamps obscure the names on X51005361883 and X51005361950. Vision misreads the day on X51005568913 as 21 instead of 27. [ReceiptCorpusTests](../CasaCentralTests/Receipts/ReceiptCorpusTests.swift) tracks only those exact wrong outputs as known issues. Any other mismatch fails. Recheck on a different OS before changing the snapshots or known issues.

### Sources for the first 15 documents

- The eleven `X*.jpg` files are from Huang et al., ICDAR 2019 Robust Reading Challenge on Scanned Receipts OCR and Information Extraction (SROIE), via the [jsdnrs dataset](https://huggingface.co/datasets/jsdnrs/ICDAR2019-SROIE/tree/bffe40c26759f3376ec2b3ae9031dbba54cd587c). The filenames preserve the train split keys. The JPEGs are from the dataset viewer. The subset, row transcripts and normalized labels are local adaptations under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). See the [upstream notice](../THIRD_PARTY_LICENSES/sroie-NOTICE).
- The four US examples come from Microsoft [Document Intelligence samples](https://github.com/Azure-Samples/document-intelligence-code-samples/tree/66364dd9562934d5a55cfdc629336a691c60a219/Data) under the [MIT license](../THIRD_PARTY_LICENSES/azure-document-intelligence-LICENSE.md). The source paths are `receipt/receipt-app-like.png` (delivery app), `receipt/receipt-invoice-like.png` (emailed receipt), `invoice/sample-invoice.pdf` and `receipt/receipt.png` (electronics photo). The last file contains JPEG data and is stored as `electronics.jpg`. The files are byte-for-byte copies.
