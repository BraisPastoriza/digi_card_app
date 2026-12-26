import 'package:dio/dio.dart';

import '../../core/app_info.dart';

/// Read-only client for the digimoncard.io public API.
///
/// This is the app's *secondary* card source. It exists for one job: the
/// sets the primary API has not published yet (see `PreviewRelease`). Every
/// other card in the app comes from the primary source.
///
/// Their documented rate limit is 15 requests per 10 seconds per IP, with a
/// block of up to an hour for repeat offenders. A full sync makes a request
/// per preview set, a few per series looking for the next set and a few more
/// for new promos — easily fifteen or twenty. Sent one at a time but back to
/// back, they arrive faster than fifteen per ten seconds on a good
/// connection, and the hour-long block that followed emptied every preview
/// set for that hour. So requests are spaced by [minInterval], and a block,
/// once announced, is respected instead of retried into (see [_blockedUntil]).
class DigimonCardIoApi {
  DigimonCardIoApi({
    Dio? dio,
    this.minInterval = const Duration(milliseconds: 750),
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: baseUrl,
               connectTimeout: const Duration(seconds: 20),
               receiveTimeout: const Duration(seconds: 40),
               headers: {'User-Agent': userAgent},
               // A pack with no cards answers 400 with an `error` object rather
               // than an empty list, and that is a normal answer here, not a
               // failure worth throwing over.
               validateStatus: _isReadable,
             ),
           );

  static const baseUrl = 'https://digimoncard.io/api-public';

  /// Both APIs ask callers to identify themselves; the primary one says it may
  /// eventually require it. The header names the app, its version and its
  /// repository, so an operator can see what this traffic is. See [AppInfo].
  static String get userAgent => AppInfo.userAgent;

  final Dio _dio;

  /// Gap kept between the starts of two requests: 750 ms is at most 13.3 per
  /// ten seconds, under their 15 with room for clock jitter.
  final Duration minInterval;

  DateTime? _lastRequestAt;

  /// Set when the API answers with a long `retry_after`: until then every
  /// search answers empty at once, without touching the network. Asking
  /// during a block is what turns it from a slap on the wrist into an hour.
  DateTime? _blockedUntil;

  /// A `retry_after` at least this long is a block, not a burst to wait out.
  static const _blockThreshold = Duration(seconds: 30);

  static bool _isReadable(int? status) =>
      status != null && status >= 200 && status < 500;

  /// How long to wait after being told to slow down, per attempt.
  ///
  /// Their window is 10 seconds, so one wait clears an accidental burst; the
  /// second is there for the case where somebody else on the same IP is the
  /// one being throttled. After that the caller gets an empty list and the
  /// preview set simply keeps the data it already had.
  static const _backoff = [Duration(seconds: 4), Duration(seconds: 11)];

  /// Every card row the API lists for a pack, e.g. `BT-26`.
  ///
  /// Returns an empty list when the pack is unknown or the API answers with
  /// its error object: a preview set that has not been revealed yet is an
  /// expected outcome, not an error.
  /// Backs off and retries when the API says it is being called too often,
  /// rather than treating a 429 as "this pack is empty" and moving on.
  Future<List<Map<String, dynamic>>> cardsInPack(String pack) =>
      _search({'pack': pack});

  /// Every card row whose number contains [number], e.g. `P-25` for `P-250`
  /// to `P-259`. Promos come out one by one rather than as a pack, so this is
  /// how a new one is asked for.
  Future<List<Map<String, dynamic>>> cardsNumbered(String number) =>
      _search({'card': number});

  Future<List<Map<String, dynamic>>> _search(Map<String, String> query) async {
    for (var attempt = 0; ; attempt++) {
      final blockedUntil = _blockedUntil;
      if (blockedUntil != null && DateTime.now().isBefore(blockedUntil)) {
        return const [];
      }
      await _waitForTurn();
      final response = await _dio.get<dynamic>(
        '/search',
        queryParameters: {...query, 'series': 'Digimon Card Game'},
      );
      if (response.statusCode == 429) {
        final retryAfter = _retryAfter(response);
        if (retryAfter != null && retryAfter >= _blockThreshold) {
          _blockedUntil = DateTime.now().add(retryAfter);
          return const [];
        }
        if (attempt < _backoff.length) {
          await Future<void>.delayed(_backoff[attempt]);
          continue;
        }
      }
      final data = response.data;
      if (data is! List) return const [];
      return data.whereType<Map<String, dynamic>>().toList();
    }
  }

  Future<void> _waitForTurn() async {
    final last = _lastRequestAt;
    if (last != null) {
      final wait = minInterval - DateTime.now().difference(last);
      if (wait > Duration.zero) await Future<void>.delayed(wait);
    }
    _lastRequestAt = DateTime.now();
  }

  /// The wait a 429 asks for, from its body (`retry_after`, in seconds) or
  /// the standard header, whichever is there.
  static Duration? _retryAfter(Response<dynamic> response) {
    final data = response.data;
    final fromBody = data is Map ? data['retry_after'] : null;
    final seconds = fromBody is num
        ? fromBody.toInt()
        : int.tryParse(response.headers.value('retry-after') ?? '');
    return seconds == null ? null : Duration(seconds: seconds);
  }
}
