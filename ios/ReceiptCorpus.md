# Receipt evaluation

[Expected fields](CasaCentralTests/Receipts/receipts.json) were recorded from the documents before running the Swift parser. All originals and [saved text](CasaCentralTests/Receipts/receipt-text.json) live in the test target and work offline. The app ships none of these fixtures.

## Run the tests

From the repository root, set `DEVICE_ID` to an available iOS simulator UDID. This runs both the frozen-text and original-document evaluations plus focused edge cases.

```sh
TEST_RUNNER_CASA_RECEIPT_OCR=1 xcodebuild test \
  -project ios/CasaCentral.xcodeproj -scheme CasaCentral \
  -destination "platform=iOS Simulator,id=$DEVICE_ID" \
  -parallel-testing-enabled NO \
  -only-testing:CasaCentralTests/ReceiptCorpusTests \
  -only-testing:CasaCentralTests/ReceiptParsingTests \
  -only-testing:CasaCentralTests/RecognitionTests
```

- **Saved text** runs by default. It joins the uncorrected rows captured on iOS 27.3 and calls `ReceiptFields`. The text includes the new layout step. This isolates parser changes from differences across Vision releases.
- **Originals** runs with the flag above. It calls the app's `Recognition.read` on each file, including the embedded-text PDF, and feeds the output to the same parser. Look for the two score lines in the test log. Every missed field counts against the score, including Swift Testing's known issues.
- **Adding a receipt** requires a redistributable original with a unique filename, its source and terms, one entry in each JSON file and an independent check against the original. Save the lines returned by `Recognition.read` verbatim, including errors. Keep the expected fields independent of OCR output. Check for personal or payment information before including a file.

## Labels and results

Store names use the merchant header, including legal suffixes where printed. For the IKEA Cheras receipt this means the issuing company, IKANO HANDEL SDN BHD. Ignore casing, outer punctuation and registration numbers when labeling. Tests compare the resulting store name case-insensitively. Dates use YYYY-MM-DD. Ambiguous numeric dates default to month-first unless the receipt indicates Malaysia. Totals are the final purchase amount in hundredths of the document's currency, including tax and rounding. There is no currency conversion. The invoice lists $110 in current charges and $500 carried forward, so its expected total is 11000.

The same 15 originals ran through both versions on an iPhone 18 Pro simulator with iOS 27.3. The first 12 examples were used to iterate. The last three were evaluated after tuning, and all nine fields matched. This is a small regression set weighted toward Malaysian shop receipts and a single US sample vendor. It cannot estimate accuracy for all stores or camera conditions.

| Version | Store | Purchase date | Total | All three |
| --- | ---: | ---: | ---: | ---: |
| Original at `5268cc9` | 8/15 | 5/15 | 1/15 | 1/15 |
| Revised | 13/15 | 14/15 | 15/15 | 12/15 |

Two stamps obscure the names on X51005361883 and X51005361950. Vision misreads the day on X51005568913 as 21 instead of 27. [ReceiptCorpusTests](CasaCentralTests/ReceiptCorpusTests.swift) tracks only those exact wrong outputs as known issues. Any other mismatch fails. Recheck on a different OS before changing the snapshots or known issues.

## Sources

- The eleven `X*.jpg` files are from Huang et al., ICDAR 2019 Robust Reading Challenge on Scanned Receipts OCR and Information Extraction (SROIE), via the [jsdnrs dataset](https://huggingface.co/datasets/jsdnrs/ICDAR2019-SROIE/tree/bffe40c26759f3376ec2b3ae9031dbba54cd587c). The filenames preserve the train split keys. The JPEGs are from the dataset viewer. The subset, row transcripts and normalized labels are local adaptations under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). See the [upstream notice](../THIRD_PARTY_LICENSES/sroie-NOTICE).
- The four US examples come from Microsoft [Document Intelligence samples](https://github.com/Azure-Samples/document-intelligence-code-samples/tree/66364dd9562934d5a55cfdc629336a691c60a219/Data) under the [MIT license](../THIRD_PARTY_LICENSES/azure-document-intelligence-LICENSE.md). The source paths are `receipt/receipt-app-like.png` (delivery app), `receipt/receipt-invoice-like.png` (emailed receipt), `invoice/sample-invoice.pdf` and `receipt/receipt.png` (electronics photo). The last file contains JPEG data and is stored as `electronics.jpg`. The files are byte-for-byte copies.
