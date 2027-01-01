import 'package:digi_card_app/core/providers.dart';
import 'package:digi_card_app/core/router/navigation.dart';
import 'package:digi_card_app/data/db/app_database.dart';
import 'package:digi_card_app/features/deckbuilder/decks_screen.dart';
import 'package:digi_card_app/features/deckbuilder/folder_screen.dart';
import 'package:digi_card_app/l10n/l10n.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    resetPushGuard();
    db = AppDatabase.forTesting(
      NativeDatabase.memory(),
      seedDefaultStaples: false,
    );
  });
  tearDown(() => db.close());

  Future<void> pumpShelf(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: GoRouter(
            initialLocation: '/decks',
            routes: [
              GoRoute(
                path: '/decks',
                builder: (_, _) => const DecksScreen(),
                routes: [
                  GoRoute(
                    path: 'folders/:id',
                    builder: (_, state) => FolderScreen(
                      folderId: int.parse(state.pathParameters['id']!),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  }

  testWidgets('a new folder opens, takes decks in, and the shelf shows it', (
    tester,
  ) async {
    await db.deckDao.createDeck(name: 'Red');
    await db.deckDao.createDeck(name: 'Blue');
    await pumpShelf(tester);

    await tester.tap(find.byTooltip('New folder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Tournament');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(find.text('This folder is empty'), findsOneWidget);
    await tester.tap(find.text('Add decks'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Red'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add 1 deck'));
    await tester.pumpAndSettle();
    expect(find.text('Red'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('Tournament'), findsOneWidget);
    expect(find.text('1 deck'), findsOneWidget);
    expect(find.text('Blue'), findsOneWidget);
    expect(find.text('Red'), findsNothing);

    await close(tester);
  });

  testWidgets('a search finds decks inside folders and says which', (
    tester,
  ) async {
    final folderId = await db.deckDao.createFolder('Tournament');
    await db.deckDao.createDeck(name: 'Red', folderId: folderId);
    for (final name in ['Blue', 'Green', 'Black']) {
      await db.deckDao.createDeck(name: name);
    }
    await pumpShelf(tester);
    expect(find.text('Red'), findsNothing);

    await tester.enterText(find.byType(TextField), 'red');
    await tester.pumpAndSettle();

    expect(find.text('Red'), findsOneWidget);
    expect(find.text('Tournament'), findsOneWidget);
    expect(find.text('Blue'), findsNothing);

    await close(tester);
  });

  testWidgets('a long press moves a deck into a folder', (tester) async {
    final folderId = await db.deckDao.createFolder('Tournament');
    final deckId = await db.deckDao.createDeck(name: 'Red');
    await pumpShelf(tester);

    await tester.longPress(find.text('Red'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Tournament'));
    await tester.pumpAndSettle();

    expect((await db.deckDao.watchDeck(deckId).first)!.folderId, folderId);
    expect(find.text('Red'), findsNothing);

    await close(tester);
  });
}
