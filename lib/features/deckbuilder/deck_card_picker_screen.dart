import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/router/navigation.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/models/deck.dart';
import '../../domain/models/digimon_card.dart';
import '../../shared/widgets/common.dart';
import '../library/library_providers.dart';
import '../../l10n/l10n.dart';
import '../../l10n/labels.dart';
import '../../shared/widgets/card_thumbnail.dart';
import '../library/widgets/filter_sheet.dart';
import 'widgets/deck_card_tile.dart';
import 'deck_providers.dart';
import 'staple_providers.dart';

/// Card search wired to a deck revision: tapping a card adds a copy and opens
/// its stepper, and the running deck counts stay visible while browsing.
///
/// It shares the library's filter state deliberately — a player who has just
/// narrowed the library to "red Lv.4" expects the same view when they come to
/// add those cards to a deck.
///
/// The row of chips above the results picks what is being searched: the whole
/// library, or one staple list. Scoping the existing search rather than
/// opening a list of its own means the search box, the filters, the deck
/// counts and the copy steppers all keep working inside a list.
class DeckCardPickerScreen extends ConsumerStatefulWidget {
  const DeckCardPickerScreen({
    super.key,
    required this.deckId,
    required this.revisionId,
  });

  final int deckId;
  final int revisionId;

  @override
  ConsumerState<DeckCardPickerScreen> createState() =>
      _DeckCardPickerScreenState();
}

class _DeckCardPickerScreenState extends ConsumerState<DeckCardPickerScreen> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _debounce;

  /// Card number whose stepper is open, if any.
  String? _openCard;

  @override
  void initState() {
    super.initState();
    _controller.text = ref
        .read(cardFilterProvider(CardSearchScope.deckBuilder))
        .query;
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    // Cancelled first, so a pending keystroke cannot write the query back
    // after it has been cleared.
    _debounce?.cancel();
    // A search is a throwaway act: leaving this screen clears it, so coming
    // back — or opening the other search — starts fresh rather than on top of
    // whatever was last looked up.
    ref.invalidate(cardFilterProvider(CardSearchScope.deckBuilder));
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      ref
          .read(cardFilterProvider(CardSearchScope.deckBuilder).notifier)
          .setQuery(value);
    });
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 600) {
      ref
          .read(cardSearchProvider(CardSearchScope.deckBuilder).notifier)
          .loadMore();
    }
  }

  /// A card with no copies yet is added by the tap that opens its stepper —
  /// the common case is "add one", and making that two taps would be tedious
  /// across fifty cards.
  void _onCardTap(DigimonCard card) {
    final quantity =
        ref.read(revisionQuantitiesProvider(widget.revisionId))[card.number] ??
        0;
    if (_openCard == card.number) {
      setState(() => _openCard = null);
      return;
    }
    setState(() => _openCard = card.number);
    if (quantity == 0) _adjust(card, 1);
  }

  Future<void> _adjust(DigimonCard card, int delta) async {
    final quantity = await ref
        .read(deckDaoProvider)
        .adjustQuantity(
          revisionId: widget.revisionId,
          card: card,
          delta: delta,
        );
    if (!mounted) return;
    if (delta > 0 && quantity == 0) return;
    if (delta > 0 && quantity >= card.copyLimit) {
      // Silently capping would look like a dropped tap, so say why.
      final limitedBy = card.activeLimitation;
      if (limitedBy != null) {
        _say(
          context.l10n.pickerCopyCapped(
            card.name,
            limitedBy.type.name(context.l10n).toLowerCase(),
            card.copyLimit,
          ),
        );
      }
      return;
    }
    if (delta > 0) _warnAboutPairs(card);
  }

  /// Says so when the card just added is banned alongside one already in the
  /// deck.
  ///
  /// The card still goes in — the deck screen lists the clash as an error, and
  /// a player mid-build may well be on their way to taking the other one out —
  /// but finding out only at validation time is finding out too late.
  void _warnAboutPairs(DigimonCard card) {
    final composition = ref
        .read(compositionProvider(widget.revisionId))
        .valueOrNull;
    final conflicts = composition?.pairConflictsWith(card) ?? const [];
    if (conflicts.isEmpty) return;

    _say(
      context.l10n.pickerBannedPairWarning(
        card.name,
        conflicts.map((e) => e.card.name).join(', '),
      ),
    );
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(cardFilterProvider(CardSearchScope.deckBuilder));
    final results = ref.watch(cardSearchProvider(CardSearchScope.deckBuilder));
    final quantities = ref.watch(revisionQuantitiesProvider(widget.revisionId));
    final composition = ref
        .watch(compositionProvider(widget.revisionId))
        .valueOrNull;

    return Scaffold(
      body: Column(
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => context.pop(),
                    icon: const Icon(Icons.arrow_back),
                  ),
                  Expanded(
                    child: TextField(
                      onTap: showKeyboard,
                      controller: _controller,
                      textInputAction: TextInputAction.search,
                      onChanged: _onQueryChanged,
                      decoration: InputDecoration(
                        hintText: context.l10n.pickerSearchHint,
                        prefixIcon: const Icon(Icons.search, size: 20),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filledTonal(
                    onPressed: () async {
                      final updated = await showFilterSheet(context, filter);
                      if (updated != null) {
                        ref
                            .read(
                              cardFilterProvider(
                                CardSearchScope.deckBuilder,
                              ).notifier,
                            )
                            .update(updated);
                      }
                    },
                    icon: Badge(
                      isLabelVisible: filter.activeFacetCount > 0,
                      label: Text('${filter.activeFacetCount}'),
                      child: const Icon(Icons.tune, size: 20),
                    ),
                  ),
                ],
              ),
            ),
          ),
          _StapleSources(
            selected: filter.cardNumbers,
            onSelect: (numbers) => ref
                .read(cardFilterProvider(CardSearchScope.deckBuilder).notifier)
                .update(filter.copyWith(cardNumbers: numbers)),
          ),
          if (composition != null) _DeckCounter(composition: composition),
          Expanded(
            child: results.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => EmptyState(
                icon: Icons.error_outline,
                title: context.l10n.searchFailed,
                message: '$error',
              ),
              data: (state) => state.cards.isEmpty
                  ? EmptyState(
                      icon: Icons.search_off,
                      title: context.l10n.searchNoCards,
                      message: filter.cardNumbers.isEmpty
                          ? context.l10n.pickerNoCardsFiltered
                          : context.l10n.pickerNoCardsInList,
                      action: filter.activeFacetCount == 0
                          ? null
                          : OutlinedButton(
                              onPressed: () => ref
                                  .read(
                                    cardFilterProvider(
                                      CardSearchScope.deckBuilder,
                                    ).notifier,
                                  )
                                  .clearFacets(),
                              child: Text(context.l10n.searchClearFilters),
                            ),
                    )
                  : GestureDetector(
                      // Tapping the background closes an open stepper.
                      onTap: () => setState(() => _openCard = null),
                      behavior: HitTestBehavior.translucent,
                      child: CustomScrollView(
                        controller: _scrollController,
                        slivers: [
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                            sliver: SliverGrid(
                              gridDelegate:
                                  const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 150,
                                    mainAxisSpacing: 14,
                                    crossAxisSpacing: 12,
                                    childAspectRatio: cardAspectRatio,
                                  ),
                              delegate: SliverChildBuilderDelegate((
                                context,
                                index,
                              ) {
                                final card = state.cards[index];
                                return DeckCardTile(
                                  card: card,
                                  quantity: quantities[card.number] ?? 0,
                                  expanded: _openCard == card.number,
                                  onTap: () => _onCardTap(card),
                                  onAdjust: (delta) => _adjust(card, delta),
                                  onInfo: () =>
                                      context.pushOnce('/card/${card.number}'),
                                );
                              }, childCount: state.cards.length),
                            ),
                          ),
                          const SliverToBoxAdapter(child: SizedBox(height: 24)),
                        ],
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Picks what the search runs over: everything, or one staple list.
///
/// Nothing shows when the user has no lists — a row with a single "All cards"
/// chip in it would only take up space.
class _StapleSources extends ConsumerWidget {
  const _StapleSources({required this.selected, required this.onSelect});

  /// Card numbers the search is currently scoped to, empty for the library.
  final Set<String> selected;
  final void Function(Set<String>) onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists = ref.watch(stapleListsProvider).valueOrNull ?? const [];
    if (lists.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(
              label: Text(context.l10n.pickerAllCards),
              selected: selected.isEmpty,
              visualDensity: VisualDensity.compact,
              labelStyle: const TextStyle(fontSize: 12),
              onSelected: (_) => onSelect(const {}),
            ),
          ),
          for (final list in lists)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(
                  context.l10n.pickerListChip(list.name, list.count),
                ),
                // A list is the source when the search is scoped to exactly
                // its cards; comparing the sets keeps two lists that happen
                // to overlap from both looking selected.
                selected:
                    selected.isNotEmpty &&
                    selected.length == list.cardNumbers.length &&
                    selected.containsAll(list.cardNumbers),
                visualDensity: VisualDensity.compact,
                labelStyle: const TextStyle(fontSize: 12),
                onSelected: (chosen) =>
                    onSelect(chosen ? list.cardNumbers.toSet() : const {}),
              ),
            ),
        ],
      ),
    );
  }
}

/// Running totals so the user knows when to stop adding without leaving the
/// picker.
class _DeckCounter extends StatelessWidget {
  const _DeckCounter({required this.composition});

  final DeckComposition composition;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final main = composition.mainDeckCount;
    final eggs = composition.eggDeckCount;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      color: AppSurfaces.surface,
      child: Row(
        children: [
          _Counter(
            label: context.l10n.pickerMainDeck,
            current: main,
            total: DeckRules.mainDeckSize,
            complete: main == DeckRules.mainDeckSize,
          ),
          const SizedBox(width: 20),
          _Counter(
            label: context.l10n.pickerEggDeck,
            current: eggs,
            total: DeckRules.maxEggDeckSize,
            complete: eggs <= DeckRules.maxEggDeckSize,
          ),
          // The hint takes what the counters leave rather than pushing off the
          // end of the row: how long it runs depends on the language.
          Expanded(
            child: Text(
              context.l10n.pickerTapHint,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

class _Counter extends StatelessWidget {
  const _Counter({
    required this.label,
    required this.current,
    required this.total,
    required this.complete,
  });

  final String label;
  final int current;
  final int total;
  final bool complete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          '$current',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: complete ? scheme.onSurface : scheme.error,
          ),
        ),
        Text(
          '/$total',
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
