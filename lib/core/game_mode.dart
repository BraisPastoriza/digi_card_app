import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which game the app is showing: the tabletop Digimon Card Game, or Digimon
/// Alysion.
///
/// They are two instances of the app side by side rather than one library
/// with a filter: each has its own database file, so its own expansions,
/// cards, restrictions, decks and staple lists, and its own card data to sync
/// from. Switching closes one database and opens the other; everything that
/// reads cards or decks hangs off the database provider and is rebuilt with
/// it.
/// A deck can never be built against the wrong game's cards because the other
/// game's cards are not there.
enum GameMode {
  /// The tabletop game. Keeps the database file and the preference keys the
  /// app used before there was a second game, so an upgrade finds everything
  /// where it was.
  classic(databaseName: 'digicard', dataPath: '', storageSuffix: ''),

  /// Digimon Alysion: a smaller card pool with its own decks (`BD`, `SD`,
  /// `ED` numbers) and its own restrictions.
  alysion(
    databaseName: 'digicard_alysion',
    dataPath: 'alysion/',
    storageSuffix: '_alysion',
  );

  const GameMode({
    required this.databaseName,
    required this.dataPath,
    required this.storageSuffix,
  });

  /// The SQLite file this game's cards and decks live in.
  final String databaseName;

  /// Where this game's card data sits under the card data's base URL.
  final String dataPath;

  /// Appended to the preference keys that describe this game's data (when its
  /// previews were last checked, which dump was last offered), so one game's
  /// state never answers for the other's.
  final String storageSuffix;

  /// Preview sets come from digimoncard.io's tabletop cards; Alysion's pool
  /// is fixed and published in full, so it has none.
  bool get hasPreviews => this == classic;

  /// The starter staple lists are tabletop cards; Alysion starts with none.
  bool get seedsDefaultStaples => this == classic;

  /// The preference key [base] means for this game.
  String storageKey(String base) => '$base$storageSuffix';

  static const storageKeyName = 'game_mode';

  static GameMode fromStorage(String? value) =>
      GameMode.values.where((mode) => mode.name == value).firstOrNull ??
      GameMode.classic;
}

/// The game being shown. Changing it switches every screen over to the other
/// game's database.
class GameModeNotifier extends Notifier<GameMode> {
  @override
  GameMode build() => ref.read(storedGameModeProvider);

  /// Switches game, keeping the choice for next launch.
  Future<void> select(GameMode mode) async {
    if (mode == state) return;
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(GameMode.storageKeyName, mode.name);
  }
}

final gameModeProvider = NotifierProvider<GameModeNotifier, GameMode>(
  GameModeNotifier.new,
);

/// The game as it was on disk when the app started, read in `main` before
/// the first frame so the app opens on the right database. Anywhere it is not
/// overridden — tests, mostly — it is the tabletop game.
final storedGameModeProvider = Provider<GameMode>((ref) => GameMode.classic);
