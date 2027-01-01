# Product label scanning

Tap **Scan** beside Serial number in Item Details. Choose an item photo, a new photo or an image from the library. Check each suggested serial number, brand and model against the label. Correct any misread characters and skip unwanted fields with **×**. Choose **Restore** to include a skipped suggestion again. Only **Apply** changes the item details.

[ProductFieldsScan](../CasaCentral/Recognition/ProductFieldsScan.swift) reads Vision text on device. The scanner enlarges small or narrow images, lines up text boxes by row and separates columns with tabs. It recognizes headings such as `S/N`, `SER`, `MOD` and `M/N`, including some bilingual captions and codes split across boxes. On sideways photos with incomplete results, it can retry on an upright crop of the detected text. It matches values under adjacent headings even when a third column contains a manufacture date. It also recognizes common brand words and several tool and engine plate layouts. It reads printed characters, including text near barcodes. It does not decode barcode contents or look up products online.

## Original 60 examples

The [manifest](../CasaCentralTests/ProductLabels/ExpectedValues/product-labels.json) records 60 distinct images with source links, digests and manually transcribed values. The labels were recorded before measuring the corresponding batch. It includes four [appliance tags](https://es.nvenergy.com/publish/content/dam/nvenergy/images/save-with-powershift/retail-appliances-and-products/Appliance-Serial-Tag.pdf#page=6), three [tool plates](https://www.dewalt.com/en-us/support/how-do-i-find-model-and-serial-numbers-my-tool), twelve [outdoor equipment labels](https://themowershop.com/blogs/uncategorized/find-my-model-number/), one [drive](https://www.data-recovery.de/angaben-festplattenlabel-entschluesselt/), one [laptop](https://dlcdnets.asus.com/pub/ASUS/Accessory/Manual/How_to_find_Notebook_Serial_number_model_name_and_90PN.pdf) and 39 heating, cooling and water heater examples from [How to Look at a House](https://www.howtolookatahouse.com/Blog/Entries/2018/9/how-do-i-tell-the-age-of-a-rheem-water-heater-from-the-serial-number.html). Some examples show only a logo or a date code.

Use the visible brand or logo, the primary model designation and the complete printed serial. Preserve leading zeros, letter case in the stored examples, punctuation and meaningful spaces in model names. Remove spacing around hyphens and between serial groups. Use `null` when the image lacks a field, even if the web page identifies the brand. A date, part number or safety certification alone does not establish a serial. The test compares strings case-insensitively with no partial credit.

### Results for the original examples

The original parser at `27ff38b` and the revised scanner used the same images on the iOS 27.3 iPhone 18 Pro simulator. Only visible fields contribute to the first two result columns. A complete image requires every visible value to match and every absent field to stay blank.

| Field | Original | Revised | Revised misses | Revised wrong values | Suggestions for absent fields |
| --- | ---: | ---: | ---: | ---: | ---: |
| Serial | 23/54 | 46/54 | 8 | 0 | 0/6 |
| Brand | 0/32 | 27/32 | 5 | 0 | 0/28 |
| Model | 7/47 | 35/47 | 8 | 4 | 0/13 |
| All visible fields | 30/133 | 108/133 | 21 | 4 | 0/47 |

Complete images increased from 11/60 to 45/60. The four incorrect model suggestions come from OCR character errors. Low-resolution outdoor equipment photos account for several missed serials. Check suggested values before saving.

| Images | Original fields correct | First check after tuning on earlier images | Final regression result |
| --- | ---: | ---: | ---: |
| 1–40, development | 19/92 | Used for development | 73/92 |
| 41–50, initial holdout | 1/20 | 6/20 | 15/20 |
| 51–60, additional validation | 10/21 | 17/21 | 20/21 |

The last 10 images came from additional HVAC and water heater guides. The first check got 8/10 serials right, truncated a grouped serial and mistook a model for a serial when captions appeared above and below the same row. After addressing those two layouts, the retest got 10/10 serials. Both reserved batches have now informed the code. The final scores measure regressions on a small set of public examples weighted toward HVAC equipment. Use fresh photos for a new independent check.

## Consumer electronics

The [electronics manifest](../CasaCentralTests/ProductLabels/ExpectedValues/electronics-labels.json) adds 50 different examples covering 16 visible brands. It includes photographs, annotated screenshots of physical labels and sample stickers from guides. For example, [CRT Database](https://crtdatabase.com/crts/panasonic/panasonic-ct-13r28wg) shows the backs of televisions, [Dynabook](https://support.dynabook.com/sscontent?contentId=4007069) identifies laptop labels, [Canon](https://files.canon-europe.com/files/webcontent/cps/cps_barcode_v2.pdf) shows camera bases, and [The Liberator](https://www.the-liberator.net/site-files/retro-games/hardware/Sony-Playstation/sony-playstation-ps1-pal-scph-1002.htm) and the [Game Boy hardware database](https://gbhwdb.gekkio.fi/consoles/) show console labels. Follow each manifest entry to the original guide or photo page for attribution. The images stay local.

Transcribe only what the photo shows. Use the printed model or type designation, including a regional suffix when it is part of the model. For cameras, a body code may differ from the product name used in stores. For Dell laptops, use the service tag and ignore the asset tag and express service code. Join separated serial groups and preserve leading zeros. Omit isolated production marks printed beyond the barcode and outside the serial. A legible example ID counts even on a demonstration sticker. Two examples have no visible serial, two lack a brand, and one lacks a model.

The same iPhone simulator ran both the scanner at `7b0bf4c` and the revised scanner. Each cell shows the number of exact matches before and after the changes, out of the visible fields in that category.

| Category | Images | Serial | Brand | Model |
| --- | ---: | ---: | ---: | ---: |
| TVs | 12 | 6 → 11 of 12 | 9 → 12 of 12 | 3 → 10 of 12 |
| Laptops | 12 | 6 → 9 of 10 | 6 → 9 of 10 | 2 → 7 of 11 |
| Cameras | 13 | 0 → 12 of 13 | 8 → 13 of 13 | 0 → 12 of 13 |
| Game consoles | 13 | 2 → 13 of 13 | 5 → 13 of 13 | 11 → 12 of 13 |
| Total | 50 | 14 → 45 of 48 | 28 → 47 of 48 | 16 → 41 of 49 |

Visible fields increased from 58/145 to 133/145. Fully correct labels increased from 2/50 to 41/50. All five absent fields stayed blank. The [12 remaining misses and wrong values](../CasaCentralTests/ProductLabels/ExpectedValues/electronics-known-issues.json) include three incorrect serial suggestions. Check TV 08, laptop 14 and camera 29 for examples of character errors, especially on small or blurred labels.

| Split | Before | First evaluation | After fixes |
| --- | ---: | ---: | ---: |
| Development, 40 photos | 46/115 | Used for tuning | 106/115 |
| Reserved, 10 photos | 12/30 | 20/30 | 27/30 |

The first reserved evaluation got 6/10 serials exactly right. It exposed a TV certification number that was read as a serial, a console barcode that displaced a spaced serial, and two unrecognized product families. After these fixes, the reserved photos matched 10/10 serials on retest. Treat the final numbers as regression results. Several devices share related layouts, and the collection favors older hardware. Use a fresh sample for an independent estimate on modern phones, notebooks and consoles.

[ElectronicsLabel](../CasaCentral/Recognition/ElectronicsLabel.swift) checks for product family cues before considering a standalone identifier. Explicit labels take precedence, and conflicting candidates are withheld. On large photos with a small text region and an incomplete result, Vision can retry around the text. The retry must find all three fields and agree with every previously recognized value. [Rule tests](../CasaCentralTests/ProductLabels/ElectronicsLabelTests.swift) cover confusing numbers and [saved text](../CasaCentralTests/ProductLabels/Fixtures/electronics-label-text.json) preserves representative OCR errors for offline regression checks.

## Reproduce both sets

[Parser tests](../CasaCentralTests/ProductLabels/ProductLabelParsingTests.swift) exercise individual rules. [Corpus tests](../CasaCentralTests/ProductLabels/ProductLabelCorpusTests.swift) run offline on [saved Vision text](../CasaCentralTests/ProductLabels/Fixtures/product-label-text.json). Some rows are omitted to avoid unrelated identifiers and long safety notices. The excerpts produce the same suggestions as the full images on the reference simulator.

[Known issues](../CasaCentralTests/ProductLabels/ExpectedValues/product-known-issues.json) list only the observed wrong or missing outputs by file and field. An empty string records a miss. Every mismatch counts against the score. A different error fails the test. Investigate changes to Vision output on other OS versions before updating fixtures.

Run from the repository root with an available simulator UDID in `DEVICE_ID`.

```sh
xcodebuild test -project CasaCentral.xcodeproj -scheme CasaCentral \
  -destination "platform=iOS Simulator,id=$DEVICE_ID" -parallel-testing-enabled NO \
  -only-testing:CasaCentralTests/ElectronicsLabelTests \
  -only-testing:CasaCentralTests/ProductLabelParsingTests \
  -only-testing:CasaCentralTests/ProductLabelCorpusTests
```

For original-image OCR, the [preparation script](../scripts/prepare-product-labels.swift) fetches public files and verifies SHA-256 digests. For PDF guides it verifies the entire document before extracting the original JPEG or converting embedded RGB pixels to a lossless PNG. Images stay in the ignored test directory `CasaCentralTests/ProductLabels/LocalOriginals/`. The tests themselves make no network requests. Test assets are excluded from the shipping app.

```sh
swift scripts/prepare-product-labels.swift
TEST_RUNNER_CASA_LABEL_OCR=1 xcodebuild test \
  -project CasaCentral.xcodeproj -scheme CasaCentral \
  -destination "platform=iOS Simulator,id=$DEVICE_ID" -parallel-testing-enabled NO \
  -only-testing:CasaCentralTests/ProductLabelCorpusTests
```
