# Open Prices receipts

The entries marked with a `proofID` in [retail-receipts.json](../ios/CasaCentralTests/Receipts/ExpectedValues/retail-receipts.json) identify 36 receipt photographs contributed to [Open Prices by Open Food Facts](https://prices.openfoodfacts.org/). The direct image URLs, numeric proof IDs and SHA-256 hashes identify each source. Credit goes to Open Prices and its contributors.

The [source dataset](https://huggingface.co/datasets/openfoodfacts/open-prices) is available under the [Open Database License 1.0](https://opendatacommons.org/licenses/odbl/1-0/). The Open Prices subset of the manifest is also available under that license. We selected US receipts, transcribed the printed values, standardized names and dates, and converted dollar amounts to cents. Some labels differ from contributor metadata.

Proof images are licensed under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). The preparation script downloads those images unchanged for local testing. The corresponding [saved text excerpts](../ios/CasaCentralTests/Receipts/Fixtures/retail-receipt-text.json) include OCR errors, omit unrelated rows and redact identifying details. Those excerpts are available under the same CC BY-SA 4.0 license. The license applies only to the Open Prices material.
