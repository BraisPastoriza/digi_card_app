import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:digi_card_app/data/api/digimoncard_io_api.dart';
import 'package:digi_card_app/data/api/heroi_api.dart';
import 'package:digi_card_app/data/db/app_database.dart';
import 'package:digi_card_app/data/sync/card_sync_service.dart';
import 'package:digi_card_app/domain/models/card_release.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers each request with the JSON [routes] gives for it.
class _RoutedAdapter implements HttpClientAdapter {
  _RoutedAdapter(this.routes);

  final Object Function(RequestOptions options) routes;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode(routes(options)),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _card(String number, String name) => {
  'data': {
    'type': 'card',
    'id': '/cards/en/$number',
    'attributes': {
      'number': number,
      'name': name,
      'category': 'digimon',
      'color': ['red'],
      'parallel-id': 0,
      'level': 3,
      'play-cost': 3,
      'dp': 4000,
      'image': 'https://images.heroi.cc/cards/en/$number.webp',
    },
  },
};

Map<String, dynamic> _release(String id, String name, List<String> numbers) => {
  'data': {
    'type': 'release',
    'id': '/releases/en/$id',
    'attributes': {'name': name, 'genre': 'Booster Pack'},
    'relationships': {
      'cards': {
        'data': [
          for (final number in numbers)
            {'type': 'card', 'id': '/cards/en/$number'},
        ],
      },
    },
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late AppDatabase db;
  late CardSyncService service;
  late Dio primaryDio;

  /// What the secondary source answers for packs other than EX-13.
  late Map<String, List<Object>> otherPacks;

  /// What the secondary source answers for a search by card number.
  late Map<String, List<Object>> numbered;

  // BT-26 is on the preview list, but the primary API now publishes it. EX-13
  // is on the list too and still is not published, so it stays a preview.
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('preview_retirement');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tmp.path,
        );

    otherPacks = {};
    numbered = {};
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.customStatement('PRAGMA foreign_keys = ON');

    final primary = primaryDio = Dio(BaseOptions(baseUrl: 'https://data.test/'))
      ..httpClientAdapter = _RoutedAdapter(
        (options) => switch (options.uri.path) {
          '/bulk-data.json' => {
            'data': [
              {
                'type': 'bulk-data',
                'id': 'dump',
                'attributes': {
                  'name': 'English Cards',
                  'size': 1,
                  'updated-at': '2026-10-16',
                },
                'links': {
                  'download': 'https://assets.heroi.cc/bulk-data/en-1.json',
                },
              },
            ],
          },
          '/releases/en.json' => {
            'data': {
              'relationships': {
                'releases': {
                  'data': [
                    {'type': 'release', 'id': '/releases/en/bt-25'},
                    {'type': 'release', 'id': '/releases/en/bt-26'},
                  ],
                },
              },
            },
          },
          '/releases/en/bt-25.json' => _release(
            'bt-25',
            'DUAL REVOLUTION [BT-25]',
            ['BT25-001'],
          ),
          '/releases/en/bt-26.json' => _release(
            'bt-26',
            'TIMELESS BONDS [BT-26]',
            ['BT26-001'],
          ),
          '/bulk-data/en-1.json' => [
            _card('BT25-001', 'Agumon'),
            _card('BT26-001', 'Gabumon'),
            _card('P-247', 'Patamon'),
          ],
          final path => throw StateError('unexpected request: $path'),
        },
      );

    final secondary = Dio()
      ..httpClientAdapter = _RoutedAdapter(
        (options) => switch (options.uri.queryParameters) {
          {'card': final number} => numbered[number] ?? <Object>[],
          {'pack': 'EX-13'} => [
            {
              'id': 'EX13-001',
              'name': 'Gigimon',
              'type': 'Digi-Egg',
              'color': 'Red',
              'level': '2',
            },
          ],
          final query => otherPacks[query['pack']] ?? <Object>[],
        },
      );

    service = CardSyncService(
      db,
      HeroiApi(dio: primary),
      DigimonCardIoApi(dio: secondary, minInterval: Duration.zero),
    );
  });

  tearDown(() async {
    await db.close();
    await tmp.delete(recursive: true);
  });

  Future<Map<String, Map<String, Object?>>> releases() async => {
    for (final row
        in await db
            .customSelect('SELECT id, data_source, sort_index FROM releases')
            .get())
      row.read<String>('id'): row.data,
  };

  test(
    'a preview set the primary API publishes stops being a preview',
    () async {
      expect(previewReleases.map((p) => p.id), containsAll(['bt-26', 'ex-13']));

      await service.sync(force: true).drain<void>();
      final stored = await releases();

      expect(stored['bt-26']?['data_source'], isNull);
      // It takes its place in the API's ordering instead of sorting past it.
      expect(stored['bt-26']?['sort_index'], 1);
    },
  );

  test('a preview set the primary API lacks is still a preview', () async {
    await service.sync(force: true).drain<void>();
    final stored = await releases();

    expect(stored['ex-13']?['data_source'], secondarySourceName);
  });

  test(
    'a set found after the newest known one is stored as a preview',
    () async {
      otherPacks['EX-14'] = [
        {
          'id': 'EX14-054',
          'name': 'Barbamon',
          'type': 'Digimon',
          'color': 'Purple',
          'level': 6,
          'set_name': ['EX-14: EXTRA BOOSTER MALEVOLENT VII'],
        },
      ];

      await service.sync(force: true).drain<void>();
      final stored = await releases();

      expect(stored['ex-14']?['data_source'], secondarySourceName);
      expect(await db.cardDao.cardById('EX14-054'), isNotNull);
    },
  );

  test(
    'promos past the newest published one are stored as a preview',
    () async {
      Map<String, Object> promo(String number, String name) => {
        'id': number,
        'name': name,
        'type': 'Digimon',
        'color': 'Blue',
        'level': 3,
      };
      numbered['P-24'] = [promo('P-247', 'Patamon'), promo('P-248', 'Gomamon')];

      await service.sync(force: true).drain<void>();
      final stored = await releases();

      expect(stored[newPromosReleaseId]?['data_source'], secondarySourceName);
      final links = await (db.select(
        db.cardReleaseLinks,
      )..where((l) => l.releaseId.equals(newPromosReleaseId))).get();
      expect(links.map((l) => l.cardId), ['P-248']);
      expect(
        (await db.cardDao.cardById('P-247'))!.imageUrl,
        'https://images.heroi.cc/cards/en/P-247.webp',
        reason: 'the published promo keeps the primary source data',
      );
    },
  );

  test(
    'a card shared by two preview sets is stored once and linked to both',
    () async {
      // Starter decks ST-25 and ST-26 both carry the ED01- cards, and the
      // secondary source lists them under each deck. Storing the card once
      // per deck broke the very first sync of a fresh install.
      Map<String, Object> row(String id, String name, String deck) => {
        'id': id,
        'name': name,
        'type': 'Option',
        'color': 'Red',
        'set_name': [deck],
      };
      otherPacks['EX-14'] = [
        row('EX14-001', 'Gigimon', 'EX-14: EXTRA BOOSTER MALEVOLENT VII'),
        row('ED01-09', 'Bond of Rubies', 'EX-14: EXTRA BOOSTER MALEVOLENT VII'),
      ];
      otherPacks['EX-15'] = [
        row('EX15-001', 'Agumon', 'EX-15: EXTRA BOOSTER NEXT XV'),
        row('ED01-09', 'Bond of Rubies', 'EX-15: EXTRA BOOSTER NEXT XV'),
      ];

      final progress = await service.sync(force: true).toList();
      expect(progress.last.stage, SyncStage.complete);

      final links = await (db.select(
        db.cardReleaseLinks,
      )..where((l) => l.cardId.equals('ED01-09'))).get();
      expect(links.map((l) => l.releaseId), containsAll(['ex-14', 'ex-15']));
    },
  );

  test('no new promo means no new promos release', () async {
    await service.sync(force: true).drain<void>();

    expect((await releases())[newPromosReleaseId], isNull);
  });

  test('a game without previews never asks the secondary source', () async {
    var asked = 0;
    final quiet = CardSyncService(
      db,
      HeroiApi(dio: primaryDio),
      DigimonCardIoApi(
        dio: Dio()
          ..httpClientAdapter = _RoutedAdapter((options) {
            asked++;
            return <Object>[];
          }),
        minInterval: Duration.zero,
      ),
      previewsEnabled: false,
    );

    final progress = await quiet.sync(force: true).toList();

    expect(progress.last.stage, SyncStage.complete);
    expect(asked, 0);
    final stored = await releases();
    expect(stored['ex-13'], isNull);
    // Nothing to gather, so no empty aggregate groups either.
    expect(stored[allPromosReleaseId], isNull);
    expect(stored[allLimitedReleaseId], isNull);
    expect(await quiet.refreshPreviews(), isEmpty);
    expect(asked, 0);
  });
}
