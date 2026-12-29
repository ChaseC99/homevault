# Receipt evaluation

[Expected fields](CasaCentralTests/Receipts/receipts.json) were recorded from the documents before running the Swift parser. The original 15 fixtures and their [saved text](CasaCentralTests/Receipts/receipt-text.json) work offline. The next 12 have [US labels and source links](CasaCentralTests/Receipts/us-receipts.json) and [redacted OCR excerpts](CasaCentralTests/Receipts/us-receipt-text.json). Original US documents are optional local test inputs. The app ships none of these fixtures.

## Run the tests

Run the unit tests normally for offline parser coverage. To measure all 27 originals, set `DEVICE_ID` to an available iOS simulator UDID and run the following from the repository root on macOS. The first command needs network access once.

```sh
swift scripts/prepare-us-receipts.swift
TEST_RUNNER_CASA_US_RECEIPT_OCR=1 TEST_RUNNER_CASA_RECEIPT_OCR=1 xcodebuild test \
  -project ios/CasaCentral.xcodeproj -scheme CasaCentral \
  -destination "platform=iOS Simulator,id=$DEVICE_ID" \
  -parallel-testing-enabled NO \
  -only-testing:CasaCentralTests/ReceiptCorpusTests \
  -only-testing:CasaCentralTests/ReceiptParsingTests \
  -only-testing:CasaCentralTests/RecognitionTests
```

- **Saved text** calls `ReceiptFields` with rows captured on iOS 27.3. US excerpts omit unrelated lines and replace personal details and identifiers with placeholders. They preserve the relevant OCR errors, competing dates and prices.
- **Original documents** calls `Recognition.read` and then the same parser. The two flags independently enable the US and initial sets. Tests never download anything. The four score lines count every miss, including known issues.
- **US preparation** uses [a macOS script](../scripts/prepare-us-receipts.swift) to check each public PDF against its SHA-256 digest. It preserves three native email PDFs, extracts the Walmart web order as a PDF page and renders scanned pages to PNG using PDFKit. Only the left receipt of the two side-by-side Costco purchases is used. Pages in the manifest are one-based. If a source changes, review the new document before changing its digest or labels.
- **Privacy** matters even for public filings. Original US receipts can contain contact, order and payment details. Keep `ios/CasaCentralTests/LocalUSReceipts/` out of version control and avoid sharing test bundles that include it. Remove that local folder when done with live OCR.
- **Adding a receipt** requires a unique filename and an independent check of the printed fields before measuring the parser. For redistributable documents include the source, terms and uncorrected rows. For local-only documents add the public source, checksum and a redacted test excerpt. Check for personal or payment details before committing.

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

Two stamps obscure the names on X51005361883 and X51005361950. Vision misreads the day on X51005568913 as 21 instead of 27. [ReceiptCorpusTests](CasaCentralTests/ReceiptCorpusTests.swift) tracks only those exact wrong outputs as known issues. Any other mismatch fails. Recheck on a different OS before changing the snapshots or known issues.

### Sources for the first 15 documents

- The eleven `X*.jpg` files are from Huang et al., ICDAR 2019 Robust Reading Challenge on Scanned Receipts OCR and Information Extraction (SROIE), via the [jsdnrs dataset](https://huggingface.co/datasets/jsdnrs/ICDAR2019-SROIE/tree/bffe40c26759f3376ec2b3ae9031dbba54cd587c). The filenames preserve the train split keys. The JPEGs are from the dataset viewer. The subset, row transcripts and normalized labels are local adaptations under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). See the [upstream notice](../THIRD_PARTY_LICENSES/sroie-NOTICE).
- The four US examples come from Microsoft [Document Intelligence samples](https://github.com/Azure-Samples/document-intelligence-code-samples/tree/66364dd9562934d5a55cfdc629336a691c60a219/Data) under the [MIT license](../THIRD_PARTY_LICENSES/azure-document-intelligence-LICENSE.md). The source paths are `receipt/receipt-app-like.png` (delivery app), `receipt/receipt-invoice-like.png` (emailed receipt), `invoice/sample-invoice.pdf` and `receipt/receipt.png` (electronics photo). The last file contains JPEG data and is stored as `electronics.jpg`. The files are byte-for-byte copies.
