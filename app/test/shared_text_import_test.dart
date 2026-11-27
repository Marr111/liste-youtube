import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liste_youtube/app_controller.dart';
import 'package:liste_youtube/data/database.dart';
import 'package:liste_youtube/data/sync_store.dart';
import 'package:liste_youtube/data/youtube_oembed.dart';

void main() {
  late Directory temporaryDirectory;
  late AppDatabase database;
  late AppController controller;
  var lookupCount = 0;
  late OEmbedResponse lookupResponse;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'liste-youtube-shared-',
    );
    database = AppDatabase.inMemory();
    lookupCount = 0;
    lookupResponse = OEmbedResponse(
      statusCode: 200,
      contentType: 'application/json',
      body: Uint8List.fromList(utf8.encode('{"title":"Titolo sintetico"}')),
    );
    controller = await AppController.create(
      database: database,
      privateStore: FolderSyncStore(
        Directory('${temporaryDirectory.path}/private'),
      ),
      oembedLookup: YoutubeOEmbedLookup(
        request: (_) async {
          lookupCount++;
          return lookupResponse;
        },
      ),
    );
  });

  tearDown(() async {
    await database.close();
    await temporaryDirectory.delete(recursive: true);
  });

  test('single shared URL is journaled with its optional title', () async {
    expect(await controller.addSharedText('https://youtu.be/dQw4w9WgXcQ'), 1);

    final video = await database.record('video', 'dQw4w9WgXcQ');
    expect(video?['title'], 'Titolo sintetico');
    expect(video?['status'], 'pending_enrich');
    expect(lookupCount, 1);

    expect(await controller.addSharedText('https://youtu.be/dQw4w9WgXcQ'), 0);
    expect(lookupCount, 1);
    expect(
      (await database.record('video', 'dQw4w9WgXcQ'))?['title'],
      'Titolo sintetico',
    );
  });

  test('multiple shared URLs import without issuing oEmbed requests', () async {
    expect(
      await controller.addSharedText(
        'https://youtu.be/dQw4w9WgXcQ https://www.youtube.com/watch?v=abcdefghijk',
      ),
      2,
    );
    expect(lookupCount, 0);
    expect(
      (await database.record('video', 'abcdefghijk'))?['status'],
      'pending_enrich',
    );
  });

  test('oEmbed failure keeps the minimal shared video import', () async {
    lookupResponse = OEmbedResponse(
      statusCode: 503,
      contentType: 'application/json',
      body: Uint8List(0),
    );

    expect(await controller.addSharedText('https://youtu.be/dQw4w9WgXcQ'), 1);
    final video = await database.record('video', 'dQw4w9WgXcQ');
    expect(video?['title'], isNull);
    expect(video?['status'], 'pending_enrich');
    expect(lookupCount, 1);
  });
}
