# Community contributions and verification: design notes

Date: 2026-12-24
Status: brainstorm summary. Decisions are marked **Decided**; everything else is a proposal or an open question.
Related issues: #505, #622 (PR), #624, #626, #613, #637, #631–#636 (store blockers)

## 1. Why this matters

The app tells an allergic user whether a product is safe. Community data that is wrong, or that looks more trusted than it is, is a safety problem, not a quality problem.

## 2. How it works today (master at 701b5fb)

1. **Identity:** every install signs in anonymously. There is no registration, and a reinstall gives a new identity. Limit: 30 anonymous sign-ins per hour per IP, no CAPTCHA.
2. **Add product:** `add_product_with_allergens` (SECURITY DEFINER) inserts the product and its allergens straight into the catalog and queues one `pending_reviews` row (#506). The product is stored with `verified = false`.
3. **Display:** the client never reads `products.verified`. Search and scan show community products exactly like catalog products, so a product with missing allergens can show as "safe". The ✓ next to a product comes from the brand's `trust_score >= 0.7`, not from product verification.
4. **Review:** every session sees every pending row, its own included. One approval sets `products.verified = true`. `reviewer_id` is not recorded.
5. **Writes any client can make:** `products.verified` on any row (column grant), and every column of `pending_reviews` (open RLS: approve, reject, rewrite `allergen_reports` or `contributor_id`). See #626.
6. **Edit and delete:** there is no edit path in the app. `ProductService.updateProductAllergens` and `archiveProduct` exist but are unused and blocked by RLS. Admins have no product moderation screen; any cleanup needs SQL.
7. **Brands:** after #622, any session can insert unverified brands that every user then sees (#624). Only admins verify a brand.
8. **Barcode:** unique in `products`. Optional in add-product step 1 (name and brand are enough). A barcode that already exists sends the user to the existing product (#507). Step 1 can also read a barcode from a gallery image.

## 3. Risks found

| Risk | How it happens | Severity |
| --- | --- | --- |
| Wrong allergen data shown as trusted | A new product goes straight into search and scan with no "unchecked" marker | Critical |
| Fake verification | Any client sets `verified` or approves its own submission (#626) | High once verification is shown |
| Review queue vandalism | Rewriting `allergen_reports` or `contributor_id`, approving or rejecting others' rows | Medium |
| Spam products and brands | No caps, and a new identity per reinstall (#624) | Medium |
| No moderation tools | Cleanup needs SQL | Medium |

## 4. Decisions and direction

### 4.1 Writes need a registered user — **Decided**

Every write to the database (add product, add brand, vote, edit proposal) requires a registered, non-anonymous user. Guests can browse, search, scan and keep a local allergen profile.

- Supabase can link an email or OAuth identity to the existing anonymous user, so the user id and history are kept. Server functions check `is_anonymous = false` in the JWT.
- Store impact: once accounts exist, Apple requires in-app account deletion (App Review Guideline 5.1.1(v)). If Google sign-in is offered, Sign in with Apple is required too (4.8); email-only sign-in avoids that. The privacy policy (#634) must cover email addresses.
- Open: whether "report a problem" (`feedback_reports`) stays open to guests as a safety channel.

### 4.2 Stack Overflow-style votes and reputation — **Direction agreed**

No manually appointed "trusted reviewer" role. Permissions unlock by reputation, as on Stack Overflow. Admins remain.

- **Cold start:** the maintainer and invited founding users get a high starting reputation. It is just a number and stops being special as others earn reputation.
- **Vote weight:** by the voter's reputation. A new account's vote counts and is shown, but cannot reach "checked" alone.
- **Earning reputation:** only when others confirm your contribution or correction. Lose it when your contribution is corrected.
- **Asymmetric for safety:** reaching "checked" needs several weighted confirmations from different users. One credible report (or two from any registered users) drops the product to "under review" immediately.
- **Sock puppets:** one vote per account per product, verified email, reputation-weighted votes, higher weight for a vote cast after scanning the barcode, daily caps; later, detection of accounts that always vote together.
- Starting thresholds (to tune): non-allergen edit 3; allergen edit 5 with a label photo or a voter with 200+; merge or remove 5 from voters with 200+, or an admin.

### 4.3 What is verified: the product details — **Decided**

The question is "do the details on this screen match the package in your hand?". It covers name, brand, barcode, image and allergens. The allergen list is shown first, above the buttons.

### 4.4 A downvote opens a report — **Decided**

✗ requires choosing what is wrong: name, brand, barcode, image, allergens, or "the product does not exist". For allergens, each allergen is corrected to contains / may contain / absent. A label photo is recommended and adds weight. The report becomes an edit proposal that others vote on the same way.

### 4.5 Product vs company trust — **Decided in principle, details open (#637)**

Product verification and company trust are separate signals:

- **Product:** are the details correct (`products.verified`, from votes).
- **Brand, manufacturer, importer:** each its own entity with its own community trust and free-text notes. Example: a manufacturer may be unreliable while the importer tests every shipment, or an importer may be reliable but not test. Tracked in #637 (post-launch).
- Company trust is shown next to the product but never upgrades an unchecked product to "safe".
- Proposal: company trust is set by admins (inputs: Ministry of Health recall notices for undeclared allergens, confirmed mislabeling reports), and shown only as a positive tag. A negative public label on a company is a claim the app would have to stand behind.
- Proposal for voting UX: users vote on the product only, not on its brand or manufacturer, because one package says little about a company. (The alternative discussed, a ✓/✗ popup per product, brand and manufacturer, was set aside as six decisions instead of one.)

### 4.6 Edits, deletion and duplicates — **Proposed, refined by the maintainer**

Nobody edits or deletes a product directly. Every change is a revision that is voted on, with history and rollback.

Data shape (proposal):

| Table / field | Purpose |
| --- | --- |
| `products.status` | unchecked, checked, under review, discontinued, merged, removed |
| `products.merged_into` | target of a merge |
| `product_revisions` | kind (create, edit, merge, discontinue, remove, restore), base revision, full snapshot of fields and allergens, label photo, proposer, score, state (pending, accepted, rejected, superseded). Replaces `pending_reviews`. |
| `revision_votes` | one vote per account per revision: up/down, weight snapshot, `via_scan` |

Flow:

1. **Correction of a data mistake:** an edit revision on the same product. If it touches allergens, the product goes to "under review" at once.
2. **Physical change to the product** (ingredients or allergens changed, anything on the package): a **new product** with its own barcode. The old one continues on its own line or is marked "discontinued". **Decided.**
3. **Rollback:** a new revision with the old data; admins revert at once.
4. **Discontinued:** stays visible, because people still have it at home.
5. **Removed:** only for junk or fake products; needs 200+ reputation or an admin.
6. **Merge of duplicates:** moves the barcode to the target; the source is marked merged; favorites follow `merged_into`.

For release, admin tools are enough (edit, merge, remove, restore, mark discontinued). Community voting on edits can follow after release.

### 4.7 Barcode and look-alike products — **Decided**

- The barcode is **unique**. A new formulation, or the same product from another plant or importer, has its own barcode (example: the same peanut butter made in two countries, each with a different allergen label).
- Users usually search by name and pick a similar-looking package, so search shows **every matching row**, each with its country of manufacture (and manufacturer and importer once #637 lands). Scanning stays the reliable way to reach the right product.
- **No** family grouping in search, and **no** old-to-new "replaced by" linking.

### 4.8 Barcode requirement vs cold-start growth — **Open**

Requiring a barcode improves reliability but would need physical scanning of thousands of products. Options:

| Option | Gives | Cost |
| --- | --- | --- |
| Import Israeli retail chains' price files (published under the price transparency law) | Thousands of products with barcode, name, manufacturer, country of manufacture, no scanning | No allergens; the files' terms of use need checking |
| Import from Open Food Facts (`scripts/import-openfoodfacts.dart`) | Barcode and allergens for part of the catalog | Partial coverage, varying quality; the script imports `allergens_tags` only, not may-contain traces |
| Keep barcode optional (as today) | Fast additions without the product in hand | Duplicates; such products cannot be found by scan |
| Read the barcode from a package photo | No live scan; step 1 already supports gallery images | Still needs a photo of the package |

Proposal: seed the catalog from the price files, fill allergens from Open Food Facts where available, and mark the rest "allergens unknown". Most users then complete allergens on an existing product instead of adding one. Keep the barcode optional when adding, but a product without a barcode cannot reach "checked" until someone adds one.

## 5. Proposed community release blockers — **Open**

Not yet opened as issues; waiting for the maintainer's decision.

1. Registered-only writes, with in-app account deletion.
2. Unchecked products shown in grey and never as "safe".
3. Approval through a server-side function, by reputation (extends #626); a product without a barcode cannot become "checked".
4. Label photo required when adding a product.
5. Admin moderation tools: edit, merge, remove, restore, mark discontinued.
6. Initial catalog import (price files and Open Food Facts), so the app does not open empty.

Already tracked: #624 (brand visibility and spam), #613 (forged feedback report fields), #637 (brand / manufacturer / importer split, post-launch).
