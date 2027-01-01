import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../domain/models/deck.dart';
import '../../../l10n/l10n.dart';
import '../deck_providers.dart';

/// Brings decks into [folder], several at a time. Decks filed in another
/// folder are offered too, saying which one they would leave.
Future<void> showAddDecksToFolderSheet(
  BuildContext context,
  DeckFolder folder,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _AddDecksToFolderSheet(folder: folder),
  );
}

class _AddDecksToFolderSheet extends ConsumerStatefulWidget {
  const _AddDecksToFolderSheet({required this.folder});

  final DeckFolder folder;

  @override
  ConsumerState<_AddDecksToFolderSheet> createState() =>
      _AddDecksToFolderSheetState();
}

class _AddDecksToFolderSheetState
    extends ConsumerState<_AddDecksToFolderSheet> {
  final _selected = <int>{};

  @override
  Widget build(BuildContext context) {
    final folderNames = {
      for (final folder
          in ref.watch(deckFoldersProvider).valueOrNull ?? const <DeckFolder>[])
        folder.id: folder.name,
    };
    final decks = [
      for (final deck in ref.watch(decksProvider).valueOrNull ?? const <Deck>[])
        if (deck.folderId != widget.folder.id) deck,
    ];

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(
              context.l10n.folderAddDecks,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              widget.folder.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const Divider(height: 1),
          if (decks.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                context.l10n.folderNothingToAdd,
                textAlign: TextAlign.center,
              ),
            )
          else ...[
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: decks.length,
                itemBuilder: (context, index) {
                  final deck = decks[index];
                  final folderName = folderNames[deck.folderId];
                  return CheckboxListTile(
                    value: _selected.contains(deck.id),
                    onChanged: (value) => setState(
                      () => value ?? false
                          ? _selected.add(deck.id)
                          : _selected.remove(deck.id),
                    ),
                    title: Text(
                      deck.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: folderName == null ? null : Text(folderName),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _selected.isEmpty ? null : _add,
                  child: Text(
                    _selected.isEmpty
                        ? context.l10n.folderAddDecks
                        : context.l10n.folderAddDecksCount(_selected.length),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _add() async {
    await ref.read(deckDaoProvider).moveDecks(_selected, widget.folder.id);
    if (mounted) Navigator.of(context).pop();
  }
}
