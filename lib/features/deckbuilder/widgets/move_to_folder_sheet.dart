import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../domain/models/deck.dart';
import '../../../l10n/l10n.dart';
import '../deck_providers.dart';
import 'deck_name_dialog.dart';

/// Files [deck] in a folder the user picks or creates, or takes it out of the
/// one it is in.
Future<void> showMoveToFolderSheet(BuildContext context, Deck deck) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _MoveToFolderSheet(deck: deck),
  );
}

class _MoveToFolderSheet extends ConsumerWidget {
  const _MoveToFolderSheet({required this.deck});

  final Deck deck;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final folders = ref.watch(deckFoldersProvider).valueOrNull ?? const [];

    Widget option(IconData icon, String name, int? folderId) => ListTile(
      leading: Icon(icon),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: deck.folderId == folderId
          ? Icon(Icons.check, color: scheme.primary)
          : null,
      onTap: () => _move(context, ref, folderId),
    );

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(
              context.l10n.folderMoveTo,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              deck.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  leading: const Icon(Icons.create_new_folder_outlined),
                  title: Text(context.l10n.folderNew),
                  onTap: () => _moveToNew(context, ref),
                ),
                option(Icons.folder_off_outlined, context.l10n.folderNone, null),
                for (final folder in folders)
                  option(Icons.folder_outlined, folder.name, folder.id),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _moveToNew(BuildContext context, WidgetRef ref) async {
    final name = await showDeckNameDialog(
      context,
      title: context.l10n.folderNew,
      label: context.l10n.folderNameLabel,
      confirmLabel: context.l10n.actionCreate,
    );
    if (name == null || !context.mounted) return;
    final folderId = await ref.read(deckDaoProvider).createFolder(name);
    if (context.mounted) await _move(context, ref, folderId);
  }

  Future<void> _move(BuildContext context, WidgetRef ref, int? folderId) async {
    await ref.read(deckDaoProvider).moveDecks([deck.id], folderId);
    if (context.mounted) Navigator.of(context).pop();
  }
}
