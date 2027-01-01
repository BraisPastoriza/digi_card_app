import 'dart:io';

import 'package:digi_card_app/data/backup/backup_service.dart';
import 'package:digi_card_app/data/db/app_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

Future<AppDatabase> _database() async {
  final db = AppDatabase.forTesting(
    NativeDatabase.memory(),
    seedDefaultStaples: false,
  );
  addTearDown(db.close);
  for (final number in ['BT1-001', 'BT1-002']) {
    await db
        .into(db.cards)
        .insert(
          CardsCompanion.insert(
            id: number,
            number: number,
            name: number,
            category: 'digimon',
            imageUrl: 'https://example.test/$number.webp',
          ),
        );
  }
  return db;
}

void main() {
  test('deleting a folder keeps its decks and tells the shelf', () async {
    final db = await _database();
    final folderId = await db.deckDao.createFolder('Tournament');
    await db.deckDao.createDeck(name: 'Red', folderId: folderId);

    final seen = expectLater(
      db.deckDao.watchDecks().map((decks) => decks.single.folderId),
      emitsInOrder([folderId, null]),
    );
    await db.deckDao.watchDecks().first;
    await db.deckDao.deleteFolder(folderId);

    await seen;
    expect(await db.deckDao.watchFolders().first, isEmpty);
  });

  test('moving a deck does not count as editing it', () async {
    final db = await _database();
    final folderId = await db.deckDao.createFolder('Tournament');
    final deckId = await db.deckDao.createDeck(name: 'Red');
    final before = (await db.deckDao.watchDeck(deckId).first)!;

    await db.deckDao.moveDecks([deckId], folderId);

    final after = (await db.deckDao.watchDeck(deckId).first)!;
    expect(after.folderId, folderId);
    expect(after.updatedAt, before.updatedAt);
  });

  test('a folder offers each card of its own decks once', () async {
    final db = await _database();
    final folderId = await db.deckDao.createFolder('Tournament');
    for (final inFolder in [
      {'BT1-001': 4},
      {'BT1-001': 2},
    ]) {
      final id = await db.deckDao.createDeckFromList(
        revisionName: 'v1',
        quantities: inFolder,
      );
      await db.deckDao.moveDecks([id], folderId);
    }
    await db.deckDao.createDeckFromList(
      revisionName: 'v1',
      quantities: {'BT1-002': 4},
    );

    final entries = await db.deckDao.watchFolderEntries(folderId).first;
    expect(entries.map((e) => e.cardNumber), ['BT1-001']);
  });

  test('a backup brings folders back, and only once', () async {
    final phone = await _database();
    final folderId = await phone.deckDao.createFolder('Tournament');
    await phone.deckDao.createFolder('Empty');
    await phone.deckDao.setFolderThumbnail(folderId, 'BT1-001');
    await phone.deckDao.createDeck(name: 'Red', folderId: folderId);
    await phone.deckDao.createDeck(name: 'Loose');
    final backup = BackupService.parse(
      await BackupService(phone).exportBytes(),
    );

    final tablet = await _database();
    await BackupService(tablet).restore(backup);
    await BackupService(tablet).restore(backup);

    final folders = await tablet.deckDao.watchFolders().first;
    expect(folders.map((f) => f.name), ['Empty', 'Tournament']);
    expect(folders.last.thumbnailCardNumber, 'BT1-001');
    final decks = await tablet.deckDao.watchDecks().first;
    expect(
      {for (final deck in decks) deck.name: deck.folderId},
      {'Red': folders.last.id, 'Loose': null},
    );
  });

  test('an upgrade from before folders keeps the decks', () async {
    final dir = await Directory.systemTemp.createTemp('digicard_folders');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/app.sqlite');

    // Version 13 as it was: no folders table and no column pointing at it.
    final old = AppDatabase.forTesting(NativeDatabase(file));
    await old.deckDao.createDeck(name: 'Red');
    await old.customStatement('PRAGMA foreign_keys = OFF');
    await old.customStatement('ALTER TABLE decks DROP COLUMN folder_id');
    await old.customStatement('DROP TABLE deck_folders');
    await old.customStatement('PRAGMA user_version = 13');
    await old.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    final deck = (await db.deckDao.watchDecks().first).single;
    expect(deck.name, 'Red');
    expect(deck.folderId, isNull);
    final folderId = await db.deckDao.createFolder('Tournament');
    await db.deckDao.moveDecks([deck.id], folderId);
    expect((await db.deckDao.watchDecks().first).single.folderId, folderId);
    await db.close();
  });
}
