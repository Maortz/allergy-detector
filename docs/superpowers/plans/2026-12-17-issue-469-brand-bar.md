# Issue #469 — Main-shell brand bar (DD-8) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The app bar that `MainContainer` renders on every tab root (Home, Scan, Community, Favorites) becomes the brand-bar variant: "בטוח לאכול" brand text on the RTL-leading (right) side, and the `menu` button plus a 36 pt profile avatar (photo, else initials, else a person icon) on the RTL-trailing (left) side.

**Architecture:** Two new reusable widgets. `ProfileAvatar` draws the circle (decoded photo, initial or icon). `BrandAppBar` is a `PreferredSizeWidget` that wraps `AppBar` and opens whichever drawer its `Scaffold` has. The initial is computed in the model (`UserProfile.displayInitial`), so no widget holds that logic. `MainContainer` swaps its inline `AppBar` for `BrandAppBar`. A tap on the avatar pushes Settings & Profile, which is the same destination as the drawer's פרופיל row (DD-11). No other screen is migrated: #474, #476, #477 and #478 own those.

**Tech Stack:** Flutter 3.47.7 / Dart ≥3.11, Material 3, `flutter_test`, golden tests (`app/test/goldens/`).

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md#app-bar` (brand-bar variant), `_design-decisions.md` DD-8, `home-dashboard.md` §2 (app bar lines 15-16) and §7 item 6, `search-scan.md` §7.7. Issue: #469.

**Branch:** `agent/issue-469-brand-bar` is already created from up-to-date `master` and checked out. Execution starts at Task 1. All Flutter commands run from `<repo>/app` through `env -C <repo>/app $HOME/development/flutter/bin/flutter ...`. Run ONE shell command per call: no `&&`, `;` or `|`. Use `git -C <repo>`.

## Global Constraints

- Brand text: exactly `בטוח לאכול` (DD-8). Style: Inter Medium 16 pt = `AppTypography.labelMd`, colour `colorScheme.primary` (`#00478D` light).
- Layout (RTL): brand text on the right (title slot, `centerTitle: false`). On the left, the `menu` icon and then the avatar, with the avatar outermost ("avatar … to the left of menu icon", glossary).
- Menu icon colour: `colorScheme.onSurfaceVariant` (glossary "Icon color").
- Avatar: 36 pt circle. If `avatarData` (base64) decodes, show the photo. Otherwise show the first character of `displayName` on `context.colors.primaryTint` (`#EBF4FF` light) in `colorScheme.primary`, Inter SemiBold 18 pt = `AppTypography.bodyLg.copyWith(fontWeight: FontWeight.w600)` (home-dashboard §7.6). With no name, show `Icons.person` in `colorScheme.primary` on the same tint.
- Keep the existing bar background (`colorScheme.surfaceContainer`), `surfaceTintColor: Colors.transparent` and `elevation: 0`. Changing them is out of scope.
- Keep the existing menu affordance contract: tooltip `תפריט` (goldens and a11y rely on it) and the E2E id `AppKeys.navMenu` (integration tests tap it).
- Avatar tap target ≥ 48 dp (an `IconButton`, which renders 52 dp), tooltip `פרופיל`.
- Hebrew/RTL only. Never add LTR test variants. Use only `AppColors`/`context.colors`/`colorScheme`, `AppTypography` and `AppSpacing`, with no literal colours or font sizes.
- Do not touch `app/test/a11y/ux_guidelines_test.dart`, `app/test/a11y/ux_known_issues.dart`, `_design-decisions.md`, `top_app_bar.dart` or any other screen's app bar.
- Never write an absolute home-directory path in code, docs, the PR body or comments. Never write a bare `@name` in GitHub text.

## Review Focus

1. **Display name with leading or trailing spaces** (`"  דניאל "`): the avatar shows `ד`, never a blank circle. Pinned in Task 1.
2. **Corrupt `avatarData`** (not valid base64): the avatar falls back to the initial and never throws. Pinned in Task 2.
3. **Large system text (2.0×)**: the initial stays inside the 36 pt circle (scaled down by `FittedBox`) with no overflow error. Pinned in Task 2.
4. **Admin profile** (Scaffold with `endDrawer` only): the menu opens the end drawer, and there is exactly one hamburger. With `actions` set, `AppBar` no longer auto-injects a second end-drawer button. Pinned in Task 3.
5. **Profile photo changed while the shell is mounted**: the avatar re-decodes on `didUpdateWidget` and shows the new photo without remounting. Pinned in Task 2.

---

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `app/lib/models/user_profile.dart` | Modify | Add `String? get displayInitial` |
| `app/lib/widgets/profile_avatar.dart` | Create | `ProfileAvatar`: a circle showing the photo, the initial or an icon, with decoding cached in state |
| `app/lib/widgets/brand_app_bar.dart` | Create | `BrandAppBar`: the brand-bar variant of the shared app bar |
| `app/lib/screens/main_container.dart` | Modify | Use `BrandAppBar`. Extract `_pushUserDestination`. Avatar tap opens Settings & Profile |
| `app/test/unit/models/user_profile_test.dart` | Modify | `displayInitial` tests |
| `app/test/widgets/widgets/profile_avatar_test.dart` | Create | `ProfileAvatar` tests |
| `app/test/widgets/widgets/brand_app_bar_test.dart` | Create | `BrandAppBar` tests |
| `app/test/widgets/screens/main_container_brand_bar_test.dart` | Create | Shell integration: brand text, avatar initial, avatar tap pushes `SettingsScreen` |
| `app/test/widgets/screens/main_container_drawer_gating_test.dart` | Modify | Fix the stale "two Icons.menu" comments (comments only) |
| `app/test/goldens/{home_states,search_scan,nav_drawers,favorites}_golden_test.dart` | Modify | Remove the `// divergence: #469 …` lines |
| `app/test/goldens/images/*.png` (28 files, listed in Task 5) | Regenerate | New shell app bar |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Modify | Rows 25, 26, 80, 81 only |

---

### Task 1: `UserProfile.displayInitial`

**Files:**
- Modify: `app/lib/models/user_profile.dart` (add the getter after `isAllergenSelected`)
- Test: `app/test/unit/models/user_profile_test.dart` (inside the existing `group('UserProfile', …)`, before its closing `});`)

**Interfaces:**
- Produces: `String? get displayInitial` on `UserProfile`. It returns the first Unicode code point of `displayName.trim()`, or `null` when the name is null, empty or whitespace only.

- [ ] **Step 1: Write the failing tests**

```dart
    group('displayInitial (home-dashboard §7.6)', () {
      test('first letter of the display name', () {
        expect(const UserProfile(displayName: 'דניאל').displayInitial, 'ד');
      });
      test('ignores surrounding whitespace', () {
        expect(const UserProfile(displayName: '  דניאל ').displayInitial, 'ד');
      });
      test('null when the name is null, empty or blank', () {
        expect(const UserProfile().displayInitial, isNull);
        expect(const UserProfile(displayName: '').displayInitial, isNull);
        expect(const UserProfile(displayName: '   ').displayInitial, isNull);
      });
    });
```

- [ ] **Step 2: Run to verify it fails**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/models/user_profile_test.dart`
Expected: compile error, "The getter 'displayInitial' isn't defined".

- [ ] **Step 3: Implement the getter**

Add a `///` doc comment that cites home-dashboard §7.6. Body: trim; return `null` if empty; otherwise `String.fromCharCode(name.runes.first)`. Use runes rather than `name[0]` so that a non-BMP first character is not split.

- [ ] **Step 4: Run to verify it passes**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/models/user_profile_test.dart`
Expected: all tests pass.

- [ ] **Step 5: Commit**

`git -C <repo> add app/lib/models/user_profile.dart app/test/unit/models/user_profile_test.dart`
`git -C <repo> commit -m "feat(profile): UserProfile.displayInitial for the avatar initials fallback (#469)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 2: `ProfileAvatar` widget

**Files:**
- Create: `app/lib/widgets/profile_avatar.dart`
- Test: `app/test/widgets/widgets/profile_avatar_test.dart`

**Interfaces:**
- Consumes: nothing from Task 1. Callers pass `initial` themselves.
- Produces:
  ```dart
  class ProfileAvatar extends StatefulWidget {
    const ProfileAvatar({super.key, this.avatarData, this.initial, this.size = 36});
    final String? avatarData; // base64 image (UserProfile.avatarData)
    final String? initial;    // shown when there is no decodable photo
    final double size;        // circle diameter
  }
  ```

**Behaviour (decided):**
- The state holds `MemoryImage? _image`. It is decoded in `initState` and re-decoded in `didUpdateWidget` only when `avatarData` changed, so a rebuild never re-decodes or flickers. Decoding uses `base64Decode`. A null or empty value, or a `FormatException`, gives `null`.
- The root is a `SizedBox.square(dimension: widget.size)`.
- With a photo: `ClipOval(child: Image(image: _image!, fit: BoxFit.cover, width: size, height: size, errorBuilder: (context, error, stackTrace) => fallback))`.
- Fallback: a `DecoratedBox` (circle, `context.colors.primaryTint`) whose child is `Center`. When `initial != null`, the `Center` holds `FittedBox(fit: BoxFit.scaleDown, child: Text(initial, style: AppTypography.bodyLg.copyWith(fontWeight: FontWeight.w600, color: colorScheme.primary)))`. Otherwise it holds `Icon(Icons.person, color: colorScheme.primary)`.
- Imports: `dart:convert`, `package:flutter/material.dart`, `../theme/app_colors.dart` (for `context.colors`), `../theme/app_typography.dart`.

- [ ] **Step 1: Write the failing tests**

Host: `MaterialApp(theme: buildAppTheme(), home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: Center(child: child))))`. Import `package:app/theme/app_theme.dart`. Constant `const onePxPng = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';`

```dart
  testWidgets('renders a 36 pt circle by default', (tester) async {
    await tester.pumpWidget(host(const ProfileAvatar(initial: 'א')));
    expect(tester.getSize(find.byType(ProfileAvatar)), const Size(36, 36));
  });

  testWidgets('shows the initial in primary on the primary tint when no photo',
      (tester) async {
    await tester.pumpWidget(host(const ProfileAvatar(initial: 'א')));
    final text = tester.widget<Text>(find.text('א'));
    expect(text.style!.color, AppColors.primary);
    expect(text.style!.fontSize, 18);
    expect(text.style!.fontWeight, FontWeight.w600);
    final box = tester.widget<DecoratedBox>(find.descendant(
        of: find.byType(ProfileAvatar), matching: find.byType(DecoratedBox)));
    expect((box.decoration as BoxDecoration).color, AppColorsExt.light().primaryTint);
  });

  testWidgets('shows a person icon when there is neither photo nor initial',
      (tester) async {
    await tester.pumpWidget(host(const ProfileAvatar()));
    expect(find.byIcon(Icons.person), findsOneWidget);
  });

  testWidgets('shows the photo when avatarData decodes', (tester) async {
    await tester.pumpWidget(host(const ProfileAvatar(avatarData: onePxPng, initial: 'א')));
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('א'), findsNothing);
  });

  testWidgets('corrupt avatarData falls back to the initial', (tester) async {
    await tester.pumpWidget(host(const ProfileAvatar(avatarData: 'not base64!!', initial: 'א')));
    expect(tester.takeException(), isNull);
    expect(find.byType(Image), findsNothing);
    expect(find.text('א'), findsOneWidget);
  });

  testWidgets('re-decodes when avatarData changes', (tester) async {
    await tester.pumpWidget(host(const ProfileAvatar(initial: 'א')));
    expect(find.byType(Image), findsNothing);
    await tester.pumpWidget(host(const ProfileAvatar(avatarData: onePxPng, initial: 'א')));
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('initial stays inside the circle at 2.0x text scale', (tester) async {
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
      child: host(const ProfileAvatar(initial: 'א')),
    ));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(ProfileAvatar)), const Size(36, 36));
    final textRect = tester.getRect(find.text('א'));
    final circle = tester.getRect(find.byType(ProfileAvatar));
    expect(circle.contains(textRect.topLeft) && circle.contains(textRect.bottomRight - const Offset(0.01, 0.01)), isTrue);
  });
```

(`MaterialApp` reads the ambient `MediaQuery` for text scaling through `MediaQuery.withClampedTextScaling`/`fromView`. If the 2.0× case does not take effect because `MaterialApp` installs its own `MediaQuery`, move the `MediaQuery` wrapper inside `home:` around the `Scaffold` instead. The assertions stay the same.)

- [ ] **Step 2: Run to verify it fails**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/widgets/profile_avatar_test.dart`
Expected: compile error, `profile_avatar.dart` does not exist.

- [ ] **Step 3: Implement `ProfileAvatar`** as specified under *Behaviour* above, with a class doc comment that cites home-dashboard §7.6.

- [ ] **Step 4: Run to verify it passes**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/widgets/profile_avatar_test.dart`
Expected: 7 tests pass.

- [ ] **Step 5: Commit**

`git -C <repo> add app/lib/widgets/profile_avatar.dart app/test/widgets/widgets/profile_avatar_test.dart`
`git -C <repo> commit -m "feat(widgets): ProfileAvatar with photo / initial / icon fallback (#469)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 3: `BrandAppBar` widget

**Files:**
- Create: `app/lib/widgets/brand_app_bar.dart`
- Test: `app/test/widgets/widgets/brand_app_bar_test.dart`

**Interfaces:**
- Consumes: `UserProfile.displayInitial` (Task 1) and `ProfileAvatar` (Task 2).
- Produces:
  ```dart
  class BrandAppBar extends StatelessWidget implements PreferredSizeWidget {
    const BrandAppBar({super.key, this.profile, this.onProfilePressed});
    static const String brandText = 'בטוח לאכול';
    static const String menuTooltip = 'תפריט';
    static const String profileTooltip = 'פרופיל';
    static const double avatarSize = 36;
    final UserProfile? profile;
    final VoidCallback? onProfilePressed; // null → avatar is decorative (not a button)
    @override
    Size get preferredSize => const Size.fromHeight(kToolbarHeight);
  }
  ```

**Behaviour (decided; layout verified by a probe on the dev box: title centre x≈674, menu≈84, avatar≈34 on an 800-wide RTL surface; avatar 36×36 inside a 52×52 `IconButton`; a single `Icons.menu`; the end drawer opens):**
- Returns `AppBar(automaticallyImplyLeading: false, centerTitle: false, backgroundColor: colorScheme.surfaceContainer, surfaceTintColor: Colors.transparent, elevation: 0, title: Text(brandText, style: AppTypography.labelMd.copyWith(color: colorScheme.primary)), actions: [...])`. `centerTitle: false` must be explicit, because `appBarTheme` sets `centerTitle: true`.
- `actions`, in this order:
  1. `E2ETarget(id: AppKeys.navMenu, child: IconButton(icon: Icon(Icons.menu, color: colorScheme.onSurfaceVariant), tooltip: menuTooltip, onPressed: () => _openDrawer(context)))`
  2. The avatar `ExcludeSemantics(child: ProfileAvatar(avatarData: profile?.avatarData, initial: profile?.displayInitial, size: avatarSize))`, wrapped in `IconButton(tooltip: profileTooltip, onPressed: onProfilePressed, icon: avatar)` when `onProfilePressed != null`. Otherwise wrap it in `Padding(padding: const EdgeInsets.all(AppSpacing.sm), child: avatar)`.
  3. `const SizedBox(width: AppSpacing.sm)`
- `_openDrawer(BuildContext context)`: `final scaffold = Scaffold.of(context);` then `scaffold.hasDrawer ? openDrawer() : openEndDrawer()`. `build`'s own context is below the `Scaffold` when the widget is used as `Scaffold.appBar`, so no `Builder` is needed.
- Class doc comment: cite the glossary brand-bar variant and DD-8, and say the menu opens `drawer` if the enclosing Scaffold has one, otherwise `endDrawer`.

- [ ] **Step 1: Write the failing tests**

Helper:

```dart
Widget host({UserProfile? profile, VoidCallback? onProfilePressed,
    bool endDrawerOnly = false}) => MaterialApp(
  theme: buildAppTheme(),
  home: Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: BrandAppBar(profile: profile, onProfilePressed: onProfilePressed),
      drawer: endDrawerOnly ? null : const Drawer(child: Text('user drawer')),
      endDrawer: endDrawerOnly ? const Drawer(child: Text('admin drawer')) : null,
      body: const SizedBox.expand(),
    ),
  ),
);
```

Tests:

```dart
  testWidgets('shows the DD-8 brand text in Inter Medium 16 primary', (tester) async {
    await tester.pumpWidget(host());
    final text = tester.widget<Text>(find.text('בטוח לאכול'));
    expect(text.style!.fontSize, 16);
    expect(text.style!.fontWeight, FontWeight.w500);
    expect(text.style!.color, AppColors.primary);
  });

  testWidgets('RTL: brand right, menu left of it, avatar outermost left', (tester) async {
    await tester.pumpWidget(host(profile: const UserProfile(displayName: 'דניאל'), onProfilePressed: () {}));
    final brandX = tester.getCenter(find.text('בטוח לאכול')).dx;
    final menuX = tester.getCenter(find.byIcon(Icons.menu)).dx;
    final avatarX = tester.getCenter(find.byType(ProfileAvatar)).dx;
    expect(brandX, greaterThan(menuX));
    expect(menuX, greaterThan(avatarX));
    expect(tester.getSize(find.byType(ProfileAvatar)), const Size(36, 36));
  });

  testWidgets('avatar shows the profile initial', (tester) async {
    await tester.pumpWidget(host(profile: const UserProfile(displayName: 'דניאל')));
    expect(find.text('ד'), findsOneWidget);
  });

  testWidgets('menu icon uses onSurfaceVariant and keeps the E2E id + tooltip', (tester) async {
    await tester.pumpWidget(host());
    expect(tester.widget<Icon>(find.byIcon(Icons.menu)).color, AppColors.onSurfaceVariant);
    expect(find.byKey(const ValueKey<String>(AppKeys.navMenu)), findsOneWidget);
    expect(find.byTooltip('תפריט'), findsOneWidget);
  });

  testWidgets('menu opens the start drawer when the Scaffold has one', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.byTooltip('תפריט'));
    await tester.pumpAndSettle();
    expect(find.text('user drawer'), findsOneWidget);
  });

  testWidgets('menu opens the end drawer when only endDrawer is set (admin), single hamburger',
      (tester) async {
    await tester.pumpWidget(host(endDrawerOnly: true));
    expect(find.byIcon(Icons.menu), findsOneWidget);
    await tester.tap(find.byTooltip('תפריט'));
    await tester.pumpAndSettle();
    expect(find.text('admin drawer'), findsOneWidget);
  });

  testWidgets('avatar is a labelled button that fires onProfilePressed', (tester) async {
    var taps = 0;
    await tester.pumpWidget(host(profile: const UserProfile(displayName: 'דניאל'), onProfilePressed: () => taps++));
    expect(find.byTooltip('פרופיל'), findsOneWidget);
    await tester.tap(find.byTooltip('פרופיל'));
    expect(taps, 1);
  });

  testWidgets('avatar is decorative (no button) when onProfilePressed is null', (tester) async {
    await tester.pumpWidget(host(profile: const UserProfile(displayName: 'דניאל')));
    expect(find.byTooltip('פרופיל'), findsNothing);
    expect(find.byType(ProfileAvatar), findsOneWidget);
  });
```

`pumpAndSettle` is safe here because no perpetual animation is mounted.

- [ ] **Step 2: Run to verify it fails**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/widgets/brand_app_bar_test.dart`
Expected: compile error, `brand_app_bar.dart` does not exist.

- [ ] **Step 3: Implement `BrandAppBar`** as specified under *Behaviour*. Imports: `package:flutter/material.dart`, `../core/app_keys.dart`, `../models/user_profile.dart`, `../theme/app_spacing.dart`, `../theme/app_typography.dart`, `e2e_target.dart`, `profile_avatar.dart`.

- [ ] **Step 4: Run to verify it passes**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/widgets/brand_app_bar_test.dart`
Expected: 8 tests pass.

- [ ] **Step 5: Commit**

`git -C <repo> add app/lib/widgets/brand_app_bar.dart app/test/widgets/widgets/brand_app_bar_test.dart`
`git -C <repo> commit -m "feat(widgets): BrandAppBar — DD-8 brand text + menu + profile avatar (#469)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 4: Wire `BrandAppBar` into `MainContainer`

**Files:**
- Modify: `app/lib/screens/main_container.dart`. The `appBar:` block is about lines 492-509. `_onDrawerDestinationSelected` is about lines 270-316. Imports are on lines 4 and 30.
- Modify (comments only): `app/test/widgets/screens/main_container_drawer_gating_test.dart`, lines 35-37 and 54-56
- Test: `app/test/widgets/screens/main_container_brand_bar_test.dart`

**Interfaces:**
- Consumes: `BrandAppBar({UserProfile? profile, VoidCallback? onProfilePressed})` (Task 3).
- Produces (private to `MainContainerState`): `void _pushUserDestination(DrawerDestination destination)` and `void _openProfile()`.

- [ ] **Step 1: Write the failing test** `app/test/widgets/screens/main_container_brand_bar_test.dart`

Copy the host pattern from `main_container_active_user_destination_test.dart`: `MaterialApp(home: MainContainer(key: key, userProfile: const UserProfile(hasCompletedOnboarding: true, displayName: 'דניאל'), allergens: const [], onProfileUpdated: (_) {}))`. Use surface size `Size(440, 950)` with a tear-down reset, `setUp(() => SharedPreferences.setMockInitialValues({}))`, and a `_settle` helper that pumps 50 ms 20 times. Never call `pumpAndSettle` here, because the Scan tab's laser repeats forever.

```dart
  testWidgets('shell app bar shows the brand text and the profile initial (#469)', (tester) async {
    // pump host, then:
    expect(find.text('בטוח לאכול'), findsOneWidget);
    expect(find.text('ד'), findsOneWidget);
    expect(find.byType(BrandAppBar), findsOneWidget);
  });

  testWidgets('avatar tap pushes Settings & Profile and marks the profile destination (DD-11)',
      (tester) async {
    // pump host, then:
    await tester.tap(find.byTooltip('פרופיל'));
    await _settle(tester);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(key.currentState!.activeUserDestination, DrawerDestination.profile);
    Navigator.of(key.currentContext!).pop();
    await _settle(tester);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(key.currentState!.activeUserDestination, isNull);
  });
```

- [ ] **Step 2: Run to verify it fails**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/main_container_brand_bar_test.dart`
Expected: FAIL. The brand text is not found (`findsNothing`).

- [ ] **Step 3: Implement in `main_container.dart`**
  - Replace the whole `appBar: AppBar(...)` with `appBar: BrandAppBar(profile: widget.userProfile, onProfilePressed: _openProfile),`. The drawer-vs-endDrawer choice now comes from `BrandAppBar` (`hasDrawer`), and it matches today's `isAdmin` gating because `drawer` is set only for non-admins and `endDrawer` only for admins.
  - Split `_onDrawerDestinationSelected`. It keeps `Navigator.pop(context); // close drawer first` and then calls `_pushUserDestination(destination)`. The new `_pushUserDestination` holds the rest of the old body unchanged (the `setState`, the `switch` and the push with `.then(_resetActiveUserDestination)`), with a doc comment saying it is shared by the drawer rows and the app-bar avatar.
  - Add `void _openProfile() => _pushUserDestination(DrawerDestination.profile);` with a doc comment: "Brand-bar avatar (home-dashboard §2): opens Settings & Profile, the same screen as the drawer's פרופיל row (DD-11)."
  - Imports: add `import '../widgets/brand_app_bar.dart';`. Remove `import '../core/app_keys.dart';` and `import '../widgets/e2e_target.dart';`, which have no other use in the file. Confirm with `git -C <repo> grep -n -e "AppKeys" -e "E2ETarget" -- app/lib/screens/main_container.dart`: it must print nothing after the edit.
  - Keep `final colorScheme = Theme.of(context).colorScheme;` in `build`, because the FAB still uses it.

- [ ] **Step 4: Update the stale comments in `main_container_drawer_gating_test.dart`**

Replace both copies of the three-line comment ("The Scaffold auto-injects an endDrawer hamburger … is first.") with:
`// BrandAppBar renders a single menu button (#469); .first is kept for robustness.`
Do not change any code line.

- [ ] **Step 5: Run the shell tests**

Run each of these, one command per call:
`env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/main_container_brand_bar_test.dart`
`env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/main_container_drawer_gating_test.dart`
`env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/main_container_active_user_destination_test.dart`
`env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/main_container_drawer_routing_test.dart`
`env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/e2e_keys_test.dart`
Expected: all pass.

- [ ] **Step 6: Commit**

`git -C <repo> add app/lib/screens/main_container.dart app/test/widgets/screens/main_container_brand_bar_test.dart app/test/widgets/screens/main_container_drawer_gating_test.dart`
`git -C <repo> commit -m "fix(shell): main-shell app bar is the DD-8 brand bar with profile avatar (#469)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 5: Goldens: drop the #469 divergence markers and regenerate the affected baselines

**Files:**
- Modify: `app/test/goldens/home_states_golden_test.dart` (line 21), `app/test/goldens/search_scan_golden_test.dart` (line 22), `app/test/goldens/nav_drawers_golden_test.dart` (lines 19 and 28), `app/test/goldens/favorites_golden_test.dart` (line 17). Delete each line `// divergence: #469 shell app bar lacks brand text + avatar (DD-8).` and keep every other divergence line (#472, #470, #480).
- Regenerate: the 28 PNGs listed in Step 4.

- [ ] **Step 1: Confirm the toolchain**

Run: `$HOME/development/flutter/bin/flutter --version`
Expected: `Flutter 3.47.7`, on Linux. If either differs, STOP: do not regenerate.

- [ ] **Step 2: Confirm the goldens now fail only where expected**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/`
Expected: failures only in `home_dashboard`, `home_states` (`empty_feed`), `search_scan`, `favorites` and `nav_drawers`. If any other file fails, STOP and investigate. Never regenerate an unexplained diff (`docs/testing/goldens.md`). Open one or two `app/test/goldens/failures/*_testImage.png` files with the Read tool and confirm the new bar: brand text on the right, menu and avatar on the left.

- [ ] **Step 3: Remove the 5 `// divergence: #469` lines** listed under Files.

- [ ] **Step 4: Regenerate only the affected files, one command each**

`env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens test/goldens/home_dashboard_golden_test.dart`
`env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens test/goldens/home_states_golden_test.dart`
`env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens test/goldens/search_scan_golden_test.dart`
`env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens test/goldens/favorites_golden_test.dart`
`env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens test/goldens/nav_drawers_golden_test.dart`

Expected changed PNGs (`app/test/goldens/images/`):
- `home__populated__{light,dark}__{phone,wide}.png` (4)
- `home__empty_feed__{light,dark}__phone.png` (2). `home__loading__*` hosts `HomeScreen` directly and must NOT change.
- `search_scan__populated__{light,dark}__{phone,wide}.png` (4), `search_scan__recent_empty__{light,dark}__phone.png` (2), `search_scan__camera_denied__{light,dark}__phone.png` (2)
- `favorites__list__{light,dark}__{phone,wide}.png` (4), `favorites__empty__{light,dark}__phone.png` (2)
- `drawer_user__open__{light,dark}__{phone,wide}.png` (4), `drawer_admin__open__{light,dark}__{phone,wide}.png` (4)

- [ ] **Step 5: Verify the changed set**

Run: `git -C <repo> status --short -- app/test/goldens/images`
Expected: only PNGs from the Step 4 list show as modified. If a PNG outside the list changed, STOP and investigate. If a listed PNG did not change (for example, a drawer fully covers the bar), leave it out of the PR list.

- [ ] **Step 6: Run the golden suite clean**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/`
Expected: all pass. Then delete the git-ignored `app/test/goldens/failures/` directory if it exists, with `rm -r <repo>/app/test/goldens/failures`.

- [ ] **Step 7: Commit**

`git -C <repo> add app/test/goldens`
`git -C <repo> commit -m "test(goldens): regenerate shell-hosted baselines for the DD-8 brand bar (#469)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 6: Full verification

- [ ] `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`. Expected: resolves. `git -C <repo> status --short` shows no `pubspec.lock` change. If it does, run `git -C <repo> checkout -- app/pubspec.lock`.
- [ ] `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`. Expected: `No issues found!`
- [ ] `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`. Expected: `All tests passed!` Record the pass count for the PR.
- [ ] `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/`. Expected: all pass. Record the count.

If any of these fails, fix it with `superpowers:systematic-debugging`, re-run all four, and commit the fix with the same footer.

---

### Task 7 (A6): Update `index.md` for the touched screens only

**File:** `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`. Use exact-string Edit replacements. Each `old` string below is unique in the file.

- [ ] **Row 25 (home-dashboard, V-Art):**
  old: ``guarded by a dark-theme render test) | `4cbae145a6a34837ab47bdec527b10df` |``
  new: ``guarded by a dark-theme render test; #469 shell app bar is now the DD-8 brand bar (`BrandAppBar`): "בטוח לאכול" brand text on the right, `menu` + 36 pt profile avatar (photo / initial / icon, §7.6; tap opens Settings & Profile per DD-11) on the left · golden (#437): `home_dashboard_golden_test.dart`) | `4cbae145a6a34837ab47bdec527b10df` |``
- [ ] **Row 26 (search-scan, V-Art; stays ⚠ for #470):**
  old: ``divergence #469, #470 |``
  new: ``divergence #470 (#469 shell brand bar fixed) |``
- [ ] **Row 80 (favorites empty, V-Art):**
  old: ``— `MainContainer` supplies only a bare menu-only AppBar.``
  new: ``— `MainContainer` supplied only a bare menu-only AppBar (since #469 it renders the DD-8 brand bar; the section header is still absent).``
- [ ] **Row 81 (favorites list, V-Art):**
  old: ``` `favorites_golden_test.dart`, divergence #469 |```
  new: ``` `favorites_golden_test.dart` (#469 shell brand bar fixed) |```
- [ ] Do not change any Code/V-Spec glyph: they stay ✓, and row 26's V-Art stays ⚠ because of #470.
- [ ] Path hygiene: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` must print nothing.
- [ ] Commit:
  `git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/index.md`
  `git -C <repo> commit -m "docs(index): record #469 brand bar on home / search-scan / favorites rows" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 8 (A7): Drift check

- [ ] `git -C <repo> fetch origin`
- [ ] `git -C <repo> log origin/master..HEAD --oneline`
  Expected: only this task's commits, which are the plan commit plus Tasks 1-7. If any commit not made by this task appears, STOP and report `STOPPED foreign commits on branch`. Do not push.
- [ ] If `origin/master` moved, check `git -C <repo> merge-base --is-ancestor origin/master HEAD`. If it exits non-zero, run `git -C <repo> rebase origin/master` (the branch is local only, so no force-push is needed). Re-run Task 6 and, if goldens changed upstream, Task 5 Step 6.

---

### Task 9 (A8): Push and open the PR

- [ ] `git -C <repo> push -u origin agent/issue-469-brand-bar`
- [ ] Write the PR body to a temp file outside the repo (create it with `mktemp`, then write it with the Write tool). Content:

```markdown
Closes #469

## Change
- New `BrandAppBar` (`app/lib/widgets/brand_app_bar.dart`): brand-bar variant of `_components-glossary.md#app-bar` per DD-8, with "בטוח לאכול" (Inter Medium 16, primary) on the RTL-leading side and `menu` + 36 pt profile avatar on the RTL-trailing side. The menu opens the Scaffold's `drawer`, or its `endDrawer` for admins. Tooltip `תפריט` and E2E id `nav.menu` are unchanged.
- New `ProfileAvatar` (`app/lib/widgets/profile_avatar.dart`): base64 photo, else the initial on `primaryTint`, else a person icon (home-dashboard §7.6). Decoding is cached across rebuilds.
- `UserProfile.displayInitial`: initials logic lives in the model.
- `MainContainer` uses `BrandAppBar`. An avatar tap opens Settings & Profile (same destination as the drawer's פרופיל row, DD-11). Other screens' app bars (#474, #476, #477, #478) are untouched.
- index.md rows 25/26/80/81 updated; the `// divergence: #469` markers are removed from the goldens.

## Verification
- `flutter analyze lib test`: No issues found
- `flutter test --exclude-tags golden`: <N> passed
- `flutter test --tags golden test/goldens/`: <M> passed

## Updated goldens (before/after: GitHub image diff, Files changed tab)
<list every PNG reported by Task 5 Step 5, one per line>

Before/after image diff: https://github.com/Maortz/allergy-detector/pull/<PR>/files

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

  Fill `<N>`/`<M>` with the Task 6 counts and the PNG list with the Task 5 Step 5 output.
- [ ] `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-469-brand-bar --title "fix(shell): DD-8 brand bar with profile avatar on main-shell tabs (#469)" --body-file <tempfile>`
- [ ] Replace `<PR>` in the temp file with the new PR number, then run `gh pr edit <PR> --repo Maortz/allergy-detector --body-file <tempfile>`.

Never merge, approve or force-push.

---

### Task 10 (A9): Close the loop on the issue

- [ ] `gh issue comment 469 --repo Maortz/allergy-detector --body "Implemented in #<PR>: main-shell app bar is now the DD-8 brand bar (בטוח לאכול + menu + 36 pt profile avatar with initials fallback)."`
- [ ] `gh issue edit 469 --repo Maortz/allergy-detector --remove-label agent-in-progress`
