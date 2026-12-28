import 'dart:async';

import 'package:flutter/material.dart';
import 'product_details.dart';
import 'product_report_route.dart';
import '../core/app_keys.dart';
import '../core/app_services_scope.dart';
import '../core/clock.dart';
import '../models/allergen.dart';
import '../models/product.dart';
import '../models/user_profile.dart';
import '../services/feedback_service.dart';
import '../services/product_service.dart';
import '../services/removed_barcode_check.dart';
import '../services/scan_history_service.dart';
import '../services/search_cache.dart';
import '../widgets/e2e_target.dart';
import '../widgets/product_card.dart';
import '../widgets/skeleton_box.dart';
import '../widgets/state_view.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../utils/gtin.dart';
import '../utils/search_query.dart';
import '../utils/search_request_tracker.dart';
import '../utils/search_results.dart';
import '../widgets/barcode_not_found_sheet.dart';
import '../widgets/scan_mode_badge.dart';
import '../widgets/search_input.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SearchScreenContent extends StatefulWidget {
  final UserProfile userProfile;
  final List<Allergen> allergens;
  final ValueChanged<UserProfile> onProfileUpdated;

  /// Injected for tests; defaults to a Supabase-backed [ProductService].
  final ProductService? productService;

  /// Stores product reports from a result's "דווח בעיה" button and the
  /// details it opens. Injected for tests; null uses a Supabase-backed
  /// [FeedbackService] (see `productReportRoute`).
  final FeedbackService? feedbackService;

  /// Opens the add-product wizard for a typed barcode the catalog lacks, like
  /// the scan's #643 not-found sheet (#701). Null hides "הוספת המוצר".
  final Future<void> Function(String barcode)? onAddProduct;

  /// Whether a typed barcode with no live product belongs to a removed
  /// product (#745, as the Scan tab's `BarcodeLookup`, #713). Required, so a
  /// host cannot forget it and offer to add a barcode that can never be saved.
  final Future<bool> Function(String barcode) isRemovedBarcode;

  const SearchScreenContent({
    super.key,
    required this.userProfile,
    required this.allergens,
    required this.onProfileUpdated,
    this.productService,
    this.feedbackService,
    this.onAddProduct,
    required this.isRemovedBarcode,
  });

  @override
  State<SearchScreenContent> createState() => _SearchScreenContentState();
}

class _SearchScreenContentState extends State<SearchScreenContent> {
  final _searchController = TextEditingController();
  late final ProductService _productService =
      widget.productService ?? ProductService(Supabase.instance.client);

  /// Asks whether a typed barcode with no live product was removed (#745).
  late final _removedCheck =
      RemovedBarcodeCheck(isRemoved: widget.isRemovedBarcode);

  /// The shown barcode query belongs to a removed product: the barcode state
  /// says so and offers no "הוספת המוצר" (#745).
  bool _barcodeRemoved = false;

  /// Source of "now" for cache TTLs and scan-history timestamps (issue #430).
  late final AppClock _clock;
  final _scrollController = ScrollController();
  List<Product> _results = [];
  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _error;
  bool _isStaleData = false;
  int _currentPage = 0;
  bool _hasMore = true;

  /// When page 0 of the shown query was fetched; null while it loads or when
  /// the rows came from the offline cache. Load-more re-saves the list under
  /// this time so earlier pages keep their cache TTL (#521).
  DateTime? _firstPageFetchedAt;

  /// Shows the rows the filter level hides, for the current search only. A new
  /// query hides them again; the saved filter level never changes
  /// (`active-search-results.md` §5.7, #706).
  bool _showHidden = false;

  /// Why the last next-page request failed; null when it did not. Stops the
  /// fill check from retrying on its own (#706).
  String? _loadMoreError;

  /// Numbers list requests so only the latest one is applied (#512).
  final _requests = SearchRequestTracker();

  bool _isLatest(int requestId) => mounted && _requests.isLatest(requestId);

  /// Waits [searchDebounce] after the last change to the field (#701).
  Timer? _debounce;

  /// Whether the field holds text that has not been searched yet because the
  /// pause after the last keystroke has not ended (#701). The list area then
  /// shows the loading skeleton (§5.1), so the previous query's rows, results
  /// subtitle and empty states are never shown as the answer for the new text.
  bool _awaitingPause = false;

  @override
  void initState() {
    super.initState();
    _clock = AppServicesScope.of(context).clock;
    _searchController.addListener(_onFieldChanged);
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadInitialProducts());
  }

  Future<void> _loadInitialProducts() async {
    final requestId = _requests.begin('');
    setState(() {
      _isLoading = true;
      _isLoadingMore = false;
      _error = null;
      _loadMoreError = null;
    });

    try {
      final results = await _productService.searchProducts('');
      if (!_isLatest(requestId)) return;
      setState(() {
        _results = results;
        _isLoading = false;
        _hasMore = results.length >= searchPageSize;
      });
    } catch (e) {
      if (!_isLatest(requestId)) return;
      setState(() {
        _error = _friendlyErrorMessage(e);
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.removeListener(_onFieldChanged);
    _scrollController.removeListener(_onScroll);
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Whether the list is scrolled to within 200 px of its end.
  bool get _nearListEnd {
    final position = _scrollController.position;
    return position.pixels >= position.maxScrollExtent - 200;
  }

  void _onScroll() {
    if (_nearListEnd) _loadMore();
  }

  Future<void> _loadMore() async {
    // Page the query whose rows are shown: the field may already hold a newer
    // query that waits for the pause (#701).
    final query = _requests.lastQuery ?? '';
    if (_isLoading || _isLoadingMore || !_hasMore || query.isEmpty) return;

    final requestId = _requests.latestId;
    setState(() {
      _isLoadingMore = true;
      _loadMoreError = null;
    });

    try {
      final moreResults = await _productService.searchProducts(
        query,
        page: _currentPage + 1,
      );
      if (!_isLatest(requestId)) return;
      setState(() {
        // A new list, never an in-place addAll: the current one may be the
        // service's own.
        _results = [..._results, ...moreResults];
        if (moreResults.isNotEmpty) _currentPage++;
        _hasMore = moreResults.length >= searchPageSize;
        _isLoadingMore = false;
      });
      _scheduleFill();
      // Nothing new to cache for an empty page, rows served from the offline
      // cache, or a first page that has already expired.
      final fetchedAt = _firstPageFetchedAt;
      if (moreResults.isEmpty ||
          fetchedAt == null ||
          _clock.now().difference(fetchedAt) > SearchCache.staleThreshold) {
        return;
      }
      await SearchCache.save(query, _results, now: fetchedAt);
    } catch (e) {
      if (!_isLatest(requestId)) return;
      setState(() {
        _isLoadingMore = false;
        _loadMoreError = _friendlyErrorMessage(e);
      });
    }
  }

  /// Runs [_fillScreen] after the next frame, once the list has its new
  /// extent.
  void _scheduleFill() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _fillScreen());
  }

  /// Loads the next page while the visible rows do not reach the end of the
  /// screen, so a page the filter level hides does not leave the screen empty
  /// until the user scrolls (`active-search-results.md` §5.6, #706). Each
  /// loaded page schedules the next check; it stops at a short page, a
  /// failure, offline rows or a full screen.
  void _fillScreen() {
    if (!mounted ||
        _awaitingPause ||
        _isLoading ||
        _isLoadingMore ||
        !_hasMore ||
        _isStaleData ||
        _loadMoreError != null ||
        _searchController.text.trim().isEmpty) {
      return;
    }
    if (_view.shown.isNotEmpty &&
        _scrollController.hasClients &&
        !_nearListEnd) {
      return;
    }
    _loadMore();
  }

  /// "הצג" / "הסתר" on the hidden-results notice (#706).
  void _toggleHidden() {
    setState(() => _showHidden = !_showHidden);
    if (!_showHidden) _scheduleFill();
  }

  /// Controller listener. The controller also notifies on selection-only
  /// changes (the caret placed on first focus); those must not start a request
  /// (#512). It runs from [_onFieldChanged]'s debounce timer (#701).
  void _onSearchChanged() {
    final query = _searchController.text.trim();
    // The pause is over: the rows on screen, or the request started below,
    // belong to the field text from here on.
    _setAwaitingPause(false);
    if (!_requests.isNewQuery(query)) return;
    // A reveal belongs to one search; a retry of the same query keeps it.
    _showHidden = false;
    _search(query);
  }

  /// Controller listener: restarts a [searchDebounce] timer on every change,
  /// so [_onSearchChanged] runs once the user pauses typing, not for every
  /// letter (`active-search-results.md` §7.7, AS6, #701). Until then a field
  /// that differs from the shown query shows the loading skeleton.
  void _onFieldChanged() {
    _debounce?.cancel();
    _debounce = Timer(searchDebounce, _onSearchChanged);
    _setAwaitingPause(_requests.isNewQuery(_searchController.text.trim()));
  }

  /// Rebuilds only when [_awaitingPause] flips, not on every keystroke. When
  /// the pause ends on the shown query (text typed and deleted again), the
  /// rows come back and may need the next page to fill the screen.
  void _setAwaitingPause(bool value) {
    if (value == _awaitingPause) return;
    setState(() => _awaitingPause = value);
    if (!value) _scheduleFill();
  }

  Future<void> _search(String query) async {
    if (query.isEmpty) {
      setState(() {
        _error = null;
        _isStaleData = false;
        _currentPage = 0;
        _hasMore = true;
      });
      _loadInitialProducts();
      return;
    }

    final requestId = _requests.begin(query);
    setState(() {
      _isLoading = true;
      _isLoadingMore = false;
      _error = null;
      _loadMoreError = null;
      _isStaleData = false;
      _currentPage = 0;
      _hasMore = true;
      _firstPageFetchedAt = null;
      _barcodeRemoved = false;
    });

    final List<Product> results;
    final DateTime fetchedAt;
    try {
      results = await _productService.searchProducts(query);
      fetchedAt = _clock.now();
      await SearchCache.save(query, results, now: fetchedAt);
    } catch (e) {
      final cached = await SearchCache.load(query, now: _clock.now());
      if (!_isLatest(requestId)) return;
      setState(() {
        if (cached != null && cached.isNotEmpty) {
          _results = cached;
          _isStaleData = true;
          _error = null;
          // The cached list already holds every page loaded when it was
          // saved, so paging on from page 1 would append duplicate rows.
          // "נסה שוב" refetches from page 0 and turns paging back on (#523).
          _hasMore = false;
        } else {
          _results = [];
          _error = _friendlyErrorMessage(e);
        }
        _isLoading = false;
      });
      return;
    }
    // A superseded query is not worth a second request.
    if (!_isLatest(requestId)) return;
    // Outside the cache fallback: the server already said "no live product",
    // so a failed or slow removed check is an error, never saved rows (#745).
    final bool removed;
    try {
      removed = await _removedCheck.check(query, results);
    } catch (e) {
      if (!_isLatest(requestId)) return;
      setState(() {
        _results = [];
        _error = _friendlyErrorMessage(e);
        _isLoading = false;
      });
      return;
    }
    if (!_isLatest(requestId)) return;
    setState(() {
      _firstPageFetchedAt = fetchedAt;
      _results = results;
      _barcodeRemoved = removed;
      _isLoading = false;
      _hasMore = results.length >= searchPageSize;
    });
    _scheduleFill();
  }

  /// Explicit retry entry point for the error/stale StateViews. Calls [_search]
  /// directly and skips the listener's unchanged-query check on purpose, so the
  /// same query is requested again (#512).
  void _retrySearch() => _search(_searchController.text.trim());

  String _friendlyErrorMessage(dynamic error) {
    final msg = error.toString().toLowerCase();
    if (msg.contains('socketexception') ||
        msg.contains('connection') ||
        msg.contains('network')) {
      return 'אין חיבור לאינטרנט. בדוק את החיבור ונסה שוב.';
    }
    if (msg.contains('timeout')) {
      return 'הבקשה ארכה יותר מדי זמן. נסה שוב.';
    }
    if (msg.contains('401') || msg.contains('403')) {
      return 'שגיאת הרשאה. אנא פנה לתמיכה.';
    }
    if (msg.contains('500') || msg.contains('502') || msg.contains('503')) {
      return 'שגיאת שרת. נסה שוב מאוחר יותר.';
    }
    return 'שגיאה לא צפויה. נסה שוב.';
  }

  /// The loaded rows to show and how many the filter level hides (#706).
  SearchResultsView get _view => SearchResultsView.of(
        widget.userProfile,
        _results,
        showHidden: _showHidden,
      );

  /// The scan badge leaves the search overlay for the Scan viewfinder (§5.5).
  /// The overlay is pushed over `SearchScanScreen`, so popping reveals it.
  void _returnToScanner() => Navigator.maybePop(context);

  /// "הוספת המוצר" for a typed unknown barcode: opens the wizard, then runs
  /// the query again so a product just added is listed (#701).
  Future<void> _addProduct(String barcode) async {
    await widget.onAddProduct?.call(barcode);
    if (mounted) _retrySearch();
  }

  /// A typed valid barcode with no product (#701, `active-search-results.md`
  /// §5.3): the scan's not-found copy and "הוספת המוצר"; an in-store code is
  /// explained and offers no action. A removed product's barcode shows the
  /// scan's removed copy and offers no action either (#745).
  Widget _barcodeNotFound(BarcodeSearch search) {
    final canAdd = !search.isInStore &&
        !_barcodeRemoved &&
        widget.onAddProduct != null;
    return E2ETarget(
      id: AppKeys.searchBarcodeNotFound,
      child: StateView(
        icon: Icons.search_off,
        title: _barcodeRemoved
            ? BarcodeNotFoundSheet.removedTitle
            : BarcodeNotFoundSheet.title,
        message: search.isInStore
            ? BarcodeProblem.inStore.message
            : _barcodeRemoved
                ? BarcodeNotFoundSheet.removedBody
                : BarcodeNotFoundSheet.body,
        actionLabel: canAdd ? BarcodeNotFoundSheet.addProductLabel : null,
        onAction: canAdd ? () => _addProduct(search.barcode) : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Compute the view once per frame rather than once per read (the
    // empty-state branches, itemCount and itemBuilder all consume it).
    final view = _view;
    final filteredResults = view.shown;
    final query = _searchController.text.trim();
    final loadMoreError = _loadMoreError;
    final notice = query.isNotEmpty && view.hiddenCount > 0
        ? _HiddenResultsNotice(
            hiddenCount: view.hiddenCount,
            showingHidden: _showHidden,
            onToggle: _toggleHidden,
          )
        : null;
    // A state view under the hidden-results notice (§5.7).
    Widget withNotice(Widget child) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?notice,
              Expanded(child: child),
            ],
          ),
        );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          // Glossary detail bar (#559, as #484): `titleSm` (the spec's
          // `titleMedium`) in onSurface; right-aligned by the theme (DD-15).
          title: Text(
            'חיפוש מוצרים',
            style: AppTypography.titleSm.copyWith(color: colorScheme.onSurface),
          ),
          backgroundColor: colorScheme.surface,
        ),
        body: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            children: [
              E2ETarget(
                id: AppKeys.searchField,
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: SearchInput.productSearchHint,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: ScanModeBadge(onPressed: _returnToScanner),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              // Only show the "showing cached results" banner when there are
              // actually cached rows to show; the stale-empty StateView below
              // covers the contradictory empty case on its own.
              if (!_awaitingPause &&
                  _isStaleData &&
                  filteredResults.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: context.colors.warningContainer,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: context.colors.warning),
                  ),
                  child: Row(
                    textDirection: TextDirection.rtl,
                    children: [
                      Icon(Icons.cloud_off,
                          color: context.colors.warning, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'מצב לא מקוון - מציג תוצאות שמורות',
                          style: AppTypography.labelSm,
                        ),
                      ),
                      TextButton(
                        onPressed: _retrySearch,
                        child: const Text('נסה שוב'),
                      ),
                    ],
                  ),
                ),
              // During the pause the rows still belong to the previous query;
              // every state below describes the shown query only (#701).
              if (_isLoading || _awaitingPause)
                const Expanded(child: SearchLoadingSkeleton())
              else if (_error != null)
                Expanded(
                  child: StateView(
                    icon: Icons.wifi_off,
                    title: 'שגיאה בטעינת תוצאות',
                    // Surface the specific message computed by
                    // _friendlyErrorMessage() (no connection / timeout / auth /
                    // server 5xx) rather than a generic network string.
                    // _error is guaranteed non-null in this branch.
                    message: _error,
                    actionLabel: 'נסה שוב',
                    onAction: _retrySearch,
                  ),
                )
              else if (_isStaleData && filteredResults.isEmpty)
                withNotice(
                  StateView(
                    icon: Icons.cloud_off,
                    title: view.hiddenCount > 0
                        ? 'המסנן מסתיר את כל המוצרים השמורים'
                        : 'אין מוצרים שמורים תואמים',
                    message: 'נסה שוב כשתחזור למצב מקוון',
                  ),
                )
              else if (query.isNotEmpty &&
                  _results.isNotEmpty &&
                  filteredResults.isEmpty &&
                  _loadMoreError != null)
                withNotice(
                  StateView(
                    icon: Icons.wifi_off,
                    title: 'שגיאה בטעינת תוצאות',
                    message: _loadMoreError,
                    actionLabel: 'נסה שוב',
                    onAction: _loadMore,
                  ),
                )
              else if (query.isNotEmpty &&
                  _results.isNotEmpty &&
                  filteredResults.isEmpty &&
                  _hasMore)
                // Every loaded row is hidden and more pages are being
                // checked (§5.7).
                withNotice(const SearchLoadingSkeleton())
              else if (_results.isNotEmpty &&
                  filteredResults.isEmpty &&
                  _searchController.text.isNotEmpty)
                withNotice(
                  const StateView(
                    icon: Icons.filter_alt_off,
                    title: 'אין מוצרים העונים על המסנן',
                    message: 'נסה מילת חיפוש אחרת או שנה את המסנן',
                  ),
                )
              else if (_results.isNotEmpty && filteredResults.isEmpty)
                const Expanded(
                  child: StateView(
                    icon: Icons.filter_alt_off,
                    title: 'המסנן הנוכחי מסתיר את כל המוצרים',
                    message: 'שנה את המסנן כדי להציג מוצרים',
                  ),
                )
              // Only once the lookup for this exact barcode has ended: during
              // the pause the rows still belong to the previous query, and
              // offering "הוספת המוצר" then could duplicate a known product.
              else if (SearchQuery.parse(query) case final BarcodeSearch search
                  when _requests.lastQuery == query &&
                      _results.isEmpty &&
                      filteredResults.isEmpty)
                Expanded(child: _barcodeNotFound(search))
              else if (_searchController.text.isNotEmpty && filteredResults.isEmpty)
                const Expanded(
                  child: StateView(
                    icon: Icons.search_off,
                    title: 'לא נמצאו תוצאות',
                    message: 'נסה מילת חיפוש אחרת או סרוק ברקוד',
                  ),
                )
              else if (_searchController.text.isEmpty && filteredResults.isEmpty)
                const Expanded(
                  child: StateView(
                    icon: Icons.inventory_2_outlined,
                    title: 'אין מוצרים במערכת',
                  ),
                )
              else
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (query.isNotEmpty) _ResultsSubtitle(query: query),
                      ?notice,
                      Expanded(
                        child: ListView.builder(
                          controller: _scrollController,
                          itemCount: filteredResults.length +
                              (_isLoadingMore || loadMoreError != null ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (index >= filteredResults.length) {
                              // A failed next page under visible rows: a
                              // short list cannot scroll to retry, so say
                              // so and offer "נסה שוב" (§5.7).
                              if (!_isLoadingMore && loadMoreError != null) {
                                return _LoadMoreErrorRow(
                                  message: loadMoreError,
                                  onRetry: _loadMore,
                                );
                              }
                              return const Center(
                                child: Padding(
                                  padding: EdgeInsets.all(16),
                                  child: CircularProgressIndicator(),
                                ),
                              );
                            }
                            final product = filteredResults[index];
                            return E2ETarget(
                              id: AppKeys.searchResultRow(product.id),
                              child: ProductCard(
                                product: product,
                                userProfile: widget.userProfile,
                                onTap: () async {
                                  // Resolving a search result to its details is a
                                  // "scan" event for history purposes (#77).
                                  ScanHistoryService.record(
                                    product,
                                    widget.userProfile,
                                    now: _clock.now(),
                                  );
                                  final result = await Navigator.push<bool>(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => ProductDetailsScreen(
                                        product: product,
                                        userProfile: widget.userProfile,
                                        allergenCatalog: widget.allergens,
                                        feedbackService: widget.feedbackService,
                                      ),
                                    ),
                                  );
                                  if (result == true && mounted) {
                                    _loadInitialProducts();
                                  }
                                },
                                onReport: () => Navigator.push(
                                  context,
                                  productReportRoute(
                                    product,
                                    feedbackService: widget.feedbackService,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Showing results for …" line above the list for a typed query
/// (`active-search-results.md` §2.3 / §4.2, AS5). Wraps instead of truncating
/// so a long query stays readable at large text scales.
class _ResultsSubtitle extends StatelessWidget {
  const _ResultsSubtitle({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Text(
        searchResultsSubtitle(query),
        textAlign: TextAlign.right,
        style: AppTypography.labelSmRegular.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Says how many loaded matches the filter level hides, with a button that
/// shows them for this search only, or hides them again
/// (`active-search-results.md` §5.7, #706). The text wraps instead of
/// truncating, so it stays readable at large text scales.
class _HiddenResultsNotice extends StatelessWidget {
  const _HiddenResultsNotice({
    required this.hiddenCount,
    required this.showingHidden,
    required this.onToggle,
  });

  final int hiddenCount;
  final bool showingHidden;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            showingHidden ? Icons.visibility : Icons.visibility_off,
            size: 16,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              showingHidden
                  ? shownHiddenResultsNotice(hiddenCount)
                  : hiddenResultsNotice(hiddenCount),
              style: AppTypography.labelSm.copyWith(
                color: colorScheme.onSurface,
              ),
            ),
          ),
          TextButton(
            onPressed: onToggle,
            child: Text(showingHidden ? 'הסתר' : 'הצג'),
          ),
        ],
      ),
    );
  }
}

/// End-of-list row for a next page that failed while some rows are visible:
/// "שגיאה בטעינת תוצאות", the error message and "נסה שוב"
/// (`active-search-results.md` §5.7, #706). Text wraps at large text scales.
class _LoadMoreErrorRow extends StatelessWidget {
  const _LoadMoreErrorRow({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          Icon(Icons.wifi_off, size: 20, color: colorScheme.onSurfaceVariant),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'שגיאה בטעינת תוצאות',
                  style: AppTypography.labelSm.copyWith(
                    color: colorScheme.onSurface,
                  ),
                ),
                Text(
                  message,
                  style: AppTypography.labelSmRegular.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('נסה שוב')),
        ],
      ),
    );
  }
}

/// Shimmer loading placeholder for the active-search results list
/// (`active-search-results.md §5.1`).
///
/// Renders a fixed [ListView] of 4 [SearchLoadingSkeletonRow]s that mirror the
/// real product-card row layout, so the skeleton visually aligns with the live
/// list when results arrive — replacing the previous centered spinner.
class SearchLoadingSkeleton extends StatelessWidget {
  const SearchLoadingSkeleton({super.key});

  static const int _placeholderRowCount = 4;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      // Loading placeholders are not scrollable content.
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      itemCount: _placeholderRowCount,
      itemBuilder: (context, _) => const SearchLoadingSkeletonRow(),
    );
  }
}

/// A single 80 pt shimmer row mimicking the [ProductCard] layout: a 48×48
/// thumbnail, two stacked text lines, and a status-pill stub.
class SearchLoadingSkeletonRow extends StatelessWidget {
  const SearchLoadingSkeletonRow({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 80,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: const Row(
        children: [
          SkeletonBox(width: 48, height: 48, borderRadius: 8),
          SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(width: 140, height: 14),
                SizedBox(height: AppSpacing.xs),
                SkeletonBox(width: 80, height: 12),
              ],
            ),
          ),
          SizedBox(width: AppSpacing.md),
          SkeletonBox(width: 56, height: 24, borderRadius: 12),
        ],
      ),
    );
  }
}
