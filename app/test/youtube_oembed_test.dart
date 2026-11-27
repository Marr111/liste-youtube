import 'dart:convert';
import 'dart:typed_data';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:liste_youtube/data/youtube_oembed.dart';

void main() {
  test(
    'requests oEmbed only for a valid ID and normalizes its title',
    () async {
      Uri? requested;
      final lookup = YoutubeOEmbedLookup(
        request: (uri) async {
          requested = uri;
          return OEmbedResponse(
            statusCode: 200,
            contentType: 'application/json',
            body: Uint8List.fromList(
              utf8.encode('{"title":"  Due\\n parole  "}'),
            ),
          );
        },
      );

      expect(await lookup.titleFor('dQw4w9WgXcQ'), 'Due parole');
      expect(requested?.scheme, 'https');
      expect(requested?.host, 'www.youtube.com');
      expect(requested?.path, '/oembed');
      expect(
        requested?.queryParameters['url'],
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      expect(requested?.queryParameters['format'], 'json');
    },
  );

  test('rejects invalid IDs without making a request', () async {
    var requested = false;
    final lookup = YoutubeOEmbedLookup(
      request: (_) async {
        requested = true;
        return _response('{"title":"not used"}');
      },
    );

    expect(await lookup.titleFor('invalid'), isNull);
    expect(requested, isFalse);
  });

  test(
    'falls back for bad status, content type, malformed or oversized data',
    () async {
      final responses = [
        OEmbedResponse(
          statusCode: 302,
          contentType: 'application/json',
          body: Uint8List.fromList(utf8.encode('{"title":"redirect"}')),
        ),
        _response('{"title":"wrong type"}', contentType: 'text/html'),
        _response('{broken json'),
        _response('{"title":"${'x' * 501}"}'),
        OEmbedResponse(
          statusCode: 200,
          contentType: 'application/json',
          body: Uint8List(64 * 1024 + 1),
        ),
      ];
      var index = 0;
      final lookup = YoutubeOEmbedLookup(
        request: (_) async => responses[index++],
      );

      for (var attempt = 0; attempt < responses.length; attempt++) {
        expect(await lookup.titleFor('dQw4w9WgXcQ'), isNull);
      }
    },
  );

  test('returns fallback when the optional lookup times out', () async {
    final lookup = YoutubeOEmbedLookup(
      request: (_) => Completer<OEmbedResponse>().future,
      timeout: const Duration(milliseconds: 1),
    );

    expect(await lookup.titleFor('dQw4w9WgXcQ'), isNull);
  });
}

OEmbedResponse _response(
  String json, {
  String contentType = 'application/json',
}) => OEmbedResponse(
  statusCode: 200,
  contentType: contentType,
  body: Uint8List.fromList(utf8.encode(json)),
);
