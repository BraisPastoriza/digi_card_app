import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:digi_card_app/data/api/digimoncard_io_api.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers with [status] and [body], counting the requests that reach it.
class _CountingAdapter implements HttpClientAdapter {
  _CountingAdapter(this.status, this.body);

  final int status;
  final Object body;
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('a long block is respected instead of retried into', () async {
    final adapter = _CountingAdapter(429, {
      'error': 'Too many requests',
      'retry_after': 3600,
    });
    final api = DigimonCardIoApi(
      // The real client reads 4xx answers rather than throwing on them.
      dio: Dio(BaseOptions(validateStatus: (_) => true))
        ..httpClientAdapter = adapter,
      minInterval: Duration.zero,
    );

    expect(await api.cardsInPack('BT-26'), isEmpty);
    expect(await api.cardsInPack('BT-27'), isEmpty);
    expect(await api.cardsNumbered('P-25'), isEmpty);
    expect(adapter.requests, 1, reason: 'only the request that was refused');
  });

  test('requests are spaced by the minimum interval', () async {
    final adapter = _CountingAdapter(200, <Object>[]);
    final api = DigimonCardIoApi(
      dio: Dio()..httpClientAdapter = adapter,
      minInterval: const Duration(milliseconds: 100),
    );

    final watch = Stopwatch()..start();
    for (var i = 0; i < 4; i++) {
      await api.cardsInPack('BT-$i');
    }
    expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(300));
    expect(adapter.requests, 4);
  });
}
