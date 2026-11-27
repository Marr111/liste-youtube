import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class OEmbedResponse {
  const OEmbedResponse({
    required this.statusCode,
    required this.contentType,
    required this.body,
  });

  final int statusCode;
  final String contentType;
  final Uint8List body;
}

typedef OEmbedRequest = Future<OEmbedResponse> Function(Uri uri);

class YoutubeOEmbedLookup {
  YoutubeOEmbedLookup({
    OEmbedRequest? request,
    this.timeout = const Duration(seconds: 2),
  }) : _request = request ?? _requestOEmbed;

  static const _videoIdPattern = r'^[A-Za-z0-9_-]{11}$';
  static const _maxTitleLength = 500;
  final OEmbedRequest _request;
  final Duration timeout;

  Future<String?> titleFor(String videoId) async {
    if (!RegExp(_videoIdPattern).hasMatch(videoId)) return null;
    final videoUrl = Uri.https('www.youtube.com', '/watch', {'v': videoId});
    final endpoint = Uri.https('www.youtube.com', '/oembed', {
      'url': videoUrl.toString(),
      'format': 'json',
    });
    late final OEmbedResponse response;
    try {
      response = await _request(endpoint).timeout(timeout);
    } on IOException {
      return null;
    } on TimeoutException {
      return null;
    }
    if (response.statusCode != HttpStatus.ok ||
        response.contentType.toLowerCase() != 'application/json' ||
        response.body.length > 64 * 1024) {
      return null;
    }

    late final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.body));
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    final title = decoded['title'];
    if (title is! String) return null;
    final normalized = title.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (normalized.isEmpty || normalized.length > _maxTitleLength) return null;
    return normalized;
  }
}

Future<OEmbedResponse> _requestOEmbed(Uri uri) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
  try {
    final request = await client
        .getUrl(uri)
        .timeout(const Duration(seconds: 2));
    request.followRedirects = false;
    final response = await request.close().timeout(const Duration(seconds: 2));
    final body = BytesBuilder(copy: false);
    var length = 0;
    final chunks = StreamIterator<List<int>>(
      response.timeout(const Duration(seconds: 2)),
    );
    try {
      while (await chunks.moveNext()) {
        final chunk = chunks.current;
        length += chunk.length;
        if (length > 64 * 1024) {
          await chunks.cancel();
          return OEmbedResponse(
            statusCode: response.statusCode,
            contentType: response.headers.contentType?.mimeType ?? '',
            body: Uint8List(64 * 1024 + 1),
          );
        }
        body.add(chunk);
      }
    } finally {
      await chunks.cancel();
    }
    return OEmbedResponse(
      statusCode: response.statusCode,
      contentType: response.headers.contentType?.mimeType ?? '',
      body: body.takeBytes(),
    );
  } finally {
    client.close(force: true);
  }
}
