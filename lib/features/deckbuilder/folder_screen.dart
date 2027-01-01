import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/router/navigation.dart';
import '../../domain/models/deck.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import 'deck_providers.dart';
import 'widgets/add_decks_to_folder_sheet.dart';
import 'widgets/deck_thumbnail_sheet.dart';
import 'widgets/deck_tile.dart';
import 'widgets/folder_tile.dart';

/// The decks filed in one folder.
class FolderScreen extends ConsumerWidget {
  const FolderScreen({super.key, required this.folderId});

  final int folderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final folders = ref.watch(deckFoldersProvider);
    final decks = ref.watch(folderDecksProvider(folderId));

    if (folders.isLoading || ref.watch(decksProvider).isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final back = IconButton(
      onPressed: () => context.goBack('/decks'),
      icon: const Icon(Icons.arrow_back),
    );
    final folder = folders.valueOrNull?.firstWhereOrNull(
      (f) => f.id == folderId,
    );
    if (folder == null) {
      return Scaffold(
        appBar: AppBar(leading: back),
        body: EmptyState(
          icon: Icons.folder_off_outlined,
          title: context.l10n.folderNotFound,
          message: context.l10n.deckNotFoundMessage,
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: back,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(folder.name, overflow: TextOverflow.ellipsis),
            Text(
              context.l10n.folderDeckCount(decks.length),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<void Function()>(
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: () => showAddDecksToFolderSheet(context, folder),
                child: Text(context.l10n.folderAddDecks),
              ),
              PopupMenuItem(
                value: () => renameFolder(context, ref, folder),
                child: Text(context.l10n.folderRename),
              ),
              PopupMenuItem(
                value: () => showFolderThumbnailSheet(context, folder),
                child: Text(context.l10n.folderThumbnail),
              ),
              PopupMenuItem(
                value: () => _delete(context, ref, folder),
                child: Text(
                  context.l10n.folderDelete,
                  style: TextStyle(color: scheme.error),
                ),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => createAndOpenDeck(context, ref, folderId: folderId),
        icon: const Icon(Icons.add),
        label: Text(context.l10n.decksNewDeck),
      ),
      body: decks.isEmpty
          ? EmptyState(
              icon: Icons.folder_open_outlined,
              title: context.l10n.folderEmptyTitle,
              message: context.l10n.folderEmptyMessage,
              action: FilledButton.icon(
                onPressed: () => showAddDecksToFolderSheet(context, folder),
                icon: const Icon(Icons.drive_file_move_outline, size: 18),
                label: Text(context.l10n.folderAddDecks),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              itemCount: decks.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, index) => DeckTile(deck: decks[index]),
            ),
    );
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    DeckFolder folder,
  ) async {
    final deleted = await confirmDeleteFolder(context, ref, folder);
    if (deleted && context.mounted) context.goBack('/decks');
  }
}
