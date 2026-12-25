# Brand, manufacturer, importer and country: trust after the first release

Date: 2026-12-25
Status: **draft for the maintainer's review.** Nothing here is part of the first release, and no issue is filed before the decisions in §8.
Builds on: `2026-12-24-community-verification-design.md` (D8, D9), #637, #655, #660, #662

## 1. Goal

The first release answers "was this product checked?". This phase answers "who stands behind it?", and gives the community something to complete together.

Two rules from the first design stay in force:

- A company's reputation **never** changes a product's own status. A product from an excellent importer is still grey until two trusted people check it.
- Only positive information about companies is shown.

## 2. What a package can prove

| Detail | On the label? | Source |
| --- | --- | --- |
| Name of the manufacturer or the importer | Yes. A seller must check that prepackaged food carries it | Food law 2015, section 129 and Fifth Schedule |
| Manufacturer's name on store brands | Not always. An Israeli manufacturer may get approval to print "קוד יצרן XXX" with the marketer's name, address and phone. The ministry publishes the list of codes | Ministry of Economy procedure, October 2013, sections 4.1.2 and 4.5 |
| Country of manufacture | Not in the list that a seller must check. **Not verified** whether another rule requires it | – |

So the three fields must stay optional, and a missing manufacturer is normal for store brands.

Public registers that the law requires the Ministry of Health to publish:

| Register | What it proves | What it does not prove |
| --- | --- | --- |
| Licensed manufacturers (section 29(c)) | The plant may make this type of food | Nothing special: every manufacturer needs a license |
| Good manufacturing certificates and approved safety plans (section 41, as in force since 1 August 2026) | The plant has one of the two | Nothing special either: every manufacturer now needs one of them |
| "Proper importers" (section 115(b)) | The importer submitted a quality and safety plan that covers composition and labelling | That it tests shipments for allergens |

**No register says that a company is reliable on allergens.** Any single score would be our own opinion.

## 3. Proposal: facts with a source, not a score

#637 proposed a `trust_score` and a `tests_imports` flag. This design replaces both with **facts**. Each fact has a kind, a scope, a source and an expiry date:

| Kind | Example shown to the user |
| --- | --- |
| `allergen_testing` | "בודק כל משלוח לשומשום" + source and date |
| `dedicated_line` | "קו ייצור נפרד ללא בוטנים" + source and date |
| `proper_importer` | "רשום כיבואן נאות במשרד הבריאות" + date checked |

A manufacturing license or certificate is not a fact worth showing, because every legal manufacturer has one (§2).

Why this is better than a score:

- The maintainer's own example works: "the manufacturer is not known, but the importer tests every shipment for sesame" is one fact on the importer.
- "Tests imports" as yes or no hides **which allergen**. A user allergic to milk must not be calmed by a sesame test.
- A fact can be checked, corrected and dated. A score of 0.7 cannot.
- We repeat what a source says and do not rate companies ourselves.

Rules:

1. A fact is published by an admin, with a link or a document. A statement by the company itself is allowed and is labelled "לפי הצהרת החברה".
2. A fact expires after 12 months (starting value) and disappears until an admin checks it again.
3. A fact about allergens names them. On the product page it is shown only to users who avoid one of them; the company page shows all.
4. Tags use a neutral color and no check mark, so that they can never look like the green "checked" state (#642 removed exactly this confusion).
5. No fact means "no information", and the company page says so. It is never shown as a warning.
6. **Recalls are handled on the product**, not on the company: the recalled product is corrected or removed. An admin also looks at the company's facts again.

## 4. Data

The label text and the company are kept apart:

- `products.manufacturer_name`, `importer_name` and `country_of_manufacture` stay. They are what the label says, and the community confirms them.
- New `products.manufacturer_id` and `importer_id` (nullable) link to `companies`. They are set from the text and are not part of a revision. A wrong link can therefore never change checked data, and linking never needs a new check.

New tables:

- `companies`: `id`, `name_he`, `name_en`, `country`, `website`, `created_at`
- `company_names`: every spelling seen on labels, unique, pointing to one company. A label text that matches is linked automatically. The rest wait in an admin list, most common first
- `company_facts`: `company_id`, `kind`, `text_he`, `allergen_ids`, `source_url`, `source_type` (`register`, `company_statement`, `document`), `checked_at`, `expires_at`
- `brands.owner_company_id` (nullable)

Users never create companies directly. They type what the label says, as in the first release. This avoids for companies the spam problem that brands have (#624).

`brands.trust_score` is no longer shown anywhere (#642) and is removed. `brands.is_verified` keeps meaning "this brand exists and is not spam".

### One barcode, several importers

`products` holds one importer and one country per barcode. The same foreign product may be brought in by two importers with the same barcode and different Hebrew stickers, and a brand may make one barcode in two plants. **We do not know how often this happens here.** The founder round can tell us at no cost: founders note when a second package with the same barcode shows another importer or country.

- Rare: keep one importer. A different one is an ordinary correction.
- Common: move importer and country to a list per product, each with its own label photo. The product then shows the strictest allergens of all its labels.

## 5. What users see

**Product page**, new section "מי עומד מאחורי המוצר": brand, manufacturer, importer and country, each only when known. A company with a relevant fact shows it in one line. Tapping opens its page.

**Brand and company page:**

- Its facts, each with source and date, or "אין לנו מידע נוסף על החברה"
- Progress: "12 מתוך 18 מוצרים נבדקו"
- Its products, those waiting for a check first, with a button that starts checking them

## 6. How this helps the community

The progress line is the strongest part. "6 products left to finish this brand" is a small, clear goal, it leads directly to the second confirmation that a green product needs, and it uses only data that exists after the first release. It does not depend on any trust decision, so it comes first.

Users can also **suggest a fact**: a registered user picks a company, writes what they know and adds a link or a photo. An admin publishes or declines it. A published suggestion appears in "my contributions". There are no votes on companies: a popular brand would win votes without being any safer.

## 7. Work, in order

| Key | Work | After | Size |
| --- | --- | --- | --- |
| P1 | Brand page with progress and "help check" | first release | M |
| P2 | `companies`, `company_names`, links from label texts, admin commands to link and merge | #655 | M |
| P3 | "Who stands behind it" on the product page; company page (reuses P1) | P1, P2 | M |
| P4 | `company_facts` with sources, expiry, admin commands and tags | P3 | M |
| P5 | Suggest a fact | P4, #653 | M |

#662 (earning reputation) comes before all of these: until it ships, only founders and admins can turn a product green, and more visitors to P1 would not produce more checked products.

### Two cheap changes to the first release

1. **#655:** the country is chosen from a list and stored as a two-letter code. With free text, "ישראל", "Israel" and "תוצרת הארץ" would have to be cleaned up later.
2. **#656:** the runbook says what an admin does when a recall for an undeclared allergen is published.

## 8. Decisions for the maintainer

1. **Facts or score?** Recommended: facts with a source, no score (§3).
2. **May users suggest facts?** Recommended: yes, with a source, published only by an admin (§6).
3. **Is the brand progress page first?** Recommended: yes, straight after #662 (§7).

After these, #637 is split into P1–P5.

## 9. Not checked

- The text of Israeli Standard 1145 (food labelling), including any rule about the country of manufacture.
- Whether the manufacturer-code procedure of 2013 is still in force unchanged.
- Whether the public registers may be copied automatically. This design needs only an admin who reads them.
- Legal advice on publishing statements about companies. Get it before P4.

## Sources

- [Protection of Public Health (Food) Law 2015, English translation (PDF)](https://www.fao.org/fileadmin/user_upload/gmfp/docs/Israeli%20public%20health%20protection%202015.pdf): sections 29(c), 41, 115, 129, Fifth Schedule
- [Procedure for marking prepackaged food with a manufacturer code, October 2013 (Hebrew PDF)](https://www.gov.il/BlobFolder/policy/manufacturer_code_procedure/he/kod-yatzran-procedure.pdf)
