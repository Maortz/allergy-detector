// Suite D (#435) screenshot ids. Pure Dart (through e2e_shot.dart), so the
// host-side manifest test can load it. Each `screen` is a backticked slug in
// the stitch-screens spec `index.md`; screens without their own slug use the
// drawer slug they are reached from.
import '../harness/e2e_shot.dart';

abstract final class SuiteDShots {
  static const fav01Favorited = E2eShot(
    id: 'FAV-01-favorited',
    screen: 'product-details-caution',
    description: 'Caution product after "add to favorites" (filled heart)',
  );
  static const fav01RelaunchDetails = E2eShot(
    id: 'FAV-01-relaunch-details',
    screen: 'product-details-caution',
    description: 'After relaunch: opened from the Favorites tab, still Caution '
        'and favorited',
  );
  static const fav02SavedEmpty = E2eShot(
    id: 'FAV-02-saved-empty',
    screen: 'nav-drawer-user',
    description: 'After removal: saved products (same store) is empty. The '
        'Favorites tab has no slug in index.md',
  );
  static const his01History = E2eShot(
    id: 'HIS-01-history',
    screen: 'nav-drawer-user',
    description: 'Scan history: three injected scans, newest first, '
        'clock-relative times',
  );
  static const his01HistoryStatuses = E2eShot(
    id: 'HIS-01-history-statuses',
    screen: 'nav-drawer-user',
    description: 'Scan history statuses after barcode scans (#495)',
  );
  static const his01SearchStatuses = E2eShot(
    id: 'HIS-01-search-statuses',
    screen: 'nav-drawer-user',
    description: 'Scan history after opening from search: Avoid / Caution / '
        'Safe',
  );
  static const his02CappedTop = E2eShot(
    id: 'HIS-02-capped-top',
    screen: 'nav-drawer-user',
    description: 'Capped history: newest injected scans on top',
  );
  static const his02CappedEnd = E2eShot(
    id: 'HIS-02-capped-end',
    screen: 'nav-drawer-user',
    description: 'Capped history end: oldest kept entry, the two oldest '
        'dropped',
  );
  static const sav01Empty = E2eShot(
    id: 'SAV-01-empty',
    screen: 'nav-drawer-user',
    description: 'Saved products empty state',
  );
  static const sav01Listed = E2eShot(
    id: 'SAV-01-listed',
    screen: 'nav-drawer-user',
    description: 'Saved products with one favorite',
  );
  static const fdb01Report = E2eShot(
    id: 'FDB-01-report',
    screen: 'report-issue',
    description: 'Report screen: context card, allergens_wrong preselected',
  );
  static const fdb02Success = E2eShot(
    id: 'FDB-02-success',
    screen: 'report-success',
    description: 'Report sent',
  );
  static const fdb03Filled = E2eShot(
    id: 'FDB-03-filled',
    screen: 'report-issue',
    description: 'Filled report before cancel',
  );
  static const fdb04Error = E2eShot(
    id: 'FDB-04-error',
    screen: 'report-issue',
    description: 'Backend down at submit: error toast, still on the form',
  );
  static const fdb04RetrySuccess = E2eShot(
    id: 'FDB-04-retry-success',
    screen: 'report-success',
    description: 'Retry after the backend is back',
  );
  static const aif01Question = E2eShot(
    id: 'AIF-01-question',
    screen: 'nav-drawer-user',
    description: "AI assistant (no slug; reached from the drawer's help "
        'center): scripted clarifying question',
  );
  static const aif01Final = E2eShot(
    id: 'AIF-01-final',
    screen: 'nav-drawer-user',
    description: 'AI assistant: scripted final markdown + create button',
  );
  static const aif01Created = E2eShot(
    id: 'AIF-01-created',
    screen: 'nav-drawer-user',
    description: 'AI assistant: issue #9001 recorded by the fake',
  );
  static const cnt01Contact = E2eShot(
    id: 'CNT-01-contact',
    screen: 'contact-us',
    description: 'Contact sheet: one address row and the product-mistake note',
  );
  static const cnt02Errors = E2eShot(
    id: 'CNT-02-errors',
    screen: 'contact-us',
    description: 'Empty submit: two inline errors',
  );
  static const cnt02MailOpened = E2eShot(
    id: 'CNT-02-mail-opened',
    screen: 'contact-us',
    description: 'Valid submit: mail app asked to open, the form stays',
  );
  static const cnt02MailUnavailable = E2eShot(
    id: 'CNT-02-mail-unavailable',
    screen: 'contact-us',
    description: 'No mail app: fallback card, typed text kept',
  );
  static const con01HelpCenter = E2eShot(
    id: 'CON-01-help-center',
    screen: 'nav-drawer-user',
    description: 'Help center, first FAQ expanded',
  );
  static const con01HelpTips = E2eShot(
    id: 'CON-01-help-tips',
    screen: 'search-scan',
    description: 'Help tips (search-scan §7.3; no in-app entry yet)',
  );
  static const con01WeeklyTip = E2eShot(
    id: 'CON-01-weekly-tip',
    screen: 'community-hub',
    description: 'Weekly tip (community-hub §7.2; no in-app entry yet)',
  );
  static const con01About = E2eShot(
    id: 'CON-01-about',
    screen: 'nav-drawer-user',
    description: 'About',
  );
  static const con01AppPreferences = E2eShot(
    id: 'CON-01-app-preferences',
    screen: 'settings-profile',
    description: 'App preferences (settings §4.3)',
  );

  static const List<E2eShot> all = [
    fav01Favorited,
    fav01RelaunchDetails,
    fav02SavedEmpty,
    his01History,
    his01HistoryStatuses,
    his01SearchStatuses,
    his02CappedTop,
    his02CappedEnd,
    sav01Empty,
    sav01Listed,
    fdb01Report,
    fdb02Success,
    fdb03Filled,
    fdb04Error,
    fdb04RetrySuccess,
    aif01Question,
    aif01Final,
    aif01Created,
    cnt01Contact,
    cnt02Errors,
    cnt02MailOpened,
    cnt02MailUnavailable,
    con01HelpCenter,
    con01HelpTips,
    con01WeeklyTip,
    con01About,
    con01AppPreferences,
  ];
}
