# Brewari — Roadmap

Ideas agreed for later. Nothing here is built yet.

## Pro plan (paid)

Brewari will have a paid Pro plan. The core library stays free.

For now the only Pro feature is filling in a new coffee from its label, see [section 1](#1-fill-in-a-new-coffee-from-its-label--pro). Finding a coffee of the catalog with a photo of its label is already in the app. More Pro features will be added later. Nothing else is decided yet.

Open questions to decide later:

- Pricing model: one-time purchase or subscription?
- How purchases are handled on Android (Google Play Billing).
- Whether there is a free trial.
- What happens to Pro data if the plan ends. Proposed: the data stays readable; only the Pro feature stops.

## 1. Fill in a new coffee from its label — Pro

This is a Pro feature (part of the Pro plan).

**Already built:** the scanner takes a photo of the label, reads its text on the phone and looks for the coffee in the catalog. What is missing is using that text when the coffee is not there.

**Goal:** point the camera at the back of a bag and get the coffee sheet filled in (origin, region, altitude, process, variety, roast date, tasting notes…), so adding a specialty coffee takes seconds instead of typing every field.

### How it would work for the user
1. Offered in the scanner when neither the barcode nor the label is in the catalog.
2. Take one or more photos (front and back of the bag). The text is recognised **on the phone**, without a connection, and the photo never leaves it.
3. A **review screen** lists every detected field with the text it came from and a confidence mark. The user ticks or edits each one before anything is saved. Nothing is written silently.
4. Accepted fields prefill the normal *New coffee* form (same flow as adding a coffee today).

### Technical approach
- **Text recognition:** the reader the app already has, Google ML Kit (`google_mlkit_text_recognition`), on the phone and without a connection.
- **Field extraction** (pure Dart, unit-testable, no AI service needed):

  | Field | How to detect it |
  |---|---|
  | Country | Match against the app's country list (English, Spanish, Catalan names: "Etiopía", "Colòmbia"…) |
  | Region | Words next to "Region/Región/Regió" labels, or after the country on the same line |
  | Altitude | Regex for `1.800–2.000 m`, `1800 masl`, `1,900 MSNM`, ranges and single values |
  | Process | Keywords: washed/lavado/rentat, natural, honey, anaerobic, carbonic maceration, wet-hulled… |
  | Variety | Known varieties list (Bourbon, Caturra, Geisha/Gesha, SL28, Typica, Pink Bourbon, Castillo…) |
  | Roast level | "light/medium/dark", "filter roast", "espresso roast" (also fills *Recommended for*) |
  | Roast date | Dates near "roasted/tostado/torrat/roast date", formats `12/11/2026`, `12.11.26`, `12 Nov 2026` |
  | Tasting notes | Words matching the app's flavour-wheel descriptors (+ synonyms in Spanish/Catalan) |
  | SCA score | Numbers 80–95 with one decimal near "SCA/score/puntuación/cup" |
  | Weight | `250 g`, `1 kg`, `12 oz` → first purchase weight |
  | Producer / farm | Lines after "Producer/Productor/Farm/Finca/Cooperative" |

- **Confidence:** each match scores high (label keyword + value on the same line), medium (known value anywhere) or low (pattern only). Low ones are shown unticked.
- **Learning from the user (later):** remember roaster-specific layouts ("Nomad bags put the altitude after the region") to improve future scans of the same roaster.

### Steps
1. Write the extractor with a test set of real label texts (anonymised) — aim for >80 % correct on country, process, altitude and roast date.
2. Review screen, opened from the scanner.

**Effort:** medium (about 1–2 weeks of work). **Risks:** curved or glossy bags, small fonts, handwritten roast dates (show them as low confidence).

## 2. Backups

The library is already saved in your account, with your own photos, and can be exported by hand.

- **Reminder** when the last export is older than N days.
- **Automatic export to Google Drive** (a folder the user picks), on a schedule.

## 3. Brewing diary

Log each brew (date, recipe used, tweaks, result) to see how grind/dose changes over a bag's life and dial in faster. Builds on recipes and freshness.

## 4. Equipment presets for specific models

Today there are generic templates (super-automatic, espresso machine, pour-over…). If they turn out not to be enough, add a generic "describe your machine" template or shareable presets per model.

## 5. Smaller ideas

- Share a coffee sheet or a recipe as an image.

## Discarded

- **Inventory** (grams left per bag): not useful enough for now.
