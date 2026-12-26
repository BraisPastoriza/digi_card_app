import 'package:digi_card_app/core/router/navigation.dart';
import 'package:digi_card_app/core/theme/app_theme.dart';
import 'package:digi_card_app/l10n/l10n.dart';
import 'package:digi_card_app/shared/widgets/app_shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// The app's shape where it matters: a set's card list pushed inside the
/// library branch, and the card itself pushed at the root, over the shell.
GoRouter _buildRouter() => GoRouter(
  initialLocation: '/library',
  routes: [
    GoRoute(
      path: '/card/:number',
      builder: (_, state) =>
          Scaffold(body: Text('card ${state.pathParameters['number']}')),
    ),
    StatefulShellRoute.indexedStack(
      builder: (_, _, shell) => AppShell(shell: shell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/library',
              builder: (_, _) => const Scaffold(body: Text('library')),
              routes: [
                GoRoute(
                  path: 'release/:id',
                  builder: (_, state) => Scaffold(
                    body: Text('release ${state.pathParameters['id']}'),
                  ),
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/decks',
              builder: (_, _) => const Scaffold(body: Text('deck list')),
              routes: [
                GoRoute(
                  path: ':deckId',
                  builder: (_, state) => Scaffold(
                    body: Text('deck ${state.pathParameters['deckId']}'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
  ],
);

/// Sends one Android predictive back gesture, start to commit, the way the
/// engine does when the app opts in (Android 16 does it for every app that
/// targets SDK 36).
Future<void> _predictiveBack(WidgetTester tester) async {
  Future<void> send(String method, [Object? arguments]) =>
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.backGesture.name,
        SystemChannels.backGesture.codec.encodeMethodCall(
          MethodCall(method, arguments),
        ),
        (_) {},
      );

  Map<String, Object?> event(double progress) => {
    'touchOffset': [5.0, 300.0],
    'progress': progress,
    'swipeEdge': 0,
  };

  await send('startBackGesture', event(0));
  await tester.pump();
  await send('updateBackGestureProgress', event(0.6));
  await tester.pump();
  await send('commitBackGesture');
  await tester.pumpAndSettle();
}

void main() {
  setUp(resetPushGuard);

  Future<GoRouter> pumpApp(WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final router = _buildRouter();
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('the gesture leaves a card for the set it was opened from', (
    tester,
  ) async {
    final router = await pumpApp(tester);
    router.push('/library/release/bt-25');
    await tester.pumpAndSettle();
    router.push('/card/BT25-011');
    await tester.pumpAndSettle();
    expect(find.text('card BT25-011'), findsOneWidget);

    await _predictiveBack(tester);

    expect(find.text('release bt-25'), findsOneWidget);
    expect(find.text('card BT25-011'), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('the gesture leaves the deck open in the other tab alone', (
    tester,
  ) async {
    final router = await pumpApp(tester);
    router.go('/decks');
    await tester.pumpAndSettle();
    router.push('/decks/7');
    await tester.pumpAndSettle();
    router.go('/library');
    await tester.pumpAndSettle();
    router.push('/library/release/bt-25');
    await tester.pumpAndSettle();

    await _predictiveBack(tester);
    expect(find.text('library'), findsOneWidget);

    // Back to the tab the way its button does, which restores where it was.
    tester
        .widget<StatefulNavigationShell>(find.byType(StatefulNavigationShell))
        .goBranch(1);
    await tester.pumpAndSettle();
    expect(find.text('deck 7'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });
}
