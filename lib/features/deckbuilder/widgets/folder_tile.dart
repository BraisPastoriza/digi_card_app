import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/router/navigation.dart';
import '../../../core/theme/app_theme.dart';
import '../../../domain/models/deck.dart';
import '../../../l10n/l10n.dart';
import '../deck_providers.dart';
import 'deck_name_dialog.dart';
import 'deck_thumbnail_sheet.dart';
import 'deck_tile.dart';

/// Names a new folder and opens it, where decks can be brought in.
Future<void> createAndOpenFolder(BuildContext context, WidgetRef ref) async {
  final name = await showDeckNameDialog(
    context,
    title: context.l10n.folderNew,
    label: context.l10n.folderNameLabel,
    confirmLabel: context.l10n.actionCreate,
  );
  if (name == null) return;
  final folderId = await ref.read(deckDaoProvider).createFolder(name);
  if (context.mounted) context.pushOnce('/decks/folders/$folderId');
}

Future<void> renameFolder(
  BuildContext context,
  WidgetRef ref,
  DeckFolder folder,
) async {
  final dao = ref.read(deckDaoProvider);
  final name = await showDeckNameDialog(
    context,
    title: context.l10n.folderRename,
    label: context.l10n.folderNameLabel,
    initialValue: folder.name,
  );
  if (name != null) await dao.renameFolder(folder.id, name);
}

/// Deletes a folder once the user confirms, saying what becomes of its decks.
/// Returns whether it was deleted.
Future<bool> confirmDeleteFolder(
  BuildContext context,
  WidgetRef ref,
  DeckFolder folder,
) async {
  final dao = ref.read(deckDaoProvider);
  final count = ref.read(folderDecksProvider(folder.id)).length;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.l10n.deckDeleteTitle(folder.name)),
      content: Text(context.l10n.folderDeleteBody(count)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(context.l10n.actionCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
          child: Text(context.l10n.actionDelete),
        ),
      ],
    ),
  );
  if (confirmed != true) return false;
  await dao.deleteFolder(folder.id);
  return true;
}

/// What a long press on a folder offers.
Future<void> _showFolderActionsSheet(
  BuildContext context,
  WidgetRef ref,
  DeckFolder folder,
) {
  final scheme = Theme.of(context).colorScheme;
  return showModalBottomSheet<void>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(
              folder.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.drive_file_rename_outline),
            title: Text(context.l10n.actionRename),
            onTap: () {
              Navigator.of(sheetContext).pop();
              renameFolder(context, ref, folder);
            },
          ),
          ListTile(
            leading: const Icon(Icons.image_outlined),
            title: Text(context.l10n.folderThumbnail),
            onTap: () {
              Navigator.of(sheetContext).pop();
              showFolderThumbnailSheet(context, folder);
            },
          ),
          ListTile(
            leading: Icon(Icons.delete_outline, color: scheme.error),
            title: Text(
              context.l10n.actionDelete,
              style: TextStyle(color: scheme.error),
            ),
            onTap: () {
              Navigator.of(sheetContext).pop();
              confirmDeleteFolder(context, ref, folder);
            },
          ),
        ],
      ),
    ),
  );
}

/// A folder on the deck shelf.
class FolderTile extends ConsumerWidget {
  const FolderTile({super.key, required this.folder});

  final DeckFolder folder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final decks = ref.watch(folderDecksProvider(folder.id));
    final pinned = folder.thumbnailCardNumber;
    final entry =
        (pinned == null
            ? null
            : ref
                  .watch(folderEntriesProvider(folder.id))
                  .valueOrNull
                  ?.firstWhereOrNull((e) => e.cardNumber == pinned)) ??
        ref.watch(folderAutomaticThumbnailProvider(folder.id));

    return Material(
      color: AppSurfaces.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: () => context.pushOnce('/decks/folders/${folder.id}'),
        onLongPress: () => _showFolderActionsSheet(context, ref, folder),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppSurfaces.outline),
          ),
          child: Row(
            children: [
              ShelfArt(entry: entry, placeholder: Icons.folder_outlined),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        // What tells a folder from a deck once it has a
                        // card for a picture.
                        Icon(Icons.folder, size: 18, color: scheme.primary),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            folder.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      context.l10n.folderDeckCount(decks.length),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
