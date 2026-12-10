# Deterministic E2E Seed Script + Shared Fixture Manifest (#428) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Dart CLI `scripts/seed-e2e.dart` writes a fixed set of brands, products, product allergens and pending reviews (fixed UUIDs, fixed barcodes, fixed timestamps) into the **local** Supabase stack, idempotently. A fixture manifest that `test/` and `integration_test/` both import names every product, barcode, persona and prefs preset, so suites never use magic strings.

**Architecture:** One pure-Dart data file, `app/test_fixtures/e2e_fixture_data.dart` (no imports at all), is the single source of truth. The seed CLI imports it by relative path. So does the Flutter-side manifest `app/test_fixtures/e2e_fixtures.dart`, which re-exports it and adds personas, prefs presets and conversion to app models. The seeder follows the #427 precedent (`app/tool/schema_parity.dart` + `app/test/tool/`): pure, unit-tested logic in `app/tool/e2e_seed/` (config/guard, plan/row/request building, runner over an injected `SendRequest`), a thin `dart:io` HTTP sender, and an entry point `app/tool/seed_e2e.dart`. `scripts/seed-e2e.dart` is a 3-line wrapper that imports it, as the issue requires. Writes go through PostgREST with the local service-role key, which bypasses RLS and passes the `guard_profiles_is_admin` trigger. Idempotency: every run first purges the fixture scope, then re-inserts the exact manifest. The fixture scope is the reserved UUID range, the reserved barcode prefix, and the rows that reference those products.

**Tech Stack:** Dart 3.11 (`dart:io`, `dart:convert` only in the CLI path), Flutter 3.47.7 `flutter_test`, `shared_preferences` mock store, PostgREST (Supabase CLI 2.x local stack), `just`.

**Spec:** GitHub issue #428 (`gh issue view 428 --repo Maortz/allergy-detector`), parent epic #425. Inputs: #427 (local stack; `docs/testing/local-supabase-e2e.md`), #426 (framework decision: Flutter `integration_test`; `docs/testing/e2e-framework-decision.md` §5 admin promotion), #436 (goldens; `docs/testing/goldens.md`). Consumer: #431 (runner: up → reset → seed → run).

## Starting point

The worktree and branch `agent/issue-428-e2e-seed-fixtures` already exist (created from `origin/master` 2a08acb), and this plan is committed on it. **Start execution at Task 1.** Do not create branches and do not check out `master`.

## Placeholders used in commands

- `<repo>` = absolute path of the worktree on branch `agent/issue-428-e2e-seed-fixtures` (given in your dispatch prompt).
- `<flutter>` = absolute path of the Flutter binary; `<dart>` = the Dart binary next to it (`.../flutter/bin/dart`).
- `<scratch>` = your scratchpad directory.

## Global Constraints

- ONE shell command per tool call. No `&&`, `;` or `|` chaining (a single `| jq`/`| grep` filter on one command's output is OK, and so is a `>` redirect). Use `git -C <repo>` and `env -C <repo>/app ...`. Never `cd`.
- Never `git checkout master`, never force-push, never rebase, never merge PRs. Never touch the main checkout or other worktrees.
- **Never seed, reset or stop the shared stack** (project `allergy-detector` on 54321–54327, used by other agents). Live verification (Task 8) runs only against a throwaway copy with its own `project_id` and ports. Never `supabase stop --all`.
- The service-role key is never written to any file in the repo, never printed and never included in an exception message. It comes from the `SUPABASE_SERVICE_ROLE_KEY` env var or from `supabase status -o env` stdout. That stdout is parsed in memory and never echoed.
- The CLI refuses any API URL whose host is not exactly `127.0.0.1` or `localhost`.
- `app/test_fixtures/e2e_fixture_data.dart` and every file under `app/tool/e2e_seed/` + `app/tool/seed_e2e.dart` use **no `package:` imports** (the CLI runs on the plain Dart VM, without Flutter). Only `dart:` imports and relative imports are allowed. The data file has no imports at all. Tests pin this.
- Fixture IDs: `e2e00000-0000-4000-80KK-<12 hex>` with KK = `01` brand, `02` product, `03` pending review, `04` synthetic user. Fixture range: `e2e00000-0000-4000-8000-000000000000` … `e2e00000-0000-4000-80ff-ffffffffffff`.
- Fixture barcodes: 13 digits starting with `2990428`. Documented unknown barcode: `2990428999999`.
- Allergen catalog is **not** duplicated: fixtures reference the 8 `a0000000-…` IDs from `supabase/seed.sql`, and a test pins them against that file.
- Never `pumpAndSettle` in `app/test/search_scan_screen_test.dart` (this plan does not touch it). RTL-only: no LTR variants anywhere.
- Analyzer: CI runs `flutter analyze --no-fatal-infos` over the whole `app/` package, and the baseline is "No issues found!". Keep it at zero issues, **infos included**.
- No absolute home-directory paths or personal email addresses in any committed file, commit message, PR body or issue comment. Use `<repo>`.
- Commit footer (second `-m`): `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. The PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- No UI changes, so no theme-token work. A6 (`docs/superpowers/specs/2026-05-19-stitch-screens/index.md`) is **N/A**: no screen's Code/V-Spec/V-Art changes. Task 9 records this and skips the edit.

## Review Focus

1. **Prod URL or look-alike host.** `https://x.supabase.co`, `http://127.0.0.1.evil.example`, `http://localhost@evil.example`, `http://user@localhost` and `http://10.0.2.2:54321` must all be refused (exit 2) before any request. Pinned in Task 4 `requireLocalApiUrl` tests.
2. **Service-role key leaks.** It must not appear in `SeedConfig.toString()`, error messages or stdout when `supabase status` fails. Pinned in Task 4 (`toString` redaction test). Task 6's `_supabaseStatus` prints only stderr.
3. **Filter injection through the admin uid.** `--make-admin 'x&is_admin=eq.false'` (or any non-UUID) must be rejected before a request is built. Pinned in Task 4 `parseSeedArgs` tests.
4. **Unscoped deletes.** A `DELETE` with no filter wipes a whole table in a shared DB. Every `DeleteRows` must carry a filter scoped to fixture IDs, explicit IDs or the reserved barcode. Pinned in Task 5.
5. **Leftovers from earlier E2E runs.** These include a product created with the "unknown" barcode, a feedback report on a fixture product (that FK has no `ON DELETE CASCADE`), a review flipped to `approved`, and a product flipped to `verified`. Re-seeding must restore the exact manifest and keep the unknown barcode unknown. Pinned in Task 6 runner tests (scope query → purge feedback first) and in the Task 8 live mutation check.

---

## File map

| File | Status | Responsibility |
|---|---|---|
| `app/lib/core/prefs_keys.dart` | create | `PrefsKeys`: the SharedPreferences key strings, one source for app + fixtures |
| `app/lib/main.dart` | modify | `_loadProfileAndAllergens` / `_onProfileUpdated` use `PrefsKeys.*` (no behavior change) |
| `app/lib/services/theme_service.dart` | modify | `_storageKey` → `PrefsKeys.appearanceMode` |
| `app/test/unit/core/prefs_keys_test.dart` | create | pins key strings + ThemeService uses the shared key |
| `app/test_fixtures/e2e_fixture_data.dart` | create | **pure** fixture data: allergens (refs), brands, products, pending reviews, IDs, barcodes, search strings, base-seed facts |
| `app/test_fixtures/e2e_fixtures.dart` | create | Flutter-side manifest: re-export + `E2ePersona` prefs presets, expected status/visibility, `toProduct()`, app catalog |
| `app/test/e2e_fixtures/e2e_fixture_data_test.dart` | create | data invariants + AC coverage + pin vs `supabase/seed.sql` + import-free guard |
| `app/test/e2e_fixtures/e2e_fixtures_test.dart` | create | real `UserProfile.statusFor` vs declared expectations, filters, prefs presets |
| `app/tool/e2e_seed/seed_config.dart` | create | arg parsing, `supabase status -o env` parsing, localhost guard, config resolution |
| `app/tool/e2e_seed/seed_plan.dart` | create | row builders, `SeedStep`s, PostgREST request building |
| `app/tool/e2e_seed/seed_runner.dart` | create | `runSeed` / `setAdmin` over an injected `SendRequest` |
| `app/tool/e2e_seed/http_sender.dart` | create | thin `dart:io` `HttpClient` implementation of `SendRequest` |
| `app/tool/seed_e2e.dart` | create | CLI `main`: wiring, exit codes 0/1/2 |
| `scripts/seed-e2e.dart` | create | wrapper the issue names; forwards to `app/tool/seed_e2e.dart` |
| `app/test/tool/e2e_seed_config_test.dart` | create | config/guard/args tests |
| `app/test/tool/e2e_seed_plan_test.dart` | create | plan/row/request tests + package-import guard |
| `app/test/tool/e2e_seed_runner_test.dart` | create | runner tests with a recording fake sender |
| `scripts/README.md` | create | AC README: usage, safety, persona table, product table, how to add a fixture, limits |
| `Justfile` | modify | `e2e-seed`, `e2e-admin` recipes |
| `docs/testing/local-supabase-e2e.md` | modify | "Seed E2E fixtures" pointer section |
| `docs/testing/goldens.md` | modify | Data row: manifest landed; pilot goldens keep `GoldenFixtures` (no baseline churn) |
| `CLAUDE.md` | modify | `scripts/` line mentions `seed-e2e.dart` |

**Why `app/test_fixtures/`:** files outside `lib/` are never compiled into the app bundle. `test/` and `integration_test/` sit at the same depth, so both import it as `../test_fixtures/e2e_fixtures.dart`, or `../../test_fixtures/...` from a subfolder. `flutter analyze` covers it (whole package). The seed CLI reaches the pure half by relative path, `app/tool/e2e_seed/*.dart` → `../../test_fixtures/e2e_fixture_data.dart`, so UUIDs and barcodes exist in exactly one place.

**Out of scope, but note it in the PR body:** `BrandService`/`Brand` read and write the columns `name`, `is_verified`, `last_updated`, which do not exist on `brands` (the schema has `name_he`, `trust_score`). The fixtures follow the schema. "Trusted" means `trust_score >= 0.7`, the `BrandCard` threshold. Do not fix it here.

---

### Task 1: `PrefsKeys`, one source for SharedPreferences keys

**Files:**
- Create: `app/lib/core/prefs_keys.dart`
- Modify: `app/lib/main.dart` (`_loadProfileAndAllergens` ~L139-147, `_onProfileUpdated` ~L189-222)
- Modify: `app/lib/services/theme_service.dart` (`_storageKey`)
- Test: `app/test/unit/core/prefs_keys_test.dart`

**Interfaces:**
- Produces: `abstract final class PrefsKeys` with `static const String` members `selectedAllergenIds = 'selected_allergen_ids'`, `hasCompletedOnboarding = 'has_completed_onboarding'`, `displayName = 'display_name'`, `email = 'email'`, `avatarData = 'avatar_data'`, `productFilterLevel = 'product_filter_level'`, `appearanceMode = 'appearance_mode'`, `legacyIsAdmin = 'is_admin'`. Task 3 consumes it.

- [ ] **Step 1: Write the failing test** `app/test/unit/core/prefs_keys_test.dart`

```dart
import 'package:app/core/prefs_keys.dart';
import 'package:app/services/theme_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('keys keep their persisted values (renaming one loses user data)', () {
    expect(PrefsKeys.selectedAllergenIds, 'selected_allergen_ids');
    expect(PrefsKeys.hasCompletedOnboarding, 'has_completed_onboarding');
    expect(PrefsKeys.displayName, 'display_name');
    expect(PrefsKeys.email, 'email');
    expect(PrefsKeys.avatarData, 'avatar_data');
    expect(PrefsKeys.productFilterLevel, 'product_filter_level');
    expect(PrefsKeys.appearanceMode, 'appearance_mode');
    expect(PrefsKeys.legacyIsAdmin, 'is_admin');
  });

  test('ThemeService stores the appearance under PrefsKeys.appearanceMode',
      () async {
    SharedPreferences.setMockInitialValues({});
    await ThemeService.save(ThemeMode.dark);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(PrefsKeys.appearanceMode), 'dark');
  });
}
```

- [ ] **Step 2: Run it and check that it fails**

Run: `env -C <repo>/app <flutter> test test/unit/core/prefs_keys_test.dart`
Expected: FAIL with a compile error (`prefs_keys.dart` not found).

- [ ] **Step 3: Create `app/lib/core/prefs_keys.dart`**

Add a `///` doc that says the class is the single source for local-profile/app-setting keys, shared with the E2E fixture manifest (#428), and that values must never change (they are persisted on devices). Then refactor: every string literal key in `main.dart` (`getStringList('selected_allergen_ids')`, `getBool('has_completed_onboarding')`, `display_name`, `email`, `avatar_data`, `product_filter_level`, `remove('is_admin')`) becomes the matching `PrefsKeys.*`, and `ThemeService._storageKey` is deleted in favor of `PrefsKeys.appearanceMode` (import `../core/prefs_keys.dart`). Change nothing else.

- [ ] **Step 4: Run the new test plus the affected suites**

Run: `env -C <repo>/app <flutter> test test/unit/core/prefs_keys_test.dart test/unit/services/theme_service_test.dart`
Expected: `All tests passed!`

- [ ] **Step 5: Check that no key literal is left behind**

Run: `grep -n -E "'(selected_allergen_ids|has_completed_onboarding|display_name|avatar_data|product_filter_level|appearance_mode|is_admin)'" <repo>/app/lib/main.dart <repo>/app/lib/services/theme_service.dart`
Expected: no output (exit 1).

- [ ] **Step 6: Commit**

Run: `git -C <repo> add app/lib/core/prefs_keys.dart app/lib/main.dart app/lib/services/theme_service.dart app/test/unit/core/prefs_keys_test.dart`
Run: `git -C <repo> commit -m "refactor(prefs): single PrefsKeys source for local profile keys (#428)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: Pure fixture data (single source of truth)

**Files:**
- Create: `app/test_fixtures/e2e_fixture_data.dart`
- Test: `app/test/e2e_fixtures/e2e_fixture_data_test.dart`

**Interfaces:**
- Produces (all in `e2e_fixture_data.dart`, no imports):
  - enums `FixtureSeverity { contains('contains'), mayContain('may_contain') }` with `final String wire`; `FixtureStatus { safe, caution, avoid }`; `FixtureReviewStatus { pending, approved, rejected }` (wire = `name`); `FixtureReportStatus { contains('contains'), mayContain('may_contain'), absent('absent') }` with `wire`.
  - value classes (all `final class`, const ctors): `FixtureAllergen({id, nameHe, nameEn})`; `FixtureBrand({key, id, nameHe, String? nameEn, double trustScore})`; `FixtureAllergenLink.contains(allergenId)` / `.mayContain(allergenId)` with fields `allergenId`, `severity`; `FixtureProduct({key, id, nameHe, barcode, expectedWithPeanutMilk, String? brandId, String? category, String? ingredients, String? imageUrl, bool isKosher = false, bool verified = false, List<FixtureAllergenLink> allergens = const []})`; `FixtureAllergenReport(allergenId, status)`; `FixturePendingReview({key, id, productId, status, createdAt, reports = const [], contributorNote, rejectionReason, reviewedAt, contributorId = E2eIds.contributor, reviewerId})`.
  - namespaces `E2eIds`, `E2eTimestamps`, `E2eBarcodes`, `E2eSearch`, `E2eAllergens`, `E2eBrands`, `E2eProducts`, `E2ePendingReviews`, `E2eBaseSeed`, with the exact members shown below.

- [ ] **Step 1: Write the failing test** `app/test/e2e_fixtures/e2e_fixture_data_test.dart`

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../test_fixtures/e2e_fixture_data.dart';

final _fixtureUuid = RegExp(r'^e2e00000-0000-4000-80(0[1-4])-[0-9a-f]{12}$');
final _hebrew = RegExp(r'[֐-׿]');
final _latin = RegExp(r'[A-Za-z]');

bool _inFixtureRange(String id) =>
    id.compareTo(E2eIds.rangeLow) >= 0 && id.compareTo(E2eIds.rangeHigh) <= 0;

/// `flutter test` runs from app/, so the repo's seed is one level up.
String _seedSql() => File('../supabase/seed.sql').readAsStringSync();

Iterable<String> _allNames() => [
      for (final p in E2eProducts.all) p.nameHe,
      ...E2eBaseSeed.productNames,
    ];

void main() {
  group('ids', () {
    test('every fixture uuid is unique, well-formed and in the fixture range',
        () {
      final ids = [
        for (final b in E2eBrands.all) b.id,
        for (final p in E2eProducts.all) p.id,
        for (final r in E2ePendingReviews.all) r.id,
        E2eIds.contributor,
        E2eIds.reviewer,
      ];
      expect(ids.toSet(), hasLength(ids.length));
      for (final id in ids) {
        expect(id, matches(_fixtureUuid));
        expect(_inFixtureRange(id), isTrue, reason: id);
      }
    });

    test('the table code in each uuid matches its table', () {
      String code(String id) => _fixtureUuid.firstMatch(id)!.group(1)!;
      expect(E2eBrands.all.map((b) => code(b.id)).toSet(), {'01'});
      expect(E2eProducts.all.map((p) => code(p.id)).toSet(), {'02'});
      expect(E2ePendingReviews.all.map((r) => code(r.id)).toSet(), {'03'});
      expect({code(E2eIds.contributor), code(E2eIds.reviewer)}, {'04'});
    });
  });

  group('barcodes', () {
    test('unique, 13 digits, reserved prefix', () {
      final codes = E2eProducts.all.map((p) => p.barcode).toList();
      expect(codes.toSet(), hasLength(codes.length));
      for (final c in codes) {
        expect(c, matches(RegExp(r'^\d{13}$')));
        expect(c, startsWith(E2eBarcodes.reservedPrefix));
      }
    });

    test('known barcode is seeded, unknown barcode is reserved but never seeded',
        () {
      final codes = E2eProducts.all.map((p) => p.barcode).toSet();
      expect(codes, contains(E2eBarcodes.known));
      expect(E2eBarcodes.unknown, matches(RegExp(r'^\d{13}$')));
      expect(E2eBarcodes.unknown, startsWith(E2eBarcodes.reservedPrefix));
      expect(codes, isNot(contains(E2eBarcodes.unknown)));
    });
  });

  group('product matrix (#428 AC)', () {
    test('no allergens', () {
      expect(E2eProducts.noAllergens.allergens, isEmpty);
    });

    test('may_contain milk only', () {
      final links = E2eProducts.mayContainMilk.allergens;
      expect(links, hasLength(1));
      expect(links.single.allergenId, E2eAllergens.dairyId);
      expect(links.single.severity, FixtureSeverity.mayContain);
    });

    test('contains peanut / contains peanut + may_contain milk', () {
      expect(
        E2eProducts.containsPeanut.allergens
            .map((l) => (l.allergenId, l.severity)),
        [(E2eAllergens.peanutsId, FixtureSeverity.contains)],
      );
      expect(
        E2eProducts.containsPeanutMayContainMilk.allergens
            .map((l) => (l.allergenId, l.severity))
            .toSet(),
        {
          (E2eAllergens.peanutsId, FixtureSeverity.contains),
          (E2eAllergens.dairyId, FixtureSeverity.mayContain),
        },
      );
    });

    test('only unselected allergens (sesame)', () {
      final ids = E2eProducts.unselectedOnly.allergens.map((l) => l.allergenId);
      expect(ids, isNotEmpty);
      expect(ids.toSet().intersection(E2eAllergens.peanutMilkIds), isEmpty);
    });

    test('contains every catalog allergen', () {
      final links = E2eProducts.everyAllergen.allergens;
      expect(links.every((l) => l.severity == FixtureSeverity.contains), isTrue);
      expect(links.map((l) => l.allergenId).toSet(),
          E2eAllergens.all.map((a) => a.id).toSet());
    });

    test('no brand / no image / long Hebrew name / bidi name', () {
      expect(E2eProducts.noBrand.brandId, isNull);
      expect(E2eProducts.noImage.imageUrl, isNull);
      expect(E2eProducts.longHebrewName.nameHe.length, greaterThanOrEqualTo(80));
      expect(E2eProducts.mixedBidi.nameHe, matches(_hebrew));
      expect(E2eProducts.mixedBidi.nameHe, matches(_latin));
    });

    test('ingredients mention a contained, selected allergen by catalog name',
        () {
      final p = E2eProducts.ingredientsHighlight;
      final keywords = p.allergens
          .where((l) => l.severity == FixtureSeverity.contains)
          .where((l) => E2eAllergens.peanutMilkIds.contains(l.allergenId))
          .map((l) => E2eAllergens.byId(l.allergenId).nameHe);
      expect(keywords.any(p.ingredients!.contains), isTrue);
    });

    test('verified and unverified variants', () {
      expect(E2eProducts.noAllergens.verified, isTrue);
      expect(E2eProducts.unverified.verified, isFalse);
    });

    test('every brand / allergen reference resolves; no duplicate links', () {
      final brandIds = E2eBrands.all.map((b) => b.id).toSet();
      final allergenIds = E2eAllergens.all.map((a) => a.id).toSet();
      for (final p in E2eProducts.all) {
        if (p.brandId != null) expect(brandIds, contains(p.brandId), reason: p.key);
        final pairs = p.allergens.map((l) => (l.allergenId, l.severity)).toList();
        expect(pairs.toSet(), hasLength(pairs.length), reason: p.key);
        for (final l in p.allergens) {
          expect(allergenIds, contains(l.allergenId), reason: p.key);
        }
      }
    });

    test('product keys are unique', () {
      final keys = E2eProducts.all.map((p) => p.key).toList();
      expect(keys.toSet(), hasLength(keys.length));
    });
  });

  group('search', () {
    test('>= 12 products share the series prefix, and nothing else contains it',
        () {
      expect(E2eProducts.searchSeries.length, greaterThanOrEqualTo(12));
      final matching =
          _allNames().where((n) => n.contains(E2eSearch.seriesPrefix)).toList();
      expect(matching, E2eProducts.searchSeries.map((p) => p.nameHe).toList());
    });

    test('the zero-result query matches no product or brand name', () {
      final q = E2eSearch.zeroResultQuery;
      expect(q.trim(), isNotEmpty);
      expect(_allNames().where((n) => n.contains(q)), isEmpty);
      expect(E2eBrands.all.where((b) => b.nameHe.contains(q)), isEmpty);
    });

    test('every product name is unique and no name contains another', () {
      final names = _allNames().toList();
      for (final a in names) {
        expect(names.where((b) => b.contains(a)), [a], reason: a);
      }
    });
  });

  group('brands', () {
    test('>= 5 brands covering trusted, unverified, Hebrew, English, long', () {
      expect(E2eBrands.all.length, greaterThanOrEqualTo(5));
      expect(E2eBrands.trusted.trustScore, greaterThanOrEqualTo(0.7));
      expect(E2eBrands.unverified.trustScore, lessThan(0.7));
      expect(E2eBrands.hebrewOnly.nameEn, isNull);
      expect(E2eBrands.hebrewOnly.nameHe, matches(_hebrew));
      expect(E2eBrands.englishName.nameHe, isNot(matches(_hebrew)));
      expect(E2eBrands.longName.nameHe.length, greaterThanOrEqualTo(50));
    });
  });

  group('pending reviews', () {
    List<FixturePendingReview> withStatus(FixtureReviewStatus s) =>
        E2ePendingReviews.all.where((r) => r.status == s).toList();

    test('>= 3 pending, >= 1 approved, >= 1 rejected', () {
      expect(withStatus(FixtureReviewStatus.pending).length,
          greaterThanOrEqualTo(3));
      expect(withStatus(FixtureReviewStatus.approved), isNotEmpty);
      expect(withStatus(FixtureReviewStatus.rejected), isNotEmpty);
    });

    test('pending queue order is strictly by created_at (deterministic)', () {
      final pending = withStatus(FixtureReviewStatus.pending);
      for (var i = 1; i < pending.length; i++) {
        expect(
          DateTime.parse(pending[i - 1].createdAt)
              .isBefore(DateTime.parse(pending[i].createdAt)),
          isTrue,
        );
      }
      expect(E2ePendingReviews.pendingInQueueOrder, pending);
    });

    test('decided reviews carry reviewer + reviewed_at; pending carry neither',
        () {
      for (final r in E2ePendingReviews.all) {
        final decided = r.status != FixtureReviewStatus.pending;
        expect(r.reviewedAt != null, decided, reason: r.key);
        expect(r.reviewerId != null, decided, reason: r.key);
        expect(r.rejectionReason != null,
            r.status == FixtureReviewStatus.rejected, reason: r.key);
      }
    });

    test('reviews point at fixture products and catalog allergens', () {
      final productIds = E2eProducts.all.map((p) => p.id).toSet();
      final allergenIds = E2eAllergens.all.map((a) => a.id).toSet();
      for (final r in E2ePendingReviews.all) {
        expect(productIds, contains(r.productId), reason: r.key);
        for (final rep in r.reports) {
          expect(allergenIds, contains(rep.allergenId), reason: r.key);
        }
      }
    });
  });

  test('every timestamp is a fixed UTC instant', () {
    final stamps = [
      E2eTimestamps.catalog,
      for (final r in E2ePendingReviews.all) ...[r.createdAt, ?r.reviewedAt],
    ];
    for (final s in stamps) {
      expect(s, endsWith('Z'));
      expect(DateTime.parse(s).isUtc, isTrue);
    }
  });

  group('pinned to supabase/seed.sql (no duplicated catalog drift)', () {
    test('allergen ids and Hebrew names match the base seed exactly', () {
      final rows = RegExp(
        r"\('(a0000000-0000-0000-0000-\d{12})', '([^']+)', '([^']+)'\)",
      ).allMatches(_seedSql()).map((m) => (m.group(1)!, m.group(2)!)).toSet();
      expect(rows, E2eAllergens.all.map((a) => (a.id, a.nameHe)).toSet());
    });

    test('base pending review ids and product names match the base seed', () {
      final sql = _seedSql();
      expect(
        RegExp(r"\(\s*'(e0000000-0000-0000-0000-\d{12})'")
            .allMatches(sql)
            .map((m) => m.group(1)!)
            .toSet(),
        E2eBaseSeed.pendingReviewIds.toSet(),
      );
      expect(
        // Anchored on the barcode that follows the name, so product_allergens
        // rows ('c…', 'a…', …) never match.
        RegExp(r"\('c0000000-0000-0000-0000-\d{12}', '([^']+)', '\d+'")
            .allMatches(sql)
            .map((m) => m.group(1)!)
            .toSet(),
        E2eBaseSeed.productNames.toSet(),
      );
    });

    test('pending queue length after a db reset = fixtures + base seed', () {
      expect(
        E2eBaseSeed.pendingQueueLengthAfterReset,
        E2ePendingReviews.pendingInQueueOrder.length +
            E2eBaseSeed.pendingReviewIds.length,
      );
    });
  });

  test('the data file stays import-free (the seed CLI runs without Flutter)',
      () {
    final src = File('test_fixtures/e2e_fixture_data.dart').readAsStringSync();
    expect(
      RegExp(r'^\s*(import|export|part)\s', multiLine: true).hasMatch(src),
      isFalse,
    );
  });
}
```

Note: `?r.reviewedAt` is the Dart 3.8+ null-aware list element (SDK floor is 3.11). If the analyzer rejects it, write `if (r.reviewedAt != null) r.reviewedAt!`.

- [ ] **Step 2: Run it and check that it fails**

Run: `env -C <repo>/app <flutter> test test/e2e_fixtures/e2e_fixture_data_test.dart`
Expected: FAIL with a compile error (`e2e_fixture_data.dart` not found).

- [ ] **Step 3: Create `app/test_fixtures/e2e_fixture_data.dart` with exactly these values**

File header comment (required content): the purpose (#428), **"PURE DART, NO IMPORTS"** with the reason (the seed CLI imports it on the plain Dart VM), and the ID/barcode/timestamp conventions from Global Constraints. Each fixture gets a one-line `///` doc naming the AC row it covers. Enums and classes follow the Interfaces block above. The values are decisions; copy them verbatim:

```dart
abstract final class E2eIds {
  static const rangeLow = 'e2e00000-0000-4000-8000-000000000000';
  static const rangeHigh = 'e2e00000-0000-4000-80ff-ffffffffffff';
  /// Synthetic contributor/reviewer uids (no auth.users row; pending_reviews
  /// has no FK on them). My-reviews suites must PATCH contributor_id to the
  /// test's own anonymous uid.
  static const contributor = 'e2e00000-0000-4000-8004-000000000001';
  static const reviewer = 'e2e00000-0000-4000-8004-000000000002';
}

abstract final class E2eTimestamps {
  /// created_at of every fixture brand and product.
  static const catalog = '2026-01-01T00:00:00Z';
}

abstract final class E2eBarcodes {
  static const reservedPrefix = '2990428';
  /// Scan → product details (resolves to [E2eProducts.containsPeanut]).
  static const known = '2990428000003';
  /// Scan miss → add-product CTA. Reserved, never seeded; re-seeding deletes
  /// any product an earlier run created with it.
  static const unknown = '2990428999999';
}

abstract final class E2eSearch {
  /// Shared by [E2eProducts.searchSeries] (list-scroll fixture).
  static const seriesPrefix = 'סדרת בדיקה';
  /// Returns zero products (pinned against fixtures + base seed).
  static const zeroResultQuery = 'אין-כזה-מוצר-e2e-zzz';
}

/// The base catalog from supabase/seed.sql — referenced, never re-inserted.
abstract final class E2eAllergens {
  static const peanutsId = 'a0000000-0000-0000-0000-000000000001';
  static const treeNutsId = 'a0000000-0000-0000-0000-000000000002';
  static const eggsId = 'a0000000-0000-0000-0000-000000000003';
  static const dairyId = 'a0000000-0000-0000-0000-000000000004';
  static const glutenId = 'a0000000-0000-0000-0000-000000000005';
  static const soyId = 'a0000000-0000-0000-0000-000000000006';
  static const sesameId = 'a0000000-0000-0000-0000-000000000007';
  static const fishId = 'a0000000-0000-0000-0000-000000000008';

  static const peanuts = FixtureAllergen(id: peanutsId, nameHe: 'בוטנים', nameEn: 'Peanuts');
  static const treeNuts = FixtureAllergen(id: treeNutsId, nameHe: 'אגוזים', nameEn: 'Tree Nuts');
  static const eggs = FixtureAllergen(id: eggsId, nameHe: 'ביצים', nameEn: 'Eggs');
  static const dairy = FixtureAllergen(id: dairyId, nameHe: 'חלב', nameEn: 'Dairy');
  static const gluten = FixtureAllergen(id: glutenId, nameHe: 'גלוטן', nameEn: 'Gluten');
  static const soy = FixtureAllergen(id: soyId, nameHe: 'סויה', nameEn: 'Soy');
  static const sesame = FixtureAllergen(id: sesameId, nameHe: 'שומשום', nameEn: 'Sesame');
  static const fish = FixtureAllergen(id: fishId, nameHe: 'דגים', nameEn: 'Fish');

  static const all = [peanuts, treeNuts, eggs, dairy, gluten, soy, sesame, fish];

  /// The allergen set every "peanut + milk" persona selects.
  static const peanutMilkIds = {peanutsId, dairyId};

  /// Throws [StateError] for an id outside the catalog.
  static FixtureAllergen byId(String id) => ...;
}

abstract final class E2eBrands {
  static const trustedId = 'e2e00000-0000-4000-8001-000000000001';
  static const unverifiedId = 'e2e00000-0000-4000-8001-000000000002';
  static const hebrewOnlyId = 'e2e00000-0000-4000-8001-000000000003';
  static const englishNameId = 'e2e00000-0000-4000-8001-000000000004';
  static const longNameId = 'e2e00000-0000-4000-8001-000000000005';

  /// trust_score >= 0.7 renders the verified badge (BrandCard threshold).
  static const trusted = FixtureBrand(key: 'trusted', id: trustedId, nameHe: 'מזון אמין', nameEn: 'Trusted Foods', trustScore: 0.95);
  static const unverified = FixtureBrand(key: 'unverified', id: unverifiedId, nameHe: 'מותג חדש', nameEn: 'New Brand', trustScore: 0.2);
  static const hebrewOnly = FixtureBrand(key: 'hebrewOnly', id: hebrewOnlyId, nameHe: 'מאפיית הכפר', trustScore: 0.6);
  static const englishName = FixtureBrand(key: 'englishName', id: englishNameId, nameHe: 'Northwind Snacks', nameEn: 'Northwind Snacks', trustScore: 0.75);
  static const longName = FixtureBrand(key: 'longName', id: longNameId, nameHe: 'החברה המאוחדת לייצור ושיווק מוצרי מזון טבעיים ואורגניים בע״מ', nameEn: 'United Natural and Organic Food Manufacturing and Marketing Ltd.', trustScore: 0.5);

  static const all = [trusted, unverified, hebrewOnly, englishName, longName];

  /// null for a null id; throws [StateError] for an unknown id.
  static FixtureBrand? byId(String? id) => ...;
}
```

`E2eProducts`: one `static const` per named product, `static final searchSeries`, and `static final all = [...named, ...searchSeries]`. IDs are `e2e00000-0000-4000-8002-0000000000NN`, barcodes `2990428000NNN` with NN as below (`P` = peanutsId, `D` = dairyId, `S` = sesameId, `Y` = soyId; `c`/`m` = `FixtureAllergenLink.contains`/`.mayContain`):

| NN | key | nameHe | brand | category | ingredients | kosher | verified | allergens | expectedWithPeanutMilk |
|---|---|---|---|---|---|---|---|---|---|
| 01 | `noAllergens` | `פריכיות אורז טבעיות` | trusted | `חטיפים` | `אורז מלא, מלח ים` | true | **true** | — | safe |
| 02 | `mayContainMilk` | `עוגיות שיבולת שועל` | trusted | `מאפים` | `שיבולת שועל, סוכר, שמן צמחי. עלול להכיל חלב.` | true | false | m(D) | caution |
| 03 | `containsPeanut` | `חטיף תירס בוטנים` | unverified | `חטיפים` | null | false | false | c(P) | avoid |
| 04 | `containsPeanutMayContainMilk` | `טבלת שוקולד עם בוטנים` | englishName | `ממתקים` | `סוכר, חמאת קקאו, בוטנים (12%). עלול להכיל חלב.` | true | false | c(P), m(D) | avoid |
| 05 | `unselectedOnly` | `חלווה שומשום` | hebrewOnly | `ממתקים` | `טחינה גולמית, סוכר, תמצית וניל` | true | false | c(S) | safe |
| 06 | `everyAllergen` | `מאפה מסיבה מכל הבא ליד` | longName | `מאפים` | `קמח חיטה, חמאה, ביצים, בוטנים, אגוזים, סויה, שומשום, דגים` | false | false | c(all 8, catalog order) | avoid |
| 07 | `noBrand` | `לחם כפרי פרוס` | **null** | `לחמים` | `קמח מלא, מים, שמרים, מלח` | true | false | — | safe |
| 08 | `noImage` | `קרקר מלוח` | hebrewOnly | `קרקרים` | null | true | false | — | safe |
| 09 | `longHebrewName` | `חטיף דגנים מלאים בציפוי קקאו עם חתיכות פירות יער מיובשים וצימוקים מתוקים במיוחד לארוחת עשר בבית הספר` | longName | `חטיפים` | null | true | false | — | safe |
| 10 | `mixedBidi` | `חטיף Crunchy Bites בטעם BBQ` | englishName | `חטיפים` | null | false | false | — | safe |
| 11 | `ingredientsHighlight` | `ממרח בוטנים טבעי` | unverified | `ממרחים` | `בוטנים קלויים (100%), מלח ים` | true | false | c(P) | avoid |
| 12 | `unverified` | `יוגורט סויה בטעם וניל` | unverified | `קירור` | `משקה סויה, סוכר, תרביות חיות` | true | **false** | c(Y) | safe |
| 13–24 | `series01`…`series12` | `סדרת בדיקה 01`…`סדרת בדיקה 12` | trusted | `חטיפים` | null | true | false | — | safe |

`imageUrl` is null for every fixture. Network images are nondeterministic (same rule as `docs/testing/goldens.md`), so `noImage` is the designated placeholder fixture. Build `searchSeries` with `List.unmodifiable(List.generate(12, ...))`: product number `n = 13 + i`, id suffix `n.toString().padLeft(12, '0')`, barcode `'2990428${n.toString().padLeft(6, '0')}'`, name `'${E2eSearch.seriesPrefix} ${(i + 1).toString().padLeft(2, '0')}'`, key `'series${(i + 1).toString().padLeft(2, '0')}'`.

`E2ePendingReviews` (`static final`, `productId: E2eProducts.<x>.id`, ids `e2e00000-0000-4000-8003-00000000000N`):

| N | key | product | status | createdAt | reviewedAt | reviewer | reports | note / reason |
|---|---|---|---|---|---|---|---|---|
| 1 | `pendingFirst` | `unverified` | pending | `2026-01-02T08:00:00Z` | — | — | soy contains, dairy absent | note `צילמתי את רשימת הרכיבים בסניף.` |
| 2 | `pendingSecond` | `unselectedOnly` | pending | `2026-01-02T09:00:00Z` | — | — | sesame contains | note null |
| 3 | `pendingThird` | `longHebrewName` | pending | `2026-01-02T10:00:00Z` | — | — | gluten mayContain, treeNuts absent | note `המידע מעודכן לאריזה החדשה.` |
| 4 | `approved` | `noAllergens` | approved | `2026-01-01T12:00:00Z` | `2026-01-01T18:00:00Z` | `E2eIds.reviewer` | — | — |
| 5 | `rejected` | `noBrand` | rejected | `2026-01-01T13:00:00Z` | `2026-01-01T19:00:00Z` | `E2eIds.reviewer` | gluten contains | reason `המידע אינו תואם לאריזה` |

Also `static final all = [pendingFirst, pendingSecond, pendingThird, approved, rejected]` and `static final pendingInQueueOrder = [pendingFirst, pendingSecond, pendingThird]`. The queue is ordered by `created_at` ascending, and the base-seed reviews get `now()` at reset, so the fixture reviews are always the first three.

```dart
/// Facts about supabase/seed.sql the suites meet but this seed never writes.
abstract final class E2eBaseSeed {
  static const pendingReviewIds = [
    'e0000000-0000-0000-0000-000000000001',
    'e0000000-0000-0000-0000-000000000002',
  ];
  static const productNames = ['חטיף בוטנים', 'רוגלך שוקולד', 'קרקר גלוטן פרי'];
  /// Valid only right after `supabase db reset` (base reviews are not
  /// re-seeded by seed-e2e).
  static const pendingQueueLengthAfterReset = 5;
}
```

- [ ] **Step 4: Run the test**

Run: `env -C <repo>/app <flutter> test test/e2e_fixtures/e2e_fixture_data_test.dart`
Expected: `All tests passed!` If a length/substring assertion fails, fix the **data**, not the assertion. Exception: if a base-seed regex fails to match `seed.sql` formatting, read the file and fix the regex.

- [ ] **Step 5: Analyze the new dir**

Run: `env -C <repo>/app <flutter> analyze --no-fatal-infos test_fixtures test/e2e_fixtures`
Expected: `No issues found!`

- [ ] **Step 6: Commit**

Run: `git -C <repo> add app/test_fixtures/e2e_fixture_data.dart app/test/e2e_fixtures/e2e_fixture_data_test.dart`
Run: `git -C <repo> commit -m "test(e2e): pure fixture data, the single source for seed + manifest (#428)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 3: Flutter-side manifest: personas, prefs presets, expected statuses

**Files:**
- Create: `app/test_fixtures/e2e_fixtures.dart`
- Test: `app/test/e2e_fixtures/e2e_fixtures_test.dart`

**Interfaces:**
- Consumes: Task 1 `PrefsKeys`; Task 2 data (re-exported).
- Produces:
  - `export 'e2e_fixture_data.dart';`
  - `FixtureStatus expectedStatusFor(Set<String> allergenIds, FixtureProduct product)`: empty set → `safe`; a set equal to `E2eAllergens.peanutMilkIds` → `product.expectedWithPeanutMilk`; anything else → throws `StateError('no declared expectations for allergen set ...')`.
  - `extension FixtureStatusApp on FixtureStatus { AllergenStatus get appStatus }` (exhaustive `switch`).
  - `extension FixtureProductApp on FixtureProduct { Product toProduct() }`: maps id/nameHe/barcode/brandId/ingredients/imageUrl/isKosher; `brandNameHe`/`brandTrustScore` from `E2eBrands.byId`; `allergens` → `ProductAllergen(allergenId, allergenNameHe: E2eAllergens.byId(id).nameHe, severity: link.severity.wire)`.
  - `abstract final class E2eAppCatalog { static final List<Allergen> allergens; }`: the 8 allergens as app `Allergen`s (id, nameHe, nameEn).
  - `enum E2ePersona { fresh, peanutMilk, peanutMilkShowAll, safeOnly, noAllergens, darkMode }` with const fields `bool onboarded`, `Set<String> allergenIds`, `ProductFilterLevel filterLevel` (default `cautionAndAbove`), `String? appearanceMode`; getters `UserProfile profile`, `Map<String, Object> prefs`; methods `FixtureStatus expectedStatus(FixtureProduct p)`, `bool lists(FixtureProduct p)` (= `filterLevel.allows(expectedStatus(p).appStatus)`), `Future<void> applyTo(SharedPreferences prefs)` (clear, then write each `prefs` entry with `setBool`/`setString`/`setStringList` by value type).

Persona values (write `<String>{}`: a bare `{}` is a Map literal): `fresh(onboarded: false, allergenIds: <String>{})`; `peanutMilk(onboarded: true, allergenIds: E2eAllergens.peanutMilkIds)`; `peanutMilkShowAll(... peanutMilkIds, filterLevel: ProductFilterLevel.showAll)`; `safeOnly(... peanutMilkIds, filterLevel: ProductFilterLevel.safeOnly)`; `noAllergens(onboarded: true, allergenIds: <String>{})`; `darkMode(... peanutMilkIds, appearanceMode: 'dark')`.

`prefs` rule: an onboarded persona writes `PrefsKeys.selectedAllergenIds` (the list **sorted**), `PrefsKeys.hasCompletedOnboarding: true` and `PrefsKeys.productFilterLevel: filterLevel.storageValue`. A non-null `appearanceMode` adds `PrefsKeys.appearanceMode`. `fresh` is therefore `{}`. Doc comment on the file: the import paths for `test/` (`../test_fixtures/e2e_fixtures.dart`, deeper: `../../`) and `integration_test/` (`../test_fixtures/e2e_fixtures.dart`); use `SharedPreferences.setMockInitialValues(persona.prefs)` in widget tests and `persona.applyTo(await SharedPreferences.getInstance())` on a device before `pumpWidget`.

- [ ] **Step 1: Write the failing test** `app/test/e2e_fixtures/e2e_fixtures_test.dart`

```dart
import 'package:app/core/prefs_keys.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/services/theme_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../test_fixtures/e2e_fixtures.dart';

void main() {
  group('status matrix', () {
    for (final persona in E2ePersona.values) {
      test('${persona.name}: UserProfile.statusFor matches every declared '
          'expectation', () {
        for (final p in E2eProducts.all) {
          expect(
            persona.profile.statusFor(p.toProduct()),
            persona.expectedStatus(p).appStatus,
            reason: p.key,
          );
        }
      });
    }

    test('peanutMilk verdicts match the #428 AC table', () {
      final s = E2ePersona.peanutMilk.expectedStatus;
      expect(s(E2eProducts.noAllergens), FixtureStatus.safe);
      expect(s(E2eProducts.mayContainMilk), FixtureStatus.caution);
      expect(s(E2eProducts.containsPeanut), FixtureStatus.avoid);
      expect(s(E2eProducts.containsPeanutMayContainMilk), FixtureStatus.avoid);
      expect(s(E2eProducts.unselectedOnly), FixtureStatus.safe);
      expect(s(E2eProducts.everyAllergen), FixtureStatus.avoid);
    });

    test('noAllergens and fresh see every product as safe', () {
      for (final p in E2eProducts.all) {
        expect(E2ePersona.noAllergens.expectedStatus(p), FixtureStatus.safe);
        expect(E2ePersona.fresh.expectedStatus(p), FixtureStatus.safe);
      }
    });

    test('expectations are refused for an undeclared allergen set', () {
      expect(
        () => expectedStatusFor({E2eAllergens.sesameId}, E2eProducts.noAllergens),
        throwsStateError,
      );
    });
  });

  group('filter levels', () {
    Set<String> listed(E2ePersona p) =>
        E2eProducts.all.where(p.lists).map((x) => x.key).toSet();
    Set<String> withStatus(FixtureStatus s) => E2eProducts.all
        .where((x) => E2ePersona.peanutMilk.expectedStatus(x) == s)
        .map((x) => x.key)
        .toSet();

    test('the matrix has avoid and caution products, so hiding is observable',
        () {
      expect(withStatus(FixtureStatus.avoid), isNotEmpty);
      expect(withStatus(FixtureStatus.caution), isNotEmpty);
    });

    test('default filter (cautionAndAbove) hides exactly the avoid products',
        () {
      expect(E2ePersona.peanutMilk.filterLevel,
          ProductFilterLevel.cautionAndAbove);
      expect(listed(E2ePersona.peanutMilk),
          E2eProducts.all.map((x) => x.key).toSet()
            ..removeAll(withStatus(FixtureStatus.avoid)));
    });

    test('showAll lists everything; safeOnly lists only safe', () {
      expect(listed(E2ePersona.peanutMilkShowAll),
          E2eProducts.all.map((x) => x.key).toSet());
      expect(listed(E2ePersona.safeOnly), withStatus(FixtureStatus.safe));
    });

    test('the search series is listed for every persona', () {
      for (final persona in E2ePersona.values) {
        expect(E2eProducts.searchSeries.every(persona.lists), isTrue,
            reason: persona.name);
      }
    });
  });

  group('prefs presets', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('fresh has never onboarded: no prefs at all', () {
      expect(E2ePersona.fresh.prefs, isEmpty);
      expect(E2ePersona.fresh.profile.hasCompletedOnboarding, isFalse);
    });

    test('peanutMilk writes exactly the keys AppShell reads', () {
      expect(E2ePersona.peanutMilk.prefs, {
        PrefsKeys.selectedAllergenIds: [
          E2eAllergens.peanutsId,
          E2eAllergens.dairyId,
        ],
        PrefsKeys.hasCompletedOnboarding: true,
        PrefsKeys.productFilterLevel: 'caution_and_above',
      });
    });

    test('every filter level round-trips through ProductFilterLevel.fromStorage',
        () {
      for (final persona in E2ePersona.values.where((p) => p.onboarded)) {
        expect(
          ProductFilterLevel.fromStorage(
            persona.prefs[PrefsKeys.productFilterLevel] as String?,
          ),
          persona.filterLevel,
          reason: persona.name,
        );
      }
    });

    test('noAllergens is onboarded with an empty allergen list', () {
      expect(E2ePersona.noAllergens.prefs[PrefsKeys.selectedAllergenIds],
          isEmpty);
      expect(E2ePersona.noAllergens.prefs[PrefsKeys.hasCompletedOnboarding],
          isTrue);
    });

    test('darkMode is read back as ThemeMode.dark by ThemeService', () async {
      SharedPreferences.setMockInitialValues(E2ePersona.darkMode.prefs);
      expect(await ThemeService.load(), ThemeMode.dark);
    });

    test('applyTo replaces whatever was stored before', () async {
      SharedPreferences.setMockInitialValues({
        'search_cache': 'stale',
        PrefsKeys.appearanceMode: 'dark',
      });
      final prefs = await SharedPreferences.getInstance();
      await E2ePersona.peanutMilk.applyTo(prefs);
      expect(prefs.getKeys(), E2ePersona.peanutMilk.prefs.keys.toSet());
      expect(prefs.getStringList(PrefsKeys.selectedAllergenIds),
          [E2eAllergens.peanutsId, E2eAllergens.dairyId]);
    });
  });

  group('model conversion', () {
    test('toProduct resolves brand and allergen names from the manifest', () {
      final p = E2eProducts.containsPeanutMayContainMilk.toProduct();
      expect(p.brandNameHe, E2eBrands.englishName.nameHe);
      expect(p.brandTrustScore, E2eBrands.englishName.trustScore);
      expect(p.containsAllergens.single.allergenNameHe, 'בוטנים');
      expect(p.mayContainAllergens.single.allergenNameHe, 'חלב');
    });

    test('noBrand converts without a brand', () {
      final p = E2eProducts.noBrand.toProduct();
      expect(p.brandId, isNull);
      expect(p.brandNameHe, isNull);
    });

    test('app catalog mirrors the fixture catalog', () {
      expect(E2eAppCatalog.allergens.map((a) => (a.id, a.nameHe)),
          E2eAllergens.all.map((a) => (a.id, a.nameHe)));
    });
  });
}
```

- [ ] **Step 2: Run it and check that it fails**

Run: `env -C <repo>/app <flutter> test test/e2e_fixtures/e2e_fixtures_test.dart`
Expected: FAIL with a compile error (`e2e_fixtures.dart` not found).

- [ ] **Step 3: Implement `app/test_fixtures/e2e_fixtures.dart`** per the Interfaces block. Imports: `package:app/core/prefs_keys.dart`, `package:app/models/allergen.dart`, `package:app/models/product.dart`, `package:app/models/user_profile.dart`, `package:shared_preferences/shared_preferences.dart`. No `flutter_test` import, so production-like integration code can use it too.

- [ ] **Step 4: Run both fixture test files**

Run: `env -C <repo>/app <flutter> test test/e2e_fixtures`
Expected: `All tests passed!`

- [ ] **Step 5: Analyze**

Run: `env -C <repo>/app <flutter> analyze --no-fatal-infos test_fixtures test/e2e_fixtures`
Expected: `No issues found!`

- [ ] **Step 6: Commit**

Run: `git -C <repo> add app/test_fixtures/e2e_fixtures.dart app/test/e2e_fixtures/e2e_fixtures_test.dart`
Run: `git -C <repo> commit -m "test(e2e): fixture manifest with personas, prefs presets and expected statuses (#428)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 4: Seed config: args, `supabase status` parsing, localhost guard

**Files:**
- Create: `app/tool/e2e_seed/seed_config.dart` (no imports needed; never `package:`)
- Test: `app/test/tool/e2e_seed_config_test.dart`

**Interfaces:**
- Produces:
  - `final class SeedConfigException implements Exception { final String message; }` (`toString` → message).
  - `sealed class SeedCommand`; `final class SeedFixtures extends SeedCommand { final bool dryRun; }`; `final class SetAdmin extends SeedCommand { final String uid; final bool isAdmin; }`; `final class ShowUsage extends SeedCommand`.
  - `const String seedUsage`: usage text listing `(no args)`, `--dry-run`, `--make-admin <uid>`, `--revoke-admin <uid>`, `-h|--help`, and the env vars `E2E_SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_WORKDIR`.
  - `SeedCommand parseSeedArgs(List<String> args)`: throws `SeedConfigException` (message includes `seedUsage`) for unknown flags, missing/invalid uid, or more than one command.
  - `Map<String, String> parseStatusEnv(String output)`: keeps only lines matching `^([A-Z][A-Z0-9_]*)="(.*)"$` and ignores everything else (WARN lines, banners).
  - `Uri requireLocalApiUrl(String raw)`: returns `Uri(scheme, host, port)`. Throws `SeedConfigException('refusing non-local API URL ...')` unless the scheme is `http`/`https`, the host is exactly `127.0.0.1` or `localhost` (Uri lower-cases the host), there is no userInfo, and the path is empty or `/`.
  - `bool needsSupabaseStatus(Map<String, String> environment)`: false only when both `E2E_SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` are non-empty.
  - `final class SeedConfig { final Uri apiUrl; final String serviceRoleKey; Uri get restUrl; }`: `restUrl` = `apiUrl.replace(path: '/rest/v1')`; `toString()` → `SeedConfig(apiUrl: <url>, serviceRoleKey: <redacted>)`.
  - `SeedConfig resolveSeedConfig({required Map<String, String> environment, Map<String, String> statusEnv = const {}})`: env vars win, then `API_URL` / `SERVICE_ROLE_KEY` from status. Missing → `SeedConfigException` telling the user to start the stack (`scripts/e2e/supabase-up.sh`) or set the env vars. The URL always passes `requireLocalApiUrl`.

- [ ] **Step 1: Write the failing test** `app/test/tool/e2e_seed_config_test.dart`

```dart
import 'package:flutter_test/flutter_test.dart';

import '../../tool/e2e_seed/seed_config.dart';

const _uid = '0f8b2c4e-1d2a-4b3c-9e8f-0123456789ab';

void main() {
  group('requireLocalApiUrl', () {
    for (final ok in [
      'http://127.0.0.1:54321',
      'http://localhost:54321/',
      'http://LOCALHOST:55321',
    ]) {
      test('accepts $ok', () {
        final uri = requireLocalApiUrl(ok);
        expect(['127.0.0.1', 'localhost'], contains(uri.host));
      });
    }

    for (final bad in [
      'https://abcd.supabase.co',
      'http://127.0.0.1.evil.example:54321',
      'http://localhost@evil.example',
      'http://user@localhost:54321',
      'http://10.0.2.2:54321',
      'http://[::1]:54321',
      'ftp://localhost:54321',
      'http://localhost:54321/rest/v1',
      'not a url',
      '',
    ]) {
      test('refuses "$bad"', () {
        expect(() => requireLocalApiUrl(bad),
            throwsA(isA<SeedConfigException>()));
      });
    }
  });

  test('parseStatusEnv keeps KEY="value" lines and ignores the rest', () {
    const out = 'WARN: config section [inbucket] is deprecated\n'
        'Stopped services: [supabase_imgproxy_x]\n'
        'ANON_KEY="anon-value"\n'
        'API_URL="http://127.0.0.1:54321"\n'
        'SERVICE_ROLE_KEY="service-value"\n'
        'A new version of Supabase CLI is available\n';
    expect(parseStatusEnv(out), {
      'ANON_KEY': 'anon-value',
      'API_URL': 'http://127.0.0.1:54321',
      'SERVICE_ROLE_KEY': 'service-value',
    });
  });

  group('resolveSeedConfig', () {
    const status = {
      'API_URL': 'http://127.0.0.1:54321',
      'SERVICE_ROLE_KEY': 'from-status',
    };

    test('falls back to supabase status', () {
      final c = resolveSeedConfig(environment: const {}, statusEnv: status);
      expect(c.apiUrl.toString(), 'http://127.0.0.1:54321');
      expect(c.serviceRoleKey, 'from-status');
      expect(c.restUrl.toString(), 'http://127.0.0.1:54321/rest/v1');
    });

    test('env vars win over supabase status', () {
      final c = resolveSeedConfig(environment: const {
        'E2E_SUPABASE_URL': 'http://localhost:55321',
        'SUPABASE_SERVICE_ROLE_KEY': 'from-env',
      }, statusEnv: status);
      expect(c.apiUrl.port, 55321);
      expect(c.serviceRoleKey, 'from-env');
    });

    test('a missing key is a config error', () {
      expect(
        () => resolveSeedConfig(
          environment: const {},
          statusEnv: const {'API_URL': 'http://127.0.0.1:54321'},
        ),
        throwsA(isA<SeedConfigException>()),
      );
    });

    test('a non-local URL is refused even when it comes from the env', () {
      expect(
        () => resolveSeedConfig(environment: const {
          'E2E_SUPABASE_URL': 'https://abcd.supabase.co',
          'SUPABASE_SERVICE_ROLE_KEY': 'k',
        }),
        throwsA(isA<SeedConfigException>()),
      );
    });

    test('toString never reveals the key', () {
      final c = resolveSeedConfig(environment: const {}, statusEnv: status);
      expect(c.toString(), isNot(contains('from-status')));
    });
  });

  test('needsSupabaseStatus only when an env var is missing', () {
    expect(needsSupabaseStatus(const {}), isTrue);
    expect(needsSupabaseStatus(const {'E2E_SUPABASE_URL': 'x'}), isTrue);
    expect(
      needsSupabaseStatus(const {
        'E2E_SUPABASE_URL': 'x',
        'SUPABASE_SERVICE_ROLE_KEY': 'y',
      }),
      isFalse,
    );
  });

  group('parseSeedArgs', () {
    test('no args seeds; --dry-run seeds without writing', () {
      expect(parseSeedArgs(const []),
          isA<SeedFixtures>().having((c) => c.dryRun, 'dryRun', false));
      expect(parseSeedArgs(const ['--dry-run']),
          isA<SeedFixtures>().having((c) => c.dryRun, 'dryRun', true));
    });

    test('--make-admin / --revoke-admin take a uuid', () {
      expect(
        parseSeedArgs(const ['--make-admin', _uid]),
        isA<SetAdmin>()
            .having((c) => c.uid, 'uid', _uid)
            .having((c) => c.isAdmin, 'isAdmin', true),
      );
      expect(parseSeedArgs(const ['--revoke-admin', _uid]),
          isA<SetAdmin>().having((c) => c.isAdmin, 'isAdmin', false));
    });

    test('-h / --help show usage', () {
      expect(parseSeedArgs(const ['-h']), isA<ShowUsage>());
      expect(parseSeedArgs(const ['--help']), isA<ShowUsage>());
    });

    for (final bad in [
      ['--make-admin'],
      ['--make-admin', 'not-a-uuid'],
      ['--make-admin', 'x&is_admin=eq.false'],
      ['--bogus'],
      ['--dry-run', '--make-admin', _uid],
      ['--make-admin', _uid, '--revoke-admin', _uid],
    ]) {
      test('rejects $bad', () {
        expect(() => parseSeedArgs(bad), throwsA(isA<SeedConfigException>()));
      });
    }
  });
}
```

- [ ] **Step 2: Run it and check that it fails**

Run: `env -C <repo>/app <flutter> test test/tool/e2e_seed_config_test.dart`
Expected: FAIL with a compile error (file not found).

- [ ] **Step 3: Implement `app/tool/e2e_seed/seed_config.dart`** per the Interfaces block. UUID check: `RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')`. Unparseable input to `requireLocalApiUrl` (`Uri.tryParse` null or empty host) is also a `SeedConfigException`.

- [ ] **Step 4: Run the test**

Run: `env -C <repo>/app <flutter> test test/tool/e2e_seed_config_test.dart`
Expected: `All tests passed!`

- [ ] **Step 5: Commit**

Run: `git -C <repo> add app/tool/e2e_seed/seed_config.dart app/test/tool/e2e_seed_config_test.dart`
Run: `git -C <repo> commit -m "feat(e2e): seed CLI config with localhost-only guard (#428)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 5: Seed plan: rows, steps, PostgREST requests (pure)

**Files:**
- Create: `app/tool/e2e_seed/seed_plan.dart` (imports: `dart:convert`, `../../test_fixtures/e2e_fixture_data.dart`)
- Test: `app/test/tool/e2e_seed_plan_test.dart`

**Interfaces:**
- Consumes: Task 2 data.
- Produces:
  - `abstract final class SeedTables { brands, products, productAllergens = 'product_allergens', pendingReviews = 'pending_reviews', feedbackReports = 'feedback_reports', profiles }`.
  - `final class PostgrestRequest { const PostgrestRequest({required String method, required Uri uri, Map<String, String> headers = const {}, String? body}); }`.
  - `sealed class SeedStep { const SeedStep(this.table); final String table; String describe(); PostgrestRequest toRequest(Uri restUrl); }` with:
    - `SelectIds(table, filters)`: GET, no Prefer.
    - `DeleteRows(table, filters)`: DELETE, `Prefer: return=minimal`.
    - `InsertRows(table, rows)`: POST, `Prefer: return=minimal`, body `jsonEncode(rows)`.
    - `UpsertRows(table, rows, {onConflict = 'id'})`: POST with query `on_conflict=id`, `Prefer: resolution=merge-duplicates,return=minimal`.
    - `PatchRows(table, filters, values)`: PATCH, `Prefer: return=representation`, body `jsonEncode(values)`.
    - URI = `restUrl.replace(path: '${restUrl.path}/$table', queryParameters: <filters or on_conflict, null when empty>)`. Field types: `Map<String, String> filters`, `List<Map<String, Object?>> rows`, `Map<String, Object?> values`. `describe()` e.g. `INSERT products (24 rows)`, `DELETE products (3 ids)`, `UPSERT brands (5 rows)`.
  - Row builders: `brandRow(FixtureBrand)`, `productRow(FixtureProduct)`, `productAllergenRows(FixtureProduct)`, `pendingReviewRow(FixturePendingReview)` (exact maps in tests).
  - `String fixtureRange(String column)` → `'$column.gte.${E2eIds.rangeLow},$column.lte.${E2eIds.rangeHigh}'`.
  - `SelectIds fixtureProductScopeQuery()`: `products`, `{'select': 'id', 'or': '(barcode.like.${E2eBarcodes.reservedPrefix}*,and(${fixtureRange('id')}))'}`.
  - `List<SeedStep> purgeSteps(List<String> productIds)`: when ids are non-empty (sorted): `DeleteRows(feedback_reports, {'product_id': 'in.(<ids>)'})`, then `DeleteRows(products, {'id': 'in.(<ids>)'})`. Product deletes cascade product_allergens, pending_reviews, favorites and reviews. **Always** append `DeleteRows(pending_reviews, {'and': '(${fixtureRange('id')})'})`.
  - `List<SeedStep> writeSteps()`, in this order: `UpsertRows(brands)`; `DeleteRows(brands, {'and': '(${fixtureRange('id')},id.not.in.(<sorted live brand ids>))'})` (stale fixture brands); `InsertRows(products)`; `InsertRows(product_allergens)` (all links, in product order); `InsertRows(pending_reviews)`.
  - `PatchRows adminStep(String uid, {required bool isAdmin})` → `PatchRows(profiles, {'id': 'eq.$uid'}, {'is_admin': isAdmin})`.

Why upsert brands but purge+insert products: a non-fixture product (e.g. one an E2E add-product run created with a fixture brand) can reference a brand, and `products.brand_id` has no cascade. Brands are therefore updated in place. Products are purged because their child rows cascade and their only non-cascading FK (`feedback_reports`) is purged first.

- [ ] **Step 1: Write the failing test** `app/test/tool/e2e_seed_plan_test.dart`

```dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../test_fixtures/e2e_fixture_data.dart';
import '../../tool/e2e_seed/seed_plan.dart';

final _rest = Uri.parse('http://127.0.0.1:54321/rest/v1');

void main() {
  group('rows', () {
    test('brandRow', () {
      expect(brandRow(E2eBrands.hebrewOnly), {
        'id': E2eBrands.hebrewOnlyId,
        'name_he': 'מאפיית הכפר',
        'name_en': null,
        'trust_score': 0.6,
        'logo_url': null,
        'external_source_id': null,
        'created_at': E2eTimestamps.catalog,
      });
    });

    test('productRow', () {
      expect(productRow(E2eProducts.mayContainMilk), {
        'id': E2eProducts.mayContainMilk.id,
        'name_he': 'עוגיות שיבולת שועל',
        'barcode': '2990428000002',
        'brand_id': E2eBrands.trustedId,
        'category': 'מאפים',
        'ingredients': 'שיבולת שועל, סוכר, שמן צמחי. עלול להכיל חלב.',
        'is_kosher': true,
        'image_url': null,
        'external_source_id': null,
        'last_synced_at': null,
        'is_archived': false,
        'verified': false,
        'created_at': E2eTimestamps.catalog,
      });
    });

    test('productAllergenRows', () {
      final p = E2eProducts.containsPeanutMayContainMilk;
      expect(productAllergenRows(p), [
        {'product_id': p.id, 'allergen_id': E2eAllergens.peanutsId, 'severity': 'contains'},
        {'product_id': p.id, 'allergen_id': E2eAllergens.dairyId, 'severity': 'may_contain'},
      ]);
    });

    test('pendingReviewRow (rejected)', () {
      final r = E2ePendingReviews.rejected;
      expect(pendingReviewRow(r), {
        'id': r.id,
        'product_id': E2eProducts.noBrand.id,
        'contributor_id': E2eIds.contributor,
        'allergen_reports': [
          {'allergen_id': E2eAllergens.glutenId, 'status': 'contains'},
        ],
        'contributor_note': null,
        'status': 'rejected',
        'rejection_reason': 'המידע אינו תואם לאריזה',
        'reviewer_id': E2eIds.reviewer,
        'created_at': '2026-01-01T13:00:00Z',
        'reviewed_at': '2026-01-01T19:00:00Z',
      });
    });
  });

  group('steps', () {
    test('scope query selects fixture-range ids and reserved barcodes', () {
      final req = fixtureProductScopeQuery().toRequest(_rest);
      expect(req.method, 'GET');
      expect(req.uri.path, '/rest/v1/products');
      expect(req.uri.queryParameters, {
        'select': 'id',
        'or': '(barcode.like.2990428*,and(id.gte.${E2eIds.rangeLow},'
            'id.lte.${E2eIds.rangeHigh}))',
      });
    });

    test('purge deletes feedback first, then products, then fixture reviews',
        () {
      final steps = purgeSteps(const ['b-id', 'a-id']);
      expect(steps.map((s) => (s.runtimeType, s.table)), [
        (DeleteRows, 'feedback_reports'),
        (DeleteRows, 'products'),
        (DeleteRows, 'pending_reviews'),
      ]);
      expect((steps[0] as DeleteRows).filters, {'product_id': 'in.(a-id,b-id)'});
      expect((steps[1] as DeleteRows).filters, {'id': 'in.(a-id,b-id)'});
    });

    test('purge with no products only clears fixture-range reviews', () {
      expect(purgeSteps(const []).map((s) => s.table), ['pending_reviews']);
    });

    test('write order respects foreign keys', () {
      expect(writeSteps().map((s) => (s.runtimeType, s.table)), [
        (UpsertRows, 'brands'),
        (DeleteRows, 'brands'),
        (InsertRows, 'products'),
        (InsertRows, 'product_allergens'),
        (InsertRows, 'pending_reviews'),
      ]);
    });

    test('writes exactly the manifest', () {
      int rows(String table) => writeSteps()
          .where((s) => s.table == table)
          .map((s) => switch (s) {
                InsertRows(:final rows) || UpsertRows(:final rows) => rows.length,
                _ => 0,
              })
          .fold(0, (a, b) => a + b);
      expect(rows('brands'), E2eBrands.all.length);
      expect(rows('products'), E2eProducts.all.length);
      expect(rows('product_allergens'),
          E2eProducts.all.fold<int>(0, (n, p) => n + p.allergens.length));
      expect(rows('pending_reviews'), E2ePendingReviews.all.length);
    });

    test('bulk rows share one key set (PostgREST bulk insert requirement)', () {
      for (final s in writeSteps()) {
        final rows = switch (s) {
          InsertRows(:final rows) || UpsertRows(:final rows) => rows,
          _ => const <Map<String, Object?>>[],
        };
        for (final r in rows) {
          expect(r.keys.toSet(), rows.first.keys.toSet(), reason: s.table);
        }
      }
    });

    test('no delete is ever unscoped', () {
      final deletes = [...purgeSteps(const ['x']), ...writeSteps()]
          .whereType<DeleteRows>();
      for (final d in deletes) {
        expect(d.filters, isNotEmpty, reason: d.table);
        expect(
          d.filters.values.any(
            (v) => v.contains(E2eIds.rangeLow) || v.startsWith('in.('),
          ),
          isTrue,
          reason: d.table,
        );
      }
    });

    test('stale-brand delete keeps every live fixture brand', () {
      final d = writeSteps().whereType<DeleteRows>().single;
      for (final b in E2eBrands.all) {
        expect(d.filters['and'], contains(b.id));
      }
      expect(d.filters['and'], contains('id.not.in.('));
    });

    test('the plan is deterministic', () {
      String dump() => writeSteps()
          .map((s) => s.toRequest(_rest))
          .map((r) => '${r.method} ${r.uri} ${r.body}')
          .join('\n');
      expect(dump(), dump());
    });
  });

  group('requests', () {
    test('insert', () {
      final req = writeSteps()[2].toRequest(_rest);
      expect(req.method, 'POST');
      expect(req.uri.path, '/rest/v1/products');
      expect(req.headers['Prefer'], 'return=minimal');
      expect(jsonDecode(req.body!), hasLength(E2eProducts.all.length));
    });

    test('upsert', () {
      final req = writeSteps().first.toRequest(_rest);
      expect(req.uri.queryParameters, {'on_conflict': 'id'});
      expect(req.headers['Prefer'], 'resolution=merge-duplicates,return=minimal');
    });

    test('delete', () {
      final req = purgeSteps(const ['p']).first.toRequest(_rest);
      expect(req.method, 'DELETE');
      expect(req.uri.path, '/rest/v1/feedback_reports');
      expect(req.uri.queryParameters, {'product_id': 'in.(p)'});
      expect(req.body, isNull);
    });

    test('admin patch', () {
      const uid = '0f8b2c4e-1d2a-4b3c-9e8f-0123456789ab';
      final req = adminStep(uid, isAdmin: true).toRequest(_rest);
      expect(req.method, 'PATCH');
      expect(req.uri.path, '/rest/v1/profiles');
      expect(req.uri.queryParameters, {'id': 'eq.$uid'});
      expect(req.headers['Prefer'], 'return=representation');
      expect(jsonDecode(req.body!), {'is_admin': true});
    });
  });

  test('the seed CLI sources never import package: libraries', () {
    final files = [
      File('tool/seed_e2e.dart'),
      ...Directory('tool/e2e_seed').listSync().whereType<File>(),
    ].where((f) => f.path.endsWith('.dart'));
    for (final f in files) {
      expect(f.readAsStringSync(), isNot(contains("import 'package:")),
          reason: f.path);
    }
  }, skip: !File('tool/seed_e2e.dart').existsSync()
      ? 'tool/seed_e2e.dart lands in Task 6'
      : false);
}
```

Task 6 creates `tool/seed_e2e.dart` and makes the guard live. **Remove the `skip:` argument in Task 6, Step 4** so the guard can never silently skip.

- [ ] **Step 2: Run it and check that it fails**

Run: `env -C <repo>/app <flutter> test test/tool/e2e_seed_plan_test.dart`
Expected: FAIL with a compile error (`seed_plan.dart` not found).

- [ ] **Step 3: Implement `app/tool/e2e_seed/seed_plan.dart`** per the Interfaces block. Header comment: purpose, "pure: no I/O", and the idempotency strategy (scope query → purge → upsert brands / insert the rest, fixed timestamps) with the FK reasoning above.

- [ ] **Step 4: Run the test**

Run: `env -C <repo>/app <flutter> test test/tool/e2e_seed_plan_test.dart`
Expected: `All tests passed!` (the import guard reports as skipped).

- [ ] **Step 5: Commit**

Run: `git -C <repo> add app/tool/e2e_seed/seed_plan.dart app/test/tool/e2e_seed_plan_test.dart`
Run: `git -C <repo> commit -m "feat(e2e): pure seed plan, fixture rows and PostgREST requests (#428)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 6: Runner, HTTP sender, CLI entry + `scripts/seed-e2e.dart`

**Files:**
- Create: `app/tool/e2e_seed/seed_runner.dart`, `app/tool/e2e_seed/http_sender.dart`, `app/tool/seed_e2e.dart`, `scripts/seed-e2e.dart`
- Modify: `app/test/tool/e2e_seed_plan_test.dart` (drop the temporary `skip:`)
- Test: `app/test/tool/e2e_seed_runner_test.dart`

**Interfaces:**
- Consumes: Task 4 (`parseSeedArgs`, `resolveSeedConfig`, `needsSupabaseStatus`, `parseStatusEnv`, `SeedConfigException`, `seedUsage`); Task 5 (steps, `PostgrestRequest`, `fixtureProductScopeQuery`, `purgeSteps`, `writeSteps`, `adminStep`).
- Produces:
  - `seed_runner.dart`: `final class PostgrestResponse { const PostgrestResponse({required int statusCode, required String body}); }`; `typedef SendRequest = Future<PostgrestResponse> Function(PostgrestRequest request);`; `final class SeedFailure implements Exception { final String step; final int statusCode; final String body; }`, whose `toString` is `'<step> failed: HTTP <code> <body>'`; `final class SeedSummary { final int purgedProducts; final Map<String, int> rowsWritten; }` (keyed by table, from Insert/Upsert row counts); `Future<SeedSummary> runSeed({required SendRequest send, required Uri restUrl, void Function(String line)? log})`; `Future<void> setAdmin({required SendRequest send, required Uri restUrl, required String uid, required bool isAdmin})`.
  - `runSeed`: send the scope query. A non-2xx response or a body that is not a JSON list of `{id}` → `SeedFailure`. Then send `purgeSteps(ids)` followed by `writeSteps()` in order and stop at the first non-2xx with `SeedFailure(step.describe(), ...)`. Log each `describe()`.
  - `setAdmin`: send `adminStep`. Non-2xx → `SeedFailure`. A 2xx with an empty JSON list → `SeedFailure(..., body: 'no profiles row for uid <uid>: start the app once (anonymous sign-in) first')`.
  - `http_sender.dart`: `SendRequest httpSender(HttpClient client, {required String serviceRoleKey})`. It opens `client.openUrl(method, uri)`, sets `apikey` and `Authorization: Bearer <key>`, then the request's headers. When there is a body it sets `ContentType.json`, `contentLength` and `add(utf8.encode(body))`. **Never `write()`**: it would encode Hebrew as Latin-1. It reads the response with `utf8.decoder`.
  - `app/tool/seed_e2e.dart`: `Future<void> main(List<String> args)`. Header comment documents usage, env vars and exit codes. Exit codes: **0** ok/help/dry-run, **1** a `SeedFailure`, **2** a `SeedConfigException` (usage, guard refusal, `supabase status` failure). `--dry-run` prints `fixtureProductScopeQuery().describe()`, a line `then: purge returned product ids (feedback_reports, products), fixture pending_reviews`, and every `writeSteps()` `describe()`, without reading any config. For other commands, if `needsSupabaseStatus(Platform.environment)`, it runs `Process.run('supabase', ['status', '-o', 'env', if (workdir != null) ...['--workdir', workdir]])` with `workdir = Platform.environment['SUPABASE_WORKDIR']`. On a non-zero exit it raises `SeedConfigException` with **stderr only** (stdout holds keys). It closes the `HttpClient` in `finally`. On success it prints `Seeded E2E fixtures into <apiUrl>: <table> <n>, ... (purged <k> products)` or `Set profiles.is_admin=<bool> for <uid> on <apiUrl>`. It never prints the config's key.
  - `scripts/seed-e2e.dart`: header comment (`Usage: dart scripts/seed-e2e.dart [--dry-run | --make-admin <uid> | --revoke-admin <uid>]`, run from the repo root, see `scripts/README.md`) plus:

```dart
import '../app/tool/seed_e2e.dart' as seed;

Future<void> main(List<String> args) => seed.main(args);
```

- [ ] **Step 1: Write the failing test** `app/test/tool/e2e_seed_runner_test.dart`

```dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../../test_fixtures/e2e_fixture_data.dart';
import '../../tool/e2e_seed/seed_plan.dart';
import '../../tool/e2e_seed/seed_runner.dart';

final _rest = Uri.parse('http://127.0.0.1:54321/rest/v1');
const _uid = '0f8b2c4e-1d2a-4b3c-9e8f-0123456789ab';

/// Records every request; answers from [responses] in order, then 201s.
class _FakeBackend {
  _FakeBackend(this.responses);
  final List<PostgrestResponse> responses;
  final requests = <PostgrestRequest>[];

  Future<PostgrestResponse> send(PostgrestRequest r) async {
    requests.add(r);
    return requests.length <= responses.length
        ? responses[requests.length - 1]
        : const PostgrestResponse(statusCode: 201, body: '');
  }

  List<String> get trace => requests
      .map((r) => '${r.method} ${r.uri.pathSegments.last}')
      .toList();
}

PostgrestResponse _ok(Object json) =>
    PostgrestResponse(statusCode: 200, body: jsonEncode(json));

void main() {
  test('scope query, then purge (feedback first), then writes', () async {
    final backend = _FakeBackend([
      _ok([
        {'id': 'e2e00000-0000-4000-8002-000000000001'},
        {'id': 'deadbeef-0000-4000-8000-000000000001'},
      ]),
    ]);
    final summary = await runSeed(send: backend.send, restUrl: _rest);

    expect(backend.trace, [
      'GET products',
      'DELETE feedback_reports',
      'DELETE products',
      'DELETE pending_reviews',
      'POST brands',
      'DELETE brands',
      'POST products',
      'POST product_allergens',
      'POST pending_reviews',
    ]);
    expect(backend.requests[1].uri.queryParameters['product_id'],
        'in.(deadbeef-0000-4000-8000-000000000001,'
        'e2e00000-0000-4000-8002-000000000001)');
    expect(summary.purgedProducts, 2);
    expect(summary.rowsWritten, {
      'brands': E2eBrands.all.length,
      'products': E2eProducts.all.length,
      'product_allergens':
          E2eProducts.all.fold<int>(0, (n, p) => n + p.allergens.length),
      'pending_reviews': E2ePendingReviews.all.length,
    });
  });

  test('an empty scope skips the product purge', () async {
    final backend = _FakeBackend([_ok([])]);
    final summary = await runSeed(send: backend.send, restUrl: _rest);
    expect(backend.trace.take(2), ['GET products', 'DELETE pending_reviews']);
    expect(summary.purgedProducts, 0);
  });

  test('stops at the first failing step and reports it', () async {
    final backend = _FakeBackend([
      _ok([]),
      const PostgrestResponse(statusCode: 201, body: ''),
      const PostgrestResponse(statusCode: 409, body: '{"code":"23505"}'),
    ]);
    await expectLater(
      runSeed(send: backend.send, restUrl: _rest),
      throwsA(isA<SeedFailure>()
          .having((f) => f.statusCode, 'statusCode', 409)
          .having((f) => f.step, 'step', contains('brands'))),
    );
    expect(backend.requests, hasLength(3));
  });

  test('a non-list scope body is a failure, not an empty scope', () async {
    final backend = _FakeBackend([_ok({'message': 'oops'})]);
    await expectLater(runSeed(send: backend.send, restUrl: _rest),
        throwsA(isA<SeedFailure>()));
    expect(backend.requests, hasLength(1));
  });

  group('setAdmin', () {
    test('patches the profile row', () async {
      final backend = _FakeBackend([
        _ok([
          {'id': _uid, 'is_admin': true},
        ]),
      ]);
      await setAdmin(send: backend.send, restUrl: _rest, uid: _uid, isAdmin: true);
      final req = backend.requests.single;
      expect(req.method, 'PATCH');
      expect(req.uri.queryParameters, {'id': 'eq.$_uid'});
      expect(jsonDecode(req.body!), {'is_admin': true});
    });

    test('a uid without a profiles row fails loudly', () async {
      final backend = _FakeBackend([_ok([])]);
      await expectLater(
        setAdmin(send: backend.send, restUrl: _rest, uid: _uid, isAdmin: true),
        throwsA(isA<SeedFailure>()
            .having((f) => f.body, 'body', contains('no profiles row'))),
      );
    });
  });

  test('requests never carry credentials (the sender adds them)', () async {
    final backend = _FakeBackend([_ok([])]);
    await runSeed(send: backend.send, restUrl: _rest);
    for (final r in backend.requests) {
      expect(r.headers.keys.map((k) => k.toLowerCase()),
          isNot(anyOf(contains('apikey'), contains('authorization'))));
    }
  });
}
```

- [ ] **Step 2: Run it and check that it fails**

Run: `env -C <repo>/app <flutter> test test/tool/e2e_seed_runner_test.dart`
Expected: FAIL with a compile error (`seed_runner.dart` not found).

- [ ] **Step 3: Implement `seed_runner.dart`, `http_sender.dart`, `app/tool/seed_e2e.dart` and `scripts/seed-e2e.dart`** per the Interfaces block.

- [ ] **Step 4: Make the import guard live.** In `app/test/tool/e2e_seed_plan_test.dart`, delete the whole `skip: ...` argument of the last test.

- [ ] **Step 5: Run all tool tests**

Run: `env -C <repo>/app <flutter> test test/tool`
Expected: `All tests passed!` with no skipped tests (the import guard now runs and passes).

- [ ] **Step 6: Dry run through the wrapper (no network, no stack needed)**

Run: `env -C <repo> <dart> scripts/seed-e2e.dart --dry-run`
Expected: exit 0. The output includes `SELECT products`, the purge line, `UPSERT brands (5 rows)`, `INSERT products (24 rows)`, `INSERT product_allergens (15 rows)` and `INSERT pending_reviews (5 rows)` (wording per your `describe()`).

- [ ] **Step 7: The guard refuses a remote URL before any request**

Run: `env -C <repo> E2E_SUPABASE_URL=https://example.supabase.co SUPABASE_SERVICE_ROLE_KEY=dummy <dart> scripts/seed-e2e.dart`
Expected: exit code 2, stderr contains `refusing non-local API URL`, and `dummy` does not appear in the output.

- [ ] **Step 8: Bad uid is refused**

Run: `env -C <repo> <dart> scripts/seed-e2e.dart --make-admin not-a-uuid`
Expected: exit code 2 with usage text.

- [ ] **Step 9: Analyze the wrapper on its own** (the scripts dir has pre-existing warnings in other files, so analyze only the new file)

Run: `<dart> analyze <repo>/scripts/seed-e2e.dart`
Expected: `No issues found!`

- [ ] **Step 10: Commit**

Run: `git -C <repo> add app/tool/e2e_seed/seed_runner.dart app/tool/e2e_seed/http_sender.dart app/tool/seed_e2e.dart scripts/seed-e2e.dart app/test/tool/e2e_seed_runner_test.dart app/test/tool/e2e_seed_plan_test.dart`
Run: `git -C <repo> commit -m "feat(e2e): seed-e2e CLI with idempotent purge+write and admin helper (#428)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 7: README, Justfile recipes, doc pointers

**Files:**
- Create: `scripts/README.md`
- Modify: `Justfile` (append under `# --- Local E2E backend ...` after `e2e-run`)
- Modify: `docs/testing/local-supabase-e2e.md` (new section after "## One command")
- Modify: `docs/testing/goldens.md` (Decisions table, `Data` row)
- Modify: `CLAUDE.md` (the "Admin/data tools live in `scripts/`" bullet)

- [ ] **Step 1: Write `scripts/README.md`** with these sections, using repo-relative paths only:
  1. **`seed-e2e.dart`**: what it does (#428); `dart scripts/seed-e2e.dart` from the repo root after `just e2e-up` (or `just e2e-seed`); `--dry-run`; `--make-admin <uid>` / `--revoke-admin <uid>` (or `just e2e-admin <uid>`). For an in-process alternative inside an `integration_test`, point to `docs/testing/e2e-framework-decision.md` §5.
  2. **Safety**: the localhost-only guard; key sources (`SUPABASE_SERVICE_ROLE_KEY` env, else `supabase status -o env`, honoring `SUPABASE_WORKDIR`); `E2E_SUPABASE_URL` override; the key is never written or printed; exit codes 0/1/2.
  3. **Idempotency**: the fixture scope (UUID range, barcode prefix `2990428`, rows referencing fixture products: feedback reports, reviews, favorites, pending reviews); purge then re-insert with fixed timestamps; brands upserted; non-fixture data untouched; running twice or after `supabase db reset` gives identical fixture rows.
  4. **Persona table**:

     | Persona | Onboarded | Allergens | Filter | Appearance |
     |---|---|---|---|---|
     | `fresh` | no | – | default | system |
     | `peanutMilk` | yes | peanuts + dairy | `cautionAndAbove` (default, hides Avoid) | system |
     | `peanutMilkShowAll` | yes | peanuts + dairy | `showAll` | system |
     | `safeOnly` | yes | peanuts + dairy | `safeOnly` | system |
     | `noAllergens` | yes | none | default | system |
     | `darkMode` | yes | peanuts + dairy | default | dark |

     Then the usage snippet: `SharedPreferences.setMockInitialValues(E2ePersona.peanutMilk.prefs)` (widget/golden tests), `await E2ePersona.peanutMilk.applyTo(await SharedPreferences.getInstance())` (on device, before `pumpWidget`), and the import paths from Task 3.
  5. **Product table**: one row per Task 2 product (key, name, barcode, allergens, peanutMilk verdict, purpose), collapsing the 12 `series` rows into one. Brands (5) and pending reviews (5) tables. Documented constants: `E2eBarcodes.known` / `.unknown`, `E2eSearch.seriesPrefix` / `.zeroResultQuery`.
  6. **How to add a fixture**: (1) add a `static const` to the right namespace in `app/test_fixtures/e2e_fixture_data.dart` with the next id/barcode in its table code, and add it to `all`; (2) declare `expectedWithPeanutMilk`; (3) run `flutter test test/e2e_fixtures test/tool` from `app/`, since the invariants catch id/barcode/name clashes; (4) update the tables in this README. Never edit `supabase/seed.sql` for E2E data.
  7. **Known limits**: the base-seed pending reviews are not reset by this script (queue length = `E2eBaseSeed.pendingQueueLengthAfterReset` only right after a reset, which `scripts/e2e/supabase-up.sh` does); fixture pending reviews use a synthetic contributor uid (my-reviews suites must re-point `contributor_id`); fixtures carry no images; a stale fixture *brand* referenced by a non-fixture product makes the stale-brand delete fail (then run `supabase db reset`).

- [ ] **Step 2: Append the Justfile recipes** (the doc comment goes directly above each recipe, per the existing convention; `$uid` is passed as an env var, never spliced into the script):

```just
# Seed deterministic E2E fixtures into the local stack (after e2e-up).
e2e-seed:
    dart scripts/seed-e2e.dart

# Grant profiles.is_admin to an anonymous uid on the local stack.
e2e-admin $uid:
    dart scripts/seed-e2e.dart --make-admin "$uid"
```

- [ ] **Step 3: Add the docs pointer.** In `docs/testing/local-supabase-e2e.md`, add `## Seed E2E fixtures (#428)` after "## One command": two sentences (`just e2e-seed` or `dart scripts/seed-e2e.dart` after `just e2e-up`; idempotent and local-only) plus a link to `scripts/README.md`. In `docs/testing/goldens.md`, replace the `Data` row's Decision/Why cells with: "`GoldenFixtures` (test-side) for the pilot goldens; new goldens may use the #428 manifest (`app/test_fixtures/e2e_fixtures.dart`, personas + products)" / "Pilot baselines keep `GoldenFixtures` so their PNGs do not churn; the manifest is the shared source for E2E data." In `CLAUDE.md`, change the scripts bullet to: `` Admin/data tools live in `scripts/` (Dart CLI): `admin-sync.dart`, `import-openfoodfacts.dart` and `seed-e2e.dart` (deterministic local E2E fixtures; see `scripts/README.md`). ``

- [ ] **Step 4: Check the Justfile parses** (skip if `just` is not installed, and note it)

Run: `env -C <repo> just --list`
Expected: the list includes `e2e-seed` and `e2e-admin uid`.

- [ ] **Step 5: Check for home paths in changed docs**

Run: `grep -rn -E "/(home|Users)/[a-z]" <repo>/scripts/README.md <repo>/docs/testing/local-supabase-e2e.md <repo>/docs/testing/goldens.md <repo>/CLAUDE.md <repo>/docs/superpowers/plans/2026-12-10-issue-428-e2e-seed-fixtures.md`
Expected: no output.

- [ ] **Step 6: Commit**

Run: `git -C <repo> add scripts/README.md Justfile docs/testing/local-supabase-e2e.md docs/testing/goldens.md CLAUDE.md`
Run: `git -C <repo> commit -m "docs(e2e): seed-e2e usage, personas, fixture table and just recipes (#428)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 8: Full verification (+ optional live idempotency check)

- [ ] **Step 1:** `env -C <repo>/app <flutter> pub get`. Expected: exit 0. (`scripts/` has no pubspec, so there is no `dart pub get` there.)
- [ ] **Step 2:** `env -C <repo>/app <flutter> analyze --no-fatal-infos`. Expected: `No issues found!` (this covers `lib`, `test`, `test_fixtures`, `tool` and `integration_test`).
- [ ] **Step 3:** `<dart> analyze <repo>/scripts/seed-e2e.dart`. Expected: `No issues found!`
- [ ] **Step 4:** `env -C <repo>/app <flutter> test --exclude-tags golden`. Expected: `All tests passed!` (CI's blocking step).
- [ ] **Step 5:** `env -C <repo>/app <flutter> test --dart-define=E2E=true test/e2e_mode test/unit/e2e test/widgets/e2e_keys_test.dart test/widgets/screens/search_scan_screen_e2e_mode_test.dart`. Expected: `All tests passed!` (CI's E2E-mode step; `main.dart` changed in Task 1).
- [ ] **Step 6:** `env -C <repo>/app <flutter> test --tags golden`. Expected: `All tests passed!` (goldens are unaffected by this change; if they fail identically on a clean `origin/master`, note it in the PR rather than updating baselines).

**Optional live check.** Run it only if `docker info` succeeds. It uses a throwaway stack, **never** the shared one. If any setup step fails (Docker, ports 563xx busy), stop the optional part, tear down what started, and write "live seed check not run: <reason>" in the PR.

- [ ] **Step 7:** `docker info --format "{{.ServerVersion}}"`. Expected: a version string; otherwise skip to Task 9.
- [ ] **Step 8:** `mkdir -p <scratch>/verify428`
- [ ] **Step 9:** `cp -r <repo>/supabase <scratch>/verify428/supabase`
- [ ] **Step 10:** `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-verify428"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 56\2/' <scratch>/verify428/supabase/config.toml`
- [ ] **Step 11:** `env SUPABASE_WORKDIR=<scratch>/verify428 E2E_ENV_FILE=<scratch>/verify428/e2e.env.json <repo>/scripts/e2e/supabase-up.sh`. Expected: `Wrote ... (SUPABASE_URL=http://127.0.0.1:56321)`.
- [ ] **Step 12:** `env -C <repo> SUPABASE_WORKDIR=<scratch>/verify428 <dart> scripts/seed-e2e.dart`. Expected: `Seeded E2E fixtures into http://127.0.0.1:56321 ...`, exit 0.
- [ ] **Step 13 (dump #1):** `docker exec supabase_db_allergy-detector-verify428 psql -U postgres -d postgres -At -c "select 'brands|'||t::text from public.brands t where t.id between 'e2e00000-0000-4000-8000-000000000000' and 'e2e00000-0000-4000-80ff-ffffffffffff' union all select 'products|'||t::text from public.products t where t.id between 'e2e00000-0000-4000-8000-000000000000' and 'e2e00000-0000-4000-80ff-ffffffffffff' union all select 'pa|'||t::text from public.product_allergens t where t.product_id between 'e2e00000-0000-4000-8000-000000000000' and 'e2e00000-0000-4000-80ff-ffffffffffff' union all select 'pr|'||t::text from public.pending_reviews t where t.id between 'e2e00000-0000-4000-8000-000000000000' and 'e2e00000-0000-4000-80ff-ffffffffffff' order by 1" > <scratch>/verify428/dump1.txt`
- [ ] **Step 14:** `wc -l <scratch>/verify428/dump1.txt`. Expected: `49` (5 brands + 24 products + 15 links + 5 reviews).
- [ ] **Step 15 (simulate an E2E run's leftovers):** `docker exec supabase_db_allergy-detector-verify428 psql -U postgres -d postgres -c "update public.products set verified = true where id = 'e2e00000-0000-4000-8002-000000000012'; update public.pending_reviews set status = 'approved' where id = 'e2e00000-0000-4000-8003-000000000001'; insert into public.feedback_reports (product_id, message) values ('e2e00000-0000-4000-8002-000000000003', 'e2e leftover'); insert into public.products (name_he, barcode) values ('מוצר שנוסף בבדיקה', '2990428999999');"`
- [ ] **Step 16:** re-run Step 12's command. Expected: exit 0, `purged 25 products` (24 fixtures + the leftover).
- [ ] **Step 17 (dump #2):** Step 13's command with `> <scratch>/verify428/dump2.txt`.
- [ ] **Step 18:** `cmp <scratch>/verify428/dump1.txt <scratch>/verify428/dump2.txt`. Expected: no output, exit 0.
- [ ] **Step 19:** `docker exec supabase_db_allergy-detector-verify428 psql -U postgres -d postgres -At -c "select count(*) from public.products where barcode = '2990428999999'"`. Expected: `0`.
- [ ] **Step 20:** `supabase --workdir <scratch>/verify428 db reset --local --yes`
- [ ] **Step 21:** re-run Step 12's command, then Step 13's command with `> <scratch>/verify428/dump3.txt`, then `cmp <scratch>/verify428/dump1.txt <scratch>/verify428/dump3.txt`. Expected: identical. (Three separate tool calls.)
- [ ] **Step 22 (admin helper):** read the anon key: `jq -r .SUPABASE_KEY <scratch>/verify428/e2e.env.json`. Then create an anonymous user: `curl -s -X POST http://127.0.0.1:56321/auth/v1/signup -H "apikey: <anon key>" -H "Content-Type: application/json" -d "{}" | jq -r .user.id`. Expected: a UUID.
- [ ] **Step 23:** `env -C <repo> SUPABASE_WORKDIR=<scratch>/verify428 <dart> scripts/seed-e2e.dart --make-admin <uid>`, then `docker exec supabase_db_allergy-detector-verify428 psql -U postgres -d postgres -At -c "select is_admin from public.profiles where id = '<uid>'"`. Expected: `t`. Then `--revoke-admin <uid>` and the same query. Expected: `f`.
- [ ] **Step 24 (teardown, always when Step 11 ran):** `supabase --workdir <scratch>/verify428 stop --no-backup`

No commit in this task. Record the step 2/3/4/5/6 results and the live-check outcome for the PR body.

---

### Task 9: A6 → A9 (spec tracker, drift check, PR, issue)

- [ ] **A6: spec tracker.** No screen's implementation, V-Spec or V-Art changes (this is test/tooling infra), so `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is **not** edited. Say so in the PR body ("A6: N/A, no screen affected").
- [ ] **A7: drift check.** Run `git -C <repo> fetch origin`. Then run `git -C <repo> log origin/master..HEAD --oneline`. Expected: only this branch's commits: the plan commit plus the Task 1–7 commits (`refactor(prefs)…`, `test(e2e)…` ×2, `feat(e2e)…` ×3, `docs(e2e)…`). If any commit you did not author for #428 appears, **stop**: do not push, and report `STOPPED foreign commits on branch: <hashes>`.
- [ ] **A8: push + PR.**
  - Run: `git -C <repo> push -u origin agent/issue-428-e2e-seed-fixtures`
  - Write the PR body with the Write tool to `<scratch>/pr-428.md`. It contains: `Closes #428`; a change summary (single source of truth data file + manifest location and import paths; seed CLI + localhost guard + key sourcing; idempotency strategy; admin helper; `PrefsKeys` refactor, no behavior change; docs/Justfile); the analyze/test results from Task 8 (exact summary lines); the live-check outcome or "not run: <reason>"; "A6: N/A"; the out-of-scope finding about `BrandService`/`Brand` using non-existent `brands` columns (`name`, `is_verified`, `last_updated`); and the last line `🤖 Generated with [Claude Code](https://claude.com/claude-code)`. No absolute home paths.
  - Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-428-e2e-seed-fixtures --title "[infra] Deterministic E2E seed script + shared fixture manifest (#428)" --body-file <scratch>/pr-428.md`
- [ ] **A9: link + release claim.**
  - Run: `gh issue comment 428 --repo Maortz/allergy-detector --body "Implementation PR: <PR URL>"`
  - Run: `gh issue edit 428 --repo Maortz/allergy-detector --remove-label agent-in-progress`
