import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/game_mode.dart';
import '../../l10n/l10n.dart';

/// The game's own name, untranslated: it is what is printed on the box.
String gameName(GameMode mode) => switch (mode) {
  GameMode.classic => 'Digimon Card Game',
  GameMode.alysion => 'Digimon Alysion',
};

/// A screen title with the game being shown underneath it, which opens the
/// game picker when tapped.
///
/// It sits in the title of both tabs rather than in a settings page: which
/// game is open decides every card and deck on screen, so it has to be in
/// sight wherever a deck can be edited, and switching should be one tap from
/// where the user noticed they are in the wrong one.
class GameModeTitle extends ConsumerWidget {
  const GameModeTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(gameModeProvider);
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: context.l10n.gameSwitchTooltip,
      child: InkWell(
        onTap: () => showGameModeSheet(context),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    gameName(mode),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: scheme.primary,
                    ),
                  ),
                  Icon(Icons.arrow_drop_down, size: 18, color: scheme.primary),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lets the user switch between the two games.
Future<void> showGameModeSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    // Above the tab bar rather than behind it.
    useRootNavigator: true,
    builder: (context) => const _GameModeSheet(),
  );
}

class _GameModeSheet extends ConsumerWidget {
  const _GameModeSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final selected = ref.watch(gameModeProvider);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 12),
        child: RadioGroup<GameMode>(
          groupValue: selected,
          onChanged: (mode) {
            if (mode != null) ref.read(gameModeProvider.notifier).select(mode);
            Navigator.of(context).pop();
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                child: Text(
                  context.l10n.gameSwitchTitle,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(
                  context.l10n.gameSwitchSubtitle,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const Divider(height: 1),
              RadioListTile<GameMode>(
                value: GameMode.classic,
                title: Text(gameName(GameMode.classic)),
                subtitle: Text(context.l10n.gameClassicDetail),
              ),
              RadioListTile<GameMode>(
                value: GameMode.alysion,
                title: Text(gameName(GameMode.alysion)),
                subtitle: Text(context.l10n.gameAlysionDetail),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
