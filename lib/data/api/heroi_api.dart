import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/app_info.dart';

/// One of the pre-built card dumps offered by `/bulk-data`.
class BulkDataFile {
  const BulkDataFile({
    required this.id,
    required this.name,
    required this.downloadUrl,
    required this.updatedAt,
    required this.sizeInBytes,
  });

  final String id;
  final String name;
  final String downloadUrl;

  /// Date the dump was generated, used to decide whether a re-sync is needed.
  final String updatedAt;

  final int sizeInBytes;
}

/// A release as returned by `/releases/:language/:id`, together with the cards
/// it contains.
class ReleaseDetail {
  const ReleaseDetail({
    required this.id,
    required this.name,
    required this.cardIds,
    this.genre,
    this.date,
    this.imageUrl,
    this.thumbnailUrl,
    this.productUri,
    this.cardlistUri,
  });

  final String id;
  final String name;

  /// Card ids in the release, e.g. `ST1-07`, in printed order.
  final List<String> cardIds;

  final String? genre;
  final String? date;
  final String? imageUrl;
  final String? thumbnailUrl;
  final String? productUri;
  final String? cardlistUri;
}

/// Read-only client for the app's card data: a static copy of the Heroicc
/// Digimon Card Game API, kept up to date by this project.
///
/// Heroicc's own dump stopped updating, and every set released since came
/// through the secondary source as a preview, without alternate arts, rulings
/// or restrictions. The copy is built from the same database Heroicc's API is
/// built from, with the newer sets added, and published as plain files in the
/// API's own shapes: `bulk-data.json` for `/bulk-data`, `releases/en.json`
/// for `/releases/en` and `releases/en/<id>.json` for each release. Card data
/// is CC BY-NC-SA 4.0, credited on the attribution screen.
///
/// Every request still carries a User-Agent naming the app, its version and
/// its repository. See [AppInfo].
class HeroiApi {
  /// [root] is the game's folder under the base URL (see `GameMode`): empty
  /// for the tabletop game, `alysion/` for Alysion.
  HeroiApi({Dio? dio, this.root = ''})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: directoryUrl(baseUrl),
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 60),
              headers: {'User-Agent': userAgent},
              // Static hosts label the files however they like; the JSON is
              // decoded here rather than trusting the Content-Type.
              responseType: ResponseType.plain,
            ),
          );

  /// Where the card data is published. Overridable at build time, e.g.
  /// `--dart-define=CARD_DATA_URL=http://localhost:8000`, to try the app
  /// against a local build of the data before it is published.
  static const baseUrl = String.fromEnvironment(
    'CARD_DATA_URL',
    defaultValue: 'https://braispastoriza.github.io/digicard-data',
  );
  static String get userAgent => AppInfo.userAgent;

  /// [url] with a trailing slash. Dio joins the base and a relative path as
  /// plain strings, so without one `bulk-data.json` would be glued onto the
  /// base's last segment instead of landing inside it.
  static String directoryUrl(String url) => url.endsWith('/') ? url : '$url/';

  /// The app ships English cards only.
  static const language = 'en';

  final Dio _dio;

  /// Prefixed to every path this client asks for.
  final String root;

  /// Relative paths, so a base URL with a path of its own keeps it.
  Future<Map<String, dynamic>?> _getJson(String path) async {
    final response = await _dio.get<Object?>('$root$path');
    final body = response.data;
    final decoded = body is String ? jsonDecode(body) : body;
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  /// The English card dump, or null if the API stops publishing one.
  Future<BulkDataFile?> latestEnglishBulk() async {
    final index = await _getJson('bulk-data.json');
    final entries = (index?['data'] as List?) ?? const [];
    for (final raw in entries) {
      final entry = raw as Map<String, dynamic>;
      final attributes = entry['attributes'] as Map<String, dynamic>? ?? {};
      final download = (entry['links'] as Map<String, dynamic>?)?['download'];
      if (download is! String) continue;
      // The English dump is the only one whose file name is the bare language
      // code; matching on that is steadier than matching the display name.
      if (!download.contains('/$language-')) continue;
      return BulkDataFile(
        id: entry['id'] as String? ?? '',
        name: attributes['name'] as String? ?? 'English Cards',
        downloadUrl: download,
        updatedAt: attributes['updated-at'] as String? ?? '',
        sizeInBytes: attributes['size'] as int? ?? 0,
      );
    }
    return null;
  }

  /// Release ids for the language, oldest first, as ordered by the API.
  Future<List<String>> releaseIds() async {
    final index = await _getJson('releases/$language.json');
    final relationships =
        (index?['data'] as Map<String, dynamic>?)?['relationships']
            as Map<String, dynamic>?;
    final entries =
        ((relationships?['releases'] as Map<String, dynamic>?)?['data']
            as List?) ??
        const [];
    return entries
        .map((raw) => (raw as Map<String, dynamic>)['id'])
        .whereType<String>()
        .map(_lastPathSegment)
        .toList();
  }

  Future<ReleaseDetail> release(String id) async {
    final release = await _getJson('releases/$language/$id.json');
    final data = release?['data'] as Map<String, dynamic>? ?? {};
    final attributes = data['attributes'] as Map<String, dynamic>? ?? {};
    final relationships = data['relationships'] as Map<String, dynamic>? ?? {};
    final cardEntries =
        ((relationships['cards'] as Map<String, dynamic>?)?['data'] as List?) ??
        const [];

    return ReleaseDetail(
      id: id,
      name: attributes['name'] as String? ?? id,
      cardIds: cardEntries
          .map((raw) => (raw as Map<String, dynamic>)['id'])
          .whereType<String>()
          .map(_lastPathSegment)
          .toList(),
      genre: attributes['genre'] as String?,
      date: attributes['date'] as String?,
      imageUrl: attributes['image'] as String?,
      thumbnailUrl: attributes['thumbnail'] as String?,
      productUri: attributes['product-uri'] as String?,
      cardlistUri: attributes['cardlist-uri'] as String?,
    );
  }

  /// Fetches release details with a bounded number of requests in flight, so a
  /// sync does not open 93 connections at once.
  Future<List<ReleaseDetail>> releaseDetails(
    List<String> ids, {
    int concurrency = 6,
    void Function(int completed, int total)? onProgress,
  }) async {
    final results = List<ReleaseDetail?>.filled(ids.length, null);
    var completed = 0;
    var next = 0;

    Future<void> worker() async {
      while (true) {
        final index = next++;
        if (index >= ids.length) return;
        results[index] = await release(ids[index]);
        onProgress?.call(++completed, ids.length);
      }
    }

    await Future.wait([
      for (var i = 0; i < concurrency && i < ids.length; i++) worker(),
    ]);
    return results.whereType<ReleaseDetail>().toList();
  }

  /// Streams the bulk dump to [savePath]. Returns the number of bytes written.
  Future<int> downloadBulk(
    BulkDataFile file,
    String savePath, {
    void Function(int received, int total)? onProgress,
  }) async {
    await _dio.download(
      file.downloadUrl,
      savePath,
      // The dump may be served from another host than the index, so it needs
      // the identifying header spelled out rather than inherited.
      options: Options(
        headers: {'User-Agent': userAgent},
        responseType: ResponseType.stream,
      ),
      onReceiveProgress: (received, total) {
        // `total` is -1 when the server omits Content-Length; fall back to the
        // size the index reported so the progress bar still moves.
        onProgress?.call(received, total > 0 ? total : file.sizeInBytes);
      },
    );
    return file.sizeInBytes;
  }

  static String _lastPathSegment(String path) => path.split('/').last;
}
