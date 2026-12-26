import 'package:digi_card_app/core/game_mode.dart';
import 'package:digi_card_app/core/providers.dart';
import 'package:digi_card_app/data/db/app_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the tabletop game keeps the database and keys from before', () {
    // An upgrade has to find the decks and the offered dump where they were.
    expect(GameMode.classic.databaseName, 'digicard');
    expect(GameMode.classic.dataPath, '');
    expect(GameMode.classic.storageKey('latest_bulk_id'), 'latest_bulk_id');
  });

  test('Alysion keeps everything apart', () {
    expect(GameMode.alysion.databaseName, isNot(GameMode.classic.databaseName));
    expect(GameMode.alysion.dataPath, 'alysion/');
    expect(
      GameMode.alysion.storageKey('latest_bulk_id'),
      'latest_bulk_id_alysion',
    );
    expect(GameMode.alysion.hasPreviews, isFalse);
  });

  test('an unknown or missing stored game is the tabletop one', () {
    expect(GameMode.fromStorage(null), GameMode.classic);
    expect(GameMode.fromStorage('chess'), GameMode.classic);
    expect(GameMode.fromStorage('alysion'), GameMode.alysion);
  });

  test('switching game sends the library back through the sync screen, '
      'and the choice is kept', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(libraryReadyProvider.notifier).markReady();
    expect(container.read(libraryReadyProvider), isTrue);

    await container.read(gameModeProvider.notifier).select(GameMode.alysion);

    expect(container.read(gameModeProvider), GameMode.alysion);
    expect(container.read(libraryReadyProvider), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(GameMode.storageKeyName), 'alysion');
  });

  test('the game stored at launch is the one opened', () {
    final container = ProviderContainer(
      overrides: [storedGameModeProvider.overrideWithValue(GameMode.alysion)],
    );
    addTearDown(container.dispose);
    expect(container.read(gameModeProvider), GameMode.alysion);
    expect(container.read(heroiApiProvider).root, 'alysion/');
  });

  test('only the tabletop game starts with the starter staple lists', () async {
    expect(GameMode.classic.seedsDefaultStaples, isTrue);
    expect(GameMode.alysion.seedsDefaultStaples, isFalse);

    final alysion = AppDatabase.forTesting(
      NativeDatabase.memory(),
      seedDefaultStaples: false,
    );
    addTearDown(alysion.close);
    expect(await alysion.select(alysion.stapleLists).get(), isEmpty);

    final tabletop = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(tabletop.close);
    expect(await tabletop.select(tabletop.stapleLists).get(), isNotEmpty);
  });
}
