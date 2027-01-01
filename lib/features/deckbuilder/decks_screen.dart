import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/router/navigation.dart';
import '../../domain/models/deck.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/game_mode_switcher.dart';
import 'backup_actions.dart';
import 'deck_providers.dart';
import 'restriction_notice.dart';
import 'widgets/deck_tile.dart';
import 'widgets/folder_tile.dart';
import 'widgets/staples_tab.dart';

/// The deck shelf: the decks the user has built, and the staple lists they
/// keep at hand while building them.
///
/// Staples live here rather than in a tab of their own: they are lists of
/// cards, read while a deck is being put together, so they belong beside the
/// decks rather than beside the library.
class DecksScreen extends ConsumerStatefulWidget {
  const DecksScreen({super.key});

  @override
  ConsumerState<DecksScreen> createState() => _DecksScreenState();
}

class _DecksScreenState extends ConsumerState<DecksScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this)
    ..addListener(() {
      // Rebuild so the button in the corner belongs to the tab on screen.
      if (!_tabs.indexIsChanging) setState(() {});
    });

  final _controller = TextEditingController();
  String _query = '';

  /// A search box only earns its space once the shelf is long enough that a
  /// deck can be off screen.
  static const _searchFrom = 4;

  @override
  void dispose() {
    _tabs.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// Decks whose own name or one of their revision names contains the query.
  ///
  /// Revisions count because that is where a deck's variants are named — a
  /// list called "Blue Flare" with a revision called "post-BT25" is what the
  /// user is looking for when they type either.
  List<Deck> _matching(List<Deck> decks) {
    final needle = _query.trim().toLowerCase();
    if (needle.isEmpty) return decks;
    return decks
        .where(
          (deck) =>
              deck.name.toLowerCase().contains(needle) ||
              deck.revisions.any((r) => r.name.toLowerCase().contains(needle)),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final decks = ref.watch(decksProvider);
    final folders = ref.watch(deckFoldersProvider).valueOrNull ?? const [];
    final onDecks = _tabs.index == 0;

    return Scaffold(
      appBar: AppBar(
        title: GameModeTitle(context.l10n.decksTitle),
        actions: [
          if (onDecks)
            IconButton(
              onPressed: () => createAndOpenFolder(context, ref),
              icon: const Icon(Icons.create_new_folder_outlined),
              tooltip: context.l10n.folderNew,
            ),
          IconButton(
            onPressed: () => context.pushOnce(
              onDecks ? '/decks/import' : '/decks/staples/import',
            ),
            icon: const Icon(Icons.file_download_outlined),
            tooltip: onDecks
                ? context.l10n.decksImportDeck
                : context.l10n.decksImportStaples,
          ),
          PopupMenuButton<void Function()>(
            tooltip: context.l10n.backupMenu,
            onSelected: (action) => action(),
            itemBuilder: (context) => [
              PopupMenuItem(
                value: () => exportBackup(context, ref),
                child: ListTile(
                  leading: const Icon(Icons.save_alt),
                  title: Text(context.l10n.backupExport),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: () => restoreBackup(context, ref),
                child: ListTile(
                  leading: const Icon(Icons.settings_backup_restore),
                  title: Text(context.l10n.backupRestore),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: context.l10n.decksTitle),
            Tab(text: context.l10n.decksTabStaples),
          ],
        ),
      ),
      floatingActionButton: onDecks
          ? ((decks.valueOrNull?.isEmpty ?? true) && folders.isEmpty
                ? null
                : FloatingActionButton.extended(
                    onPressed: () => createAndOpenDeck(context, ref),
                    icon: const Icon(Icons.add),
                    label: Text(context.l10n.decksNewDeck),
                  ))
          : FloatingActionButton.extended(
              onPressed: () => createStapleList(context, ref),
              icon: const Icon(Icons.add),
              label: Text(context.l10n.decksNewList),
            ),
      body: TabBarView(
        controller: _tabs,
        children: [_buildDecks(decks, folders), const StaplesTab()],
      ),
    );
  }

  Widget _buildDecks(AsyncValue<List<Deck>> decks, List<DeckFolder> folders) {
    return decks.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => EmptyState(
        icon: Icons.error_outline,
        title: context.l10n.decksLoadError,
        message: '$error',
      ),
      data: (decks) {
        if (decks.isEmpty && folders.isEmpty) {
          return EmptyState(
            icon: Icons.layers_outlined,
            title: context.l10n.decksEmptyTitle,
            message:
                context.l10n.decksEmptyMessage,
            action: FilledButton.icon(
              onPressed: () => createAndOpenDeck(context, ref),
              icon: const Icon(Icons.add, size: 18),
              label: Text(context.l10n.decksCreateFirst),
            ),
          );
        }

        // At rest the shelf shows the folders and the decks in none of them.
        // A search looks through every deck, wherever it is filed.
        final needle = _query.trim().toLowerCase();
        final folderNames = {for (final f in folders) f.id: f.name};
        final visibleFolders = [
          for (final folder in folders)
            if (folder.name.toLowerCase().contains(needle)) folder,
        ];
        final visibleDecks = needle.isEmpty
            ? decks.where((d) => !folderNames.containsKey(d.folderId)).toList()
            : _matching(decks);
        final hasNotice = ref.watch(deckRestrictionImpactsProvider).isNotEmpty;
        final leading = hasNotice ? 1 : 0;
        final firstDeck = leading + visibleFolders.length;
        return Column(
          children: [
            // Kept while there is a query, or deleting a deck could take away
            // the only way to clear it.
            if (decks.length + folders.length >= _searchFrom ||
                _query.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: TextField(
                  onTap: showKeyboard,
                  controller: _controller,
                  onChanged: (value) => setState(() => _query = value),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: context.l10n.decksSearchHint,
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () {
                              _controller.clear();
                              setState(() => _query = '');
                            },
                          ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: visibleFolders.isEmpty && visibleDecks.isEmpty
                  ? EmptyState(
                      icon: Icons.search_off,
                      title: context.l10n.decksNoMatchTitle,
                      message: context.l10n.decksNoMatchMessage(
                        _query.trim(),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      itemCount: firstDeck + visibleDecks.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      // The notice scrolls with the decks rather than sitting
                      // above them: it can run to a dozen lines, and pinned it
                      // would leave a small phone no room for the list.
                      itemBuilder: (context, index) {
                        if (index < leading) {
                          return const RestrictionChangesBanner();
                        }
                        if (index < firstDeck) {
                          return FolderTile(
                            folder: visibleFolders[index - leading],
                          );
                        }
                        final deck = visibleDecks[index - firstDeck];
                        return DeckTile(
                          deck: deck,
                          folderName: folderNames[deck.folderId],
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
