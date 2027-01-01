import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../domain/models/deck.dart';

/// All decks, most recently edited first.
final decksProvider = StreamProvider<List<Deck>>(
  (ref) => ref.watch(deckDaoProvider).watchDecks(),
);

/// The folders on the deck shelf, by name.
final deckFoldersProvider = StreamProvider<List<DeckFolder>>(
  (ref) => ref.watch(deckDaoProvider).watchFolders(),
);

/// The decks filed in a folder, most recently edited first.
final folderDecksProvider = Provider.autoDispose.family<List<Deck>, int>(
  (ref, folderId) => [
    for (final deck in ref.watch(decksProvider).valueOrNull ?? const <Deck>[])
      if (deck.folderId == folderId) deck,
  ],
);

/// The cards a folder's picture can be picked from: what its decks hold.
final folderEntriesProvider = StreamProvider.autoDispose
    .family<List<DeckEntry>, int>(
      (ref, folderId) =>
          ref.watch(deckDaoProvider).watchFolderEntries(folderId),
    );

/// The card that stands for a folder when the user has not picked one: the
/// picture of its most recently edited deck that has one.
final folderAutomaticThumbnailProvider = Provider.autoDispose
    .family<DeckEntry?, int>((ref, folderId) {
      for (final deck in ref.watch(folderDecksProvider(folderId))) {
        final revision = deck.activeRevision;
        if (revision == null) continue;
        final entry = ref
            .watch(compositionProvider(revision.id))
            .valueOrNull
            ?.thumbnailFor(deck.thumbnailCardNumber);
        if (entry != null) return entry;
      }
      return null;
    });

final deckProvider = StreamProvider.autoDispose.family<Deck?, int>(
  (ref, deckId) => ref.watch(deckDaoProvider).watchDeck(deckId),
);

/// The cards in one revision, resolved against the library.
final revisionEntriesProvider = StreamProvider.autoDispose
    .family<List<DeckEntry>, int>(
      (ref, revisionId) =>
          ref.watch(deckDaoProvider).watchRevisionEntries(revisionId),
    );

/// A revision's cards split into main and egg decks, with its legality
/// checked. Rebuilt whenever the revision's cards change.
final compositionProvider = Provider.autoDispose
    .family<AsyncValue<DeckComposition>, int>(
      (ref, revisionId) => ref
          .watch(revisionEntriesProvider(revisionId))
          .whenData(DeckComposition.new),
    );

/// Copies of each card number in a revision, so the card picker can show what
/// is already in the deck without resolving every entry again.
final revisionQuantitiesProvider = Provider.autoDispose
    .family<Map<String, int>, int>((ref, revisionId) {
      final entries = ref
          .watch(revisionEntriesProvider(revisionId))
          .valueOrNull;
      if (entries == null) return const {};
      return {for (final entry in entries) entry.cardNumber: entry.quantity};
    });
