import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:digi_card_app/data/api/heroi_api.dart';
import 'package:flutter_test/flutter_test.dart';

/// Serves [files] by full URL as text/plain, the way a static host may label
/// a JSON file, and remembers what was asked for.
class _StaticHost implements HttpClientAdapter {
  _StaticHost(this.files);

  final Map<String, String> files;
  final requested = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    requested.add(url);
    final body = files[url];
    return ResponseBody.fromString(
      body ?? 'not found',
      body == null ? 404 : 200,
      headers: {
        Headers.contentTypeHeader: ['text/plain; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const base = 'https://example.github.io/digicard-data';

  test('a base URL with a path keeps it', () {
    expect(HeroiApi.directoryUrl(base), '$base/');
    expect(HeroiApi.directoryUrl('$base/'), '$base/');
  });

  test('reads the static files under the base, whatever their type', () async {
    final host = _StaticHost({
      '$base/bulk-data.json': '''
        {"data": [{"type": "bulk-data", "id": "abc",
          "attributes": {"name": "English Cards", "size": 10,
                         "updated-at": "2026-12-26T00:00:00Z"},
          "links": {"download": "$base/bulk-data/en-2026-12-26-000000.json"}}]}''',
      '$base/releases/en.json': '''
        {"data": {"relationships": {"releases": {"data": [
          {"type": "release", "id": "/releases/en/bt-26"}]}}}}''',
      '$base/releases/en/bt-26.json': '''
        {"data": {"attributes": {"name": "TIMELESS BONDS [BT-26]"},
          "relationships": {"cards": {"data": [
            {"type": "card", "id": "/cards/en/BT26-001"}]}}}}''',
    });
    final api = HeroiApi(
      dio: Dio(
        BaseOptions(
          baseUrl: HeroiApi.directoryUrl(base),
          responseType: ResponseType.plain,
        ),
      )..httpClientAdapter = host,
    );

    final bulk = await api.latestEnglishBulk();
    expect(bulk?.id, 'abc');
    expect(await api.releaseIds(), ['bt-26']);
    final release = await api.release('bt-26');
    expect(release.name, 'TIMELESS BONDS [BT-26]');
    expect(release.cardIds, ['BT26-001']);
    expect(host.requested, [
      '$base/bulk-data.json',
      '$base/releases/en.json',
      '$base/releases/en/bt-26.json',
    ]);
  });

  test('a game folder is read under the base', () async {
    final host = _StaticHost({
      '$base/alysion/bulk-data.json': '{"data": []}',
      '$base/alysion/releases/en.json':
          '{"data": {"relationships": {"releases": {"data": []}}}}',
    });
    final api = HeroiApi(
      root: 'alysion/',
      dio: Dio(BaseOptions(baseUrl: HeroiApi.directoryUrl(base)))
        ..httpClientAdapter = host,
    );

    expect(await api.latestEnglishBulk(), isNull);
    expect(await api.releaseIds(), isEmpty);
    expect(host.requested, [
      '$base/alysion/bulk-data.json',
      '$base/alysion/releases/en.json',
    ]);
  });
}
