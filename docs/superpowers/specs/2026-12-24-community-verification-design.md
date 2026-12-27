# Community contributions and verification: design and release plan

Date: 2026-12-24, reviewed 2026-12-25
Status: design for the first release. **Decided** = the maintainer chose it. **Proposed** = part of this plan, open to change in review of this document.
Related issues: #505 / PR #622, #613, #624, #626, #637, #631–#636

## 1. Goal

The app tells an allergic user whether a product is safe. Data that is wrong, or that looks more trusted than it is, is a safety problem.

It is also a community app: nobody will scan hundreds of products alone, and an empty catalog drives new users away. 10–15 early users ("founders") build and check the first catalog. Verification must therefore be cheap for each person and must work without the maintainer in the loop.

## 2. Today (master at 6da5c57, hosted DB checked 2026-12-25)

- Hosted DB: 3 demo products, 0 users. Nothing real is exposed yet, so tables may still be replaced freely. That ends when the first founder adds a product.
- Every install has an anonymous session. There is no sign-in screen.
- `add_product_with_allergens` puts a product straight into the catalog and queues a `pending_reviews` row. One approval by anyone, the submitter included, sets `products.verified` (#626).
- The client never reads `products.verified`: a product nobody checked shows green "בטוח". The product page also lists the user's allergens under "אלרגנים שנבדקו" ("allergens that were checked") for every product.
- The ✓ next to a brand name comes from `brands.trust_score >= 0.7`, not from any check of the product.
- Scan history, the home feed and the Scan tab's last-scanned row show the verdict **stored at scan time**. After the user adds an allergen to the profile, or after the product data changes, they still show the old green.
- Scanning an unknown barcode ends in a snackbar ("מוצר לא נמצא במאגר") with no way to add the product.
- The add-product wizard has two photo slots, but `PhotoUploadService` is a stub. No photo is ever stored.

## 3. Decisions

| # | Decision | Source |
| --- | --- | --- |
| D1 | Every community write (product, brand, vote, correction) needs a registered account. Guests browse, search, scan, keep a local profile and may still use "report a problem" (`feedback_reports`). | Decided 2026-12-24; guest reports proposed |
| D2 | A product is **checked** after **two trusted people** confirm it. The submitter counts as one if trusted. | Decided 2026-12-25 |
| D3 | No appointed reviewer role: trust comes from reputation. Founders start with a high reputation. | Decided 2026-12-24 |
| D4 | The question is "do the details on this screen match the package?" and covers name, brand, barcode, image and allergens. | Decided 2026-12-24 |
| D5 | ✗ asks what is wrong and becomes a correction that others confirm. | Decided 2026-12-24 |
| D6 | A label photo is optional when adding, and needed to become checked. The same holds for the barcode. | Decided 2026-12-25 (photo); proposed (barcode) |
| D7 | No Open Food Facts data and no retail price files. The catalog comes only from founders and users. | Decided 2026-12-25 |
| D8 | Barcode is unique; look-alikes are shown as separate rows with country, manufacturer and importer. No family grouping. | Decided 2026-12-24 |
| D9 | Company trust is separate from product checks, set by admins with a source, positive only, after release (#637). | Agreed 2026-12-24 |
| D10 | Sign-in is by a code sent to an email address. No Google or Apple sign-in in the first release. | Decided 2026-12-25 |
| D11 | The allergen catalog covers all 14 groups before founders start (§4.4). | Decided 2026-12-25 |
| D12 | The first release is Android only. | Decided 2026-12-25 |

### Corrections to the first version of this document

- **Barcode after a recipe change.** The GS1 GTIN Management Standard requires a new GTIN when a declared formulation change (its example is an added allergen) must be distinguishable to the consumer, which supports D8. A manufacturer may still not follow it, so a correction can also replace the label photo and allergens of an existing barcode (§4.3).
- **Open Food Facts importer.** The first version said it ignores traces. It does import `traces_tags` as `may_contain`. Moot after D7.
- **Weighted votes are dropped.** With weights, enough new accounts could add up to one trusted vote. Counting trusted people is simpler and cannot be reached with fake accounts.

## 4. Verification model

### 4.1 What the user sees

| Product state | `contains` match | `may_contain` match | No match |
| --- | --- | --- | --- |
| checked | red | orange | **green** |
| unchecked or under review | red | orange | **grey** "לא נבדק" |

Warnings never depend on checking; only green does. The "safe only" filter hides grey products; the other filter levels show them.

### 4.2 Data

`products` gains:

- `status`: `unchecked` (default), `checked`, `under_review`
- `checked_at`, `label_photo_path`, `merged_into`, `is_discontinued`
- `country_of_manufacture`, `manufacturer_name`, `importer_name` (plain nullable text)

Removed and merged products use the existing `is_archived`. `verified` stays equal to `status = 'checked'` and is written only by the functions below.

`profiles` gains `reputation integer not null default 0` and `is_founder boolean not null default false`. Clients cannot change either (same guard as `is_admin`).

`product_revisions` replaces `pending_reviews`: `product_id`, `kind` (`create`, `edit`), `changes` (jsonb, only the fields that change), `previous` (jsonb, the replaced values, filled on acceptance), `reasons`, `note`, `proposer_id` (set null when the account is deleted), `state` (`pending`, `accepted`, `rejected`, `superseded`), `created_at`, `decided_at`.

An allergen change lists **every** catalog allergen as `contains`, `may_contain` or `absent`, so "not mentioned" can never be read as "absent".

`revision_votes`: one row per revision and account, `confirm` or `reject`, `reason`, `via_scan`, `created_at`.

Clients cannot write these tables or read other people's user ids. Everything goes through SECURITY DEFINER functions.

### 4.3 Rules

A **trusted** account has `reputation >= 100` or is an admin. Founders start at 500.

1. **A confirmation covers the whole product** as it would look after the change, compared with the label photo. The screen shows everything and highlights what changed.
2. **Accept:** two confirmations from different trusted accounts, and the resulting product has a barcode and a label photo. The proposer, if trusted, counts as one. The changes are applied, `previous` is stored, the product becomes `checked`, and a still-pending `create` revision is superseded.
3. **Reject:** two rejections from different trusted accounts. Nothing is applied.
4. **Credible allergen correction:** proposed by a trusted account, or supported by two registered accounts. While one is pending, a checked product is `under_review` and no other revision can make the product `checked`. If it is rejected, the product returns to `checked`.
5. Votes from other registered accounts are stored and shown, and never decide.
6. Each account has one vote per revision. Each decision locks the product row, so two simultaneous votes cannot both be "the second".
7. **Recipe or label change on the same barcode:** a normal correction with a new label photo.
8. **Merge, remove, restore, discontinue, revert:** admins only in the first release. Revert is an accepted revision built from `previous`.
9. **Daily limits per account** (starting values): 40 products, 40 corrections, 10 brands, 300 votes, 100 photos.

### 4.4 Allergen catalog

Israel adopted EU regulation 1169/2011, so the declared allergens are its Annex 2 list of 14 groups (Ministry of Health guide, version 2, 29.6.2025). The app has 8: peanuts, tree nuts, eggs, milk, gluten, soy, sesame, fish. Missing: crustaceans, molluscs, mustard, celery, lupin, sulphites.

A checked product was checked only against the allergens that existed at that time. **Adding an allergen later turns every checked product grey again for it**, so the list must be final before founders start.

"May contain" marking is the manufacturer's judgement, and the old labelling style may be on shelves until the end of 2027. The label photo must therefore show the ingredient list as well as the allergen box, and the app keeps telling users to read the label.

## 5. Launch catalog

After D7 the launch catalog is exactly what founders photograph.

- 15 founders × 20 products ≈ 300 products and 300 second confirmations, about 20 of each per person.
- **Risk:** 300 products are a small part of a supermarket, so most scans by a new user will find nothing. Two mitigations are in the plan: an unknown barcode leads straight into adding the product with the barcode filled in, and founders cover agreed staple categories rather than random items. The price-file decision can be reopened later without changing this design.
- **The founder round is the store's closed test.** A personal Google Play account needs 12 opted-in testers for 14 continuous days before production access (#636). Running both together saves two weeks, but it puts the application ID (#631), signing (#633) and working release builds (#635) on the critical path **before** the founder round.
- Founders need 12 or more Android users to satisfy that rule.

## 6. Work plan

The pipeline picks `release:blocker` issues before all other work, after its CI tiers. `Blocked by` lines enforce the order. Items marked † wait only for the merge of this document.

### Wave 1: safe with today's data (start at once)

| Key | Issue | Work | Size |
| --- | --- | --- | --- |
| A1 | #640 | Products nobody checked show grey, never green | M |
| A2 | #641 | Recent scans recompute the verdict (after A1) | M |
| A3 | #642 | Remove the brand-trust ✓ from products | S |
| A4 | #643 | Unknown barcode leads to "add product" with the barcode filled in | S |
| A5 | #644 | Allergen catalog: the full list of 14 | M |

### Wave 2: verification core

| Key | Issue | Work | After | Size |
| --- | --- | --- | --- | --- |
| B1 | #645 | Tables, columns, guards and RLS (§4.2) | † | M |
| B2 | #646 | Functions: submit, propose, vote, apply, queue (§4.3) | B1 | M |
| B3 | #647 | Email-code sign-in and in-place upgrade of the anonymous user | † | L |
| B4 | #648 | Real photo upload (product and label) in the wizard | B2 | M |
| B5 | #649 | Review queue on revisions, label photo beside the allergen list | B2, B4 | M |
| B6 | #650 | "My contributions" and community counters on revisions | B2 | S |
| B7 | #651 | Product page: check status, label photo, "matches the package?" ✓ | A1, B2, B4 | M |
| B8 | #652 | Product page: ✗ "what is wrong?" correction flow | B7 | M |
| B9 | #653 | Community writes need a registered account; daily limits | B2, B3, B4 | M |
| B10 | #654 | In-app account deletion | B1, B3 | M |
| B11 | #626 | Drop `pending_reviews` and direct writes; abuse tests | B5, B6 | M |
| B12 | #655 | Country, manufacturer and importer in search, product page and wizard | B5, B8 | M |
| B13 | #656 | Admin CLI and runbook: founders, merge, remove, restore, discontinue, revert | B2 | M |
| B14 | #657 | E2E: two founders take a product from added to green, and a correction takes it back | B8, B9, B11 | M |

### Wave 3: founder round (maintainer)

| Key | Issue | Work | After |
| --- | --- | --- | --- |
| M1 | #658 | Custom SMTP on the hosted project (the built-in sender allows 2 emails per hour) | – |
| M2 | #659 | Founder round and release gate | B9–B14, M1, #631, #633, #635 |

**Release gate (decided 2026-12-25; the 30-product spot check is proposed):** no open `release:blocker`, 300 checked products, no wrong allergen found in a spot check of 30 random checked products, 14 days of closed testing.

### Not needed for the release

| Key | Issue | Work | Label |
| --- | --- | --- | --- |
| C1 | #660 | Founder badge and real reputation instead of the per-session points | nice to have |
| C2 | #661 | Remove the Open Food Facts importer (after PR #622) | internal |
| C3 | #662 | Earning and losing reputation, so new users become trusted | post-launch |
| – | #637 | Brand, manufacturer and importer as entities with trust (design: `2026-12-25-company-trust-design.md`) | post-launch |

C3 matters soon after launch: until it ships, only founders can turn a product green.

## 7. Changes to the plan made in the review of 2026-12-25

1. **#626 is no longer fixed twice.** The interim fix would secure a table that B1 replaces, and the hosted DB holds no real data. It is now the final cutover (B11), and a hard gate before founders start.
2. **Added A2:** a stale stored green is as dangerous as a wrong one, and it already happens today when a user edits the profile.
3. **Added A4:** without imports, "not found" is the most common first experience.
4. **Added A5:** a late change to the allergen list would undo the founders' work.
5. **Removed** weighted votes, a separate "label changed" kind, and separate `discontinued` / `merged` / `removed` states.
6. **The founder round moved into the store's closed test,** which makes #631, #633 and #635 urgent.

## 8. Open

- #624: which brands the add-product dropdown shows. Recommended: a server-side search that lists verified brands first and marks unverified ones.
- Hebrew texts for "לא נבדק" and "בבדיקה" are drafts.
- The privacy policy (#634) must cover email addresses, label photos and account deletion.

## Sources

- [GS1 GTIN management: declared formulation](https://gs1.org/1/gtinrules/en/rule/263/declared-formulation-or-functionality)
- [Ministry of Health allergen guide, version 2 (Hebrew PDF)](https://www.gov.il/BlobFolder/generalpage/allergens-guidance/he/files_publications_units_food_control_services_allergens-guidance.pdf)
- [Maariv on the new allergen labelling rules (Hebrew)](https://www.maariv.co.il/news/health/article-1245520)
- [Supabase Auth rate limits](https://supabase.com/docs/guides/auth/rate-limits)
