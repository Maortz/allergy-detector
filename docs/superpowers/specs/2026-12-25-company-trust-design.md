# Brand, manufacturer, importer and country: trust after the first release

Date: 2026-12-25
Status: **for the maintainer's approval**, on the branch `release/next-phase`. Nothing here is part of the first release. The issues (§7) are filed once this document is merged there.
Builds on: `2026-12-24-community-verification-design.md` (D8, D9), #637, #655, #660, #662

## 1. Goal

The first release answers "was this product checked?". This phase answers "who stands behind it?", and gives the community something to complete together.

Decisions that apply to everything below:

| # | Decision | Status |
| --- | --- | --- |
| T1 | We name the brands, manufacturers and importers that we trust to do their best on allergens. There is no score and no list of facts about companies. | Decided 2026-12-25 (PR #689) |
| T2 | We never rate anyone as bad. A company without a mark is simply one we say nothing about. | Decided 2026-12-25 (PR #689) |
| T3 | The mark is not a promise. Everybody can make mistakes, and the app says so next to it. | Decided 2026-12-25 (PR #689) |
| T4 | The mark **never** changes a product's own status. A product from a trusted importer is still grey until two trusted people check it. | From D9 |

## 2. What a package can prove

| Detail | On the label? | Source |
| --- | --- | --- |
| Name of the manufacturer or the importer | Yes. A seller must check that prepackaged food carries it | Food law 2015, section 129 and Fifth Schedule |
| Manufacturer's name on store brands | Not always. An Israeli manufacturer may get approval to print "קוד יצרן XXX" with the marketer's name, address and phone. The ministry publishes the list of codes | Ministry of Economy procedure, October 2013, sections 4.1.2 and 4.5 |
| Country of manufacture | Not in the list that a seller must check. **Not verified** whether another rule requires it | – |

So the three fields must stay optional, and a missing manufacturer is normal for store brands.

The public registers of the Ministry of Health do not help to choose whom to trust. Every legal manufacturer has a license (section 29(c)) and, since August 2026, a good manufacturing certificate or an approved safety plan (section 41). A "proper importer" (section 115(b)) has submitted a quality plan, which does not say that it tests shipments for allergens. The mark is therefore our own judgement, and the app says so.

## 3. The trusted mark

A brand, a manufacturer or an importer can carry one mark: **"אנחנו סומכים עליהם"**.

- **Who gives it:** an admin. There are no votes on companies: a popular brand would win votes without being any safer.
- **A reason in one line, always.** It is shown with the mark, for example "בודקים כל משלוח לשומשום", and the admin command refuses a mark without one. A reason about allergens names them, so that a sesame test does not calm someone allergic to milk.
- **For admins only:** where the reason comes from (a link, a letter, a phone call and its date) and when to look at it again. After 12 months (starting value) without a new look, the mark is hidden, not deleted.
- **Taking it away** is quiet. The mark disappears, and the app shows no notice and no history.
- **A mark belongs to one role.** The maintainer's own example works: the manufacturer is unknown to us, and the importer is trusted because it tests every shipment. A company that imports some products and manufactures others is trusted in each role separately, so "tests every shipment" never appears next to a product that it makes itself.
- **It looks different from "checked":** a neutral color and no check mark, so that nobody reads it as green (#642 removed exactly this confusion).
- **Tapping it explains it:** "אנחנו סומכים על החברה שהיא עושה כמיטב יכולתה. זו לא ערובה, וטעויות יכולות לקרות לכולם. אם מוצר נבדק או לא נקבע רק לפי התווית שלו."

**Recalls are handled on the product**, not on the company: the recalled product is corrected or removed (#656). An admin also looks at the company's mark again.

## 4. Data

The label text and the company are kept apart:

- `products.manufacturer_name`, `importer_name` and `country_of_manufacture` stay. They are what the label says, and the community confirms them.
- **A product stores no link to a company.** The company is looked up from the label text each time, through `company_names`. When a confirmed correction changes `importer_name`, the old company and its mark are gone at once. Linking a name never changes checked data and never needs a new check.
- **A text matches only when it is the same name.** One fixed function prepares both sides: spaces at the ends and double spaces are removed, Latin letters become lower case, and the Hebrew and Latin quotation marks count as the same (בע״מ, בע"מ). After that the texts must be equal. There is no "similar name", because a mark on the wrong company's product would mislead.
- **Only an admin links a name to a company.** A name that two companies use is linked to neither. A name without a link is shown as plain text, without a page and without a mark.

New tables and columns:

- `companies`: `id`, `name_he`, `name_en`, `country`, `website`, `created_at`
- `company_names`: every spelling that an admin linked, unique in its prepared form, pointing to one company. Label texts without a link wait in an admin list, most common first
- `trusted_marks`: one row for a brand, or for a company **in one role** (`manufacturer` or `importer`), at most one per brand and one per company and role. `reason_he` (public, required), `source` and `marked_by` (admins only), `marked_at`, `review_on`. Clients can read only which brand, or which company in which role, has a current mark, and its reason
- `brands.owner_company_id` (nullable)

Users never create companies directly. They type what the label says, as in the first release. This avoids for companies the spam problem that brands have (#624).

`brands.trust_score` is no longer shown anywhere (#642) and is removed. `brands.is_verified` keeps meaning "this brand exists and is not spam".

### One barcode, several importers

`products` holds one importer and one country per barcode. The same foreign product may be brought in by two importers with the same barcode and different Hebrew stickers, and a brand may make one barcode in two plants. **We do not know how often this happens here.** The founder round can tell us at no cost: founders note when a second package with the same barcode shows another importer or country.

- Rare: keep one importer. A different one is an ordinary correction.
- Common: move importer and country to a list per product, each with its own label photo. The product then shows the strictest allergens of all its labels.

## 5. What users see

**Product page**, new section "מי עומד מאחורי המוצר": brand, manufacturer, importer and country, each only when known, with the mark next to those that have it. Tapping a name opens its page.

**Brand and company page:**

- The mark with its reason and explanation, when there is one. For a company it says in which role: as a manufacturer or as an importer. Without a mark the page says nothing about trust
- Progress: "12 מתוך 18 מוצרים נבדקו"
- Its products, those waiting for a check first, with a button that starts checking them

**"חברות שאנחנו סומכים עליהן"**, a page in the community tab that lists every marked brand, manufacturer and importer with its reason.

## 6. How this helps the community

- **The list of trusted companies** gives people a reason to open the app before they have scanned anything.
- **The progress line** is a small, clear goal: "6 products left to finish this brand". It leads directly to the second confirmation that a green product needs, and it uses only data that exists after the first release.
- **Users can suggest a company:** a registered user picks a brand, manufacturer or importer, writes why they trust it and may add a link or a photo. An admin decides. An accepted suggestion appears in "my contributions".

## 7. Work, in order

| Key | Work | After | Size |
| --- | --- | --- | --- |
| P1 | Brand page with progress and "help check" | first release, #662 | M |
| P2 | `companies`, `company_names`, finding a company by its label text, admin commands to link and merge | #655 | M |
| P3 | "Who stands behind it" on the product page; company page (reuses P1) | P1, P2 | M |
| P4 | Trusted marks: table, admin commands, the mark with its explanation, the list page | P3 | M |
| P5 | Suggest a company | P4, #653 | S |

#662 (earning reputation) comes before all of these: until it ships, only founders and admins can turn a product green, and more visitors to P1 would not produce more checked products.

The marks for **brands** need neither P2 nor P3. If they are wanted sooner, that part of P4 can follow P1 directly.

After approval, #637 is split into P1–P5.

## 8. Open questions

1. **Do companies take part themselves?** "Trusted companies are already part of the community" could also mean that a company gets its own account, for example to answer a question about its product. This design does **not** include that. If it is wanted, it needs its own design: how we know that the account belongs to the company, and that its word never counts as one of the two confirmations.
2. **Suggestions by users (P5) and the brand page first (P1)** follow the recommendation in the first draft. They were not answered separately.

## 9. Not checked

- The text of Israeli Standard 1145 (food labelling), including any rule about the country of manufacture.
- Whether the manufacturer-code procedure of 2013 is still in force unchanged.
- Legal advice on publishing a list of companies we trust, for example whether it can be read as an advertisement or a promise. Get it before P4.

## Sources

- [Protection of Public Health (Food) Law 2015, English translation (PDF)](https://www.fao.org/fileadmin/user_upload/gmfp/docs/Israeli%20public%20health%20protection%202015.pdf): sections 29(c), 41, 115, 129, Fifth Schedule
- [Procedure for marking prepackaged food with a manufacturer code, October 2013 (Hebrew PDF)](https://www.gov.il/BlobFolder/policy/manufacturer_code_procedure/he/kod-yatzran-procedure.pdf)
