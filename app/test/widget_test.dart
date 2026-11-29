import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liste_youtube/app_controller.dart';
import 'package:liste_youtube/core/journal.dart';
import 'package:liste_youtube/data/database.dart';
import 'package:liste_youtube/data/sync_store.dart';
import 'package:liste_youtube/features/library_shell.dart';
import 'package:liste_youtube/features/list_identity_icon.dart';
import 'package:liste_youtube/features/list_destination_dialog.dart';
import 'package:liste_youtube/features/video_browser_page.dart';

void main() {
  testWidgets('list identity renders the configured color and icon', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ListIdentityIcon(
            colorValue: '#123456',
            iconValue: 'music_note',
          ),
        ),
      ),
    );

    final avatar = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
    expect(avatar.foregroundColor, const Color(0xFF123456));
    expect(find.byIcon(Icons.music_note), findsOneWidget);
  });

  testWidgets('list editor validates and returns the entered name', (
    tester,
  ) async {
    ListFormValue? savedValue;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () async {
                  final value = await showDialog<ListFormValue>(
                    context: context,
                    builder: (context) => const ListEditorDialog(),
                  );
                  if (value != null && context.mounted) {
                    savedValue = value;
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(value.name)));
                  }
                },
                child: const Text('Nuova lista'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Nuova lista'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Da studiare');
    await tester.enterText(find.byType(TextField).at(2), 'blu');
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(find.text('Inserisci un colore esadecimale valido'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(2), '#123456');
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('music_note').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();

    expect(find.text('Da studiare'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(savedValue?.color, '#123456');
    expect(savedValue?.icon, 'music_note');
  });

  testWidgets('bulk destination cancel differs from choosing inbox', (
    tester,
  ) async {
    final results = <ListDestinationChoice?>[];
    const destinations = [
      ListSummary(
        id: 'list-1',
        fields: {'name': 'Elettronica'},
        total: 0,
        unwatched: 0,
      ),
      ListSummary(
        id: 'list-archived',
        fields: {'name': 'Archiviata', 'archived': true},
        total: 0,
        unwatched: 0,
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () async {
                  results.add(
                    await showDialog<ListDestinationChoice>(
                      context: context,
                      builder: (context) =>
                          const ListDestinationDialog(lists: destinations),
                    ),
                  );
                },
                child: const Text('Sposta'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Sposta'));
    await tester.pumpAndSettle();
    expect(find.text('Archiviata'), findsNothing);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(results, [null]);

    await tester.tap(find.text('Sposta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Da smistare'));
    await tester.pumpAndSettle();
    expect(results.last, isA<ListDestinationChoice>());
    expect(results.last!.listId, isNull);

    await tester.tap(find.text('Sposta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elettronica'));
    await tester.pumpAndSettle();
    expect(results.last!.listId, 'list-1');
  });

  testWidgets('video card exposes selection and top-three suggestions', (
    tester,
  ) async {
    var selected = false;
    String? assignedList;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VideoCard(
            video: const VideoRecord(
              id: 'dQw4w9WgXcQ',
              video: {'title': 'Video test', 'channel_name': 'Canale'},
              state: {
                'suggestions': [
                  {'list_id': 'list-1', 'score': 0.91},
                ],
              },
            ),
            lists: const [
              ListSummary(
                id: 'list-1',
                fields: {'name': 'Elettronica'},
                total: 0,
                unwatched: 0,
              ),
            ],
            selected: false,
            onSelected: (value) => selected = value,
            onAssign: (listId) => assignedList = listId,
            onTap: () {},
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Seleziona'));
    expect(selected, isTrue);
    expect(find.text('Elettronica · 0.91'), findsOneWidget);
    await tester.tap(find.text('Elettronica · 0.91'));
    expect(assignedList, 'list-1');
  });

  testWidgets(
    'desktop browser shows master-detail pane, preserves auto on note save, and confirms explicitly',
    (tester) async {
      final tempDir = Directory.systemTemp.createTempSync(
        'liste-youtube-widget-',
      );
      final database = AppDatabase.inMemory();
      const listId = '01J00000000000000000000010';
      late AppController controller;
      await tester.runAsync(() async {
        await database.applyOperations([
          JournalOperation.fromJson({
            'v': 1,
            'op': '01J00000000000000000000001',
            'dev': 'pc-worker',
            'hlc': '0000000000000100-0000-pc-worker',
            'e': 'list',
            'id': listId,
            'f': {'name': 'Elettronica', 'deleted': false, 'sort_order': 0},
          }),
          JournalOperation.fromJson({
            'v': 1,
            'op': '01J00000000000000000000002',
            'dev': 'pc-worker',
            'hlc': '0000000000000101-0000-pc-worker',
            'e': 'video',
            'id': 'dQw4w9WgXcQ',
            'f': {'title': 'Amplificatore operazionale', 'channel_name': 'Lab'},
          }),
          JournalOperation.fromJson({
            'v': 1,
            'op': '01J00000000000000000000003',
            'dev': 'pc-worker',
            'hlc': '0000000000000102-0000-pc-worker',
            'e': 'video_state',
            'id': 'dQw4w9WgXcQ',
            'f': {
              'list_id': listId,
              'source': 'auto',
              'score': 0.88,
              'suggestions': [
                {'list_id': listId, 'score': 0.88},
              ],
            },
          }),
        ]);
        controller = await AppController.create(
          database: database,
          privateStore: FolderSyncStore(Directory('${tempDir.path}/private')),
        );
      });
      addTearDown(() async {
        await tester.runAsync(() async {
          controller.dispose();
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        });
      });

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoBrowserPage(
              controller: controller,
              title: 'Elettronica',
              listId: listId,
            ),
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();

      expect(
        find.text('Seleziona un video per vedere dettagli, note e azioni.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Amplificatore operazionale'));
      await tester.pump();

      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(VideoDetailPanel), findsOneWidget);
      expect(find.text('Conferma'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Nota'),
        'Rivedere guadagno',
      );
      await tester.runAsync(() async {
        await tester.tap(find.text('Salva'));
        for (var attempt = 0; attempt < 20; attempt++) {
          final current = await database.record('video_state', 'dQw4w9WgXcQ');
          if (current?['note'] == 'Rivedere guadagno') break;
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      });
      await tester.pump();

      final afterNote = await tester.runAsync(
        () => database.record('video_state', 'dQw4w9WgXcQ'),
      );
      expect(afterNote?['note'], 'Rivedere guadagno');
      expect(afterNote?['source'], 'auto');

      await tester.runAsync(() async {
        await tester.tap(find.text('Conferma'));
        for (var attempt = 0; attempt < 20; attempt++) {
          final current = await database.record('video_state', 'dQw4w9WgXcQ');
          if (current?['source'] == 'manual') break;
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      });
      await tester.pump();

      final afterConfirm = await tester.runAsync(
        () => database.record('video_state', 'dQw4w9WgXcQ'),
      );
      expect(afterConfirm?['source'], 'manual');
      expect(afterConfirm?['list_id'], listId);
    },
  );

  testWidgets(
    'video browser supports single delete from detail panel and batch delete in multi-select',
    (tester) async {
      final tempDir = Directory.systemTemp.createTempSync(
        'liste-youtube-delete-widget-',
      );
      final database = AppDatabase.inMemory();
      const listId = '01J00000000000000000000010';
      late AppController controller;
      await tester.runAsync(() async {
        await database.applyOperations([
          JournalOperation.fromJson({
            'v': 1,
            'op': '01J00000000000000000000001',
            'dev': 'pc-worker',
            'hlc': '0000000000000100-0000-pc-worker',
            'e': 'list',
            'id': listId,
            'f': {'name': 'Elettronica', 'deleted': false, 'sort_order': 0},
          }),
          JournalOperation.fromJson({
            'v': 1,
            'op': '01J00000000000000000000002',
            'dev': 'pc-worker',
            'hlc': '0000000000000101-0000-pc-worker',
            'e': 'video',
            'id': 'VidSingle01',
            'f': {
              'title': 'Video Singolo',
              'channel_name': 'Lab',
              'first_seen_at': '2026-01-03T00:00:00Z',
            },
          }),
          JournalOperation.fromJson({
            'v': 1,
            'op': '01J00000000000000000000003',
            'dev': 'pc-worker',
            'hlc': '0000000000000102-0000-pc-worker',
            'e': 'video',
            'id': 'VidBatch001',
            'f': {
              'title': 'Video Batch Uno',
              'channel_name': 'Lab',
              'first_seen_at': '2026-01-02T00:00:00Z',
            },
          }),
          JournalOperation.fromJson({
            'v': 1,
            'op': '01J00000000000000000000004',
            'dev': 'pc-worker',
            'hlc': '0000000000000103-0000-pc-worker',
            'e': 'video',
            'id': 'VidBatch002',
            'f': {
              'title': 'Video Batch Due',
              'channel_name': 'Lab',
              'first_seen_at': '2026-01-01T00:00:00Z',
            },
          }),
          JournalOperation.fromJson({
            'v': 1,
            'op': '01J00000000000000000000005',
            'dev': 'pc-worker',
            'hlc': '0000000000000104-0000-pc-worker',
            'e': 'video_state',
            'id': 'VidSingle01',
            'f': {'list_id': listId, 'source': 'manual'},
          }),
          JournalOperation.fromJson({
            'v': 1,
            'op': '01J00000000000000000000006',
            'dev': 'pc-worker',
            'hlc': '0000000000000105-0000-pc-worker',
            'e': 'video_state',
            'id': 'VidBatch001',
            'f': {'list_id': listId, 'source': 'manual'},
          }),
          JournalOperation.fromJson({
            'v': 1,
            'op': '01J00000000000000000000007',
            'dev': 'pc-worker',
            'hlc': '0000000000000106-0000-pc-worker',
            'e': 'video_state',
            'id': 'VidBatch002',
            'f': {'list_id': listId, 'source': 'manual'},
          }),
        ]);
        controller = await AppController.create(
          database: database,
          privateStore: FolderSyncStore(Directory('${tempDir.path}/private')),
        );
      });
      addTearDown(() async {
        await tester.runAsync(() async {
          controller.dispose();
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        });
      });

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoBrowserPage(
              controller: controller,
              title: 'Elettronica',
              listId: listId,
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      // Single delete from detail panel
      await tester.tap(find.text('Video Singolo'));
      await tester.pump();
      expect(find.byType(VideoDetailPanel), findsOneWidget);

      await tester.runAsync(() => tester.tap(find.text('Elimina')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Eliminare il video?'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Elimina'));
        for (var attempt = 0; attempt < 40; attempt++) {
          final current = await database.record('video_state', 'VidSingle01');
          if (current?['deleted'] == true) break;
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final singleState = await tester.runAsync(
        () => database.record('video_state', 'VidSingle01'),
      );
      expect(singleState?['deleted'], isTrue);
      expect(find.text('Video Singolo'), findsNothing);
      expect(find.byType(VideoDetailPanel), findsNothing);

      // Batch delete in multi-select mode
      await tester.tap(find.byTooltip('Seleziona').first);
      await tester.pump();
      await tester.tap(find.byTooltip('Seleziona').first);
      await tester.pump();
      expect(find.text('2 selezionati'), findsOneWidget);

      await tester.runAsync(() => tester.tap(find.text('Elimina')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Eliminare 2 video selezionati?'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Elimina'));
        for (var attempt = 0; attempt < 40; attempt++) {
          final first = await database.record('video_state', 'VidBatch001');
          final second = await database.record('video_state', 'VidBatch002');
          if (first?['deleted'] == true && second?['deleted'] == true) break;
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final batchFirst = await tester.runAsync(
        () => database.record('video_state', 'VidBatch001'),
      );
      final batchSecond = await tester.runAsync(
        () => database.record('video_state', 'VidBatch002'),
      );
      expect(batchFirst?['deleted'], isTrue);
      expect(batchSecond?['deleted'], isTrue);
      expect(find.text('Video Batch Uno'), findsNothing);
      expect(find.text('Video Batch Due'), findsNothing);
      expect(find.text('2 selezionati'), findsNothing);
      expect(find.text('Questa lista è vuota.'), findsOneWidget);
    },
  );

  testWidgets('video card checkbox stays in the exact same position when toggled', (
    tester,
  ) async {
    var selected = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => VideoCard(
              video: const VideoRecord(
                id: 'dQw4w9WgXcQ',
                video: {'title': 'Video test', 'channel_name': 'Canale'},
                state: {},
              ),
              lists: const [],
              selected: selected,
              onSelected: (value) => setState(() => selected = value),
              onAssign: (_) {},
              onTap: () {},
            ),
          ),
        ),
      ),
    );

    final checkboxFinder = find.byType(Checkbox);
    final thumbnailFinder = find.byType(ClipRRect);
    final rectBefore = tester.getRect(checkboxFinder);
    final thumbBefore = tester.getRect(thumbnailFinder);

    await tester.tap(checkboxFinder);
    await tester.pump();

    expect(selected, isTrue);
    expect(tester.getRect(checkboxFinder), rectBefore);
    expect(tester.getRect(thumbnailFinder), thumbBefore);
  });

  testWidgets(
    'Ctrl+A selects all videos in the current section across pages unless a text field is focused',
    (tester) async {
      final tempDir = Directory.systemTemp.createTempSync(
        'liste-youtube-select-all-',
      );
      final database = AppDatabase.inMemory();
      const targetListId = '01J00000000000000000000010';
      const otherListId = '01J00000000000000000000020';
      late AppController controller;
      await tester.runAsync(() async {
        final ops = <JournalOperation>[
          JournalOperation.fromJson({
            'v': 1,
            'op': '01J00000000000000000000001',
            'dev': 'pc-worker',
            'hlc': '0000000000000100-0000-pc-worker',
            'e': 'list',
            'id': targetListId,
            'f': {'name': 'Elettronica', 'deleted': false, 'sort_order': 0},
          }),
          JournalOperation.fromJson({
            'v': 1,
            'op': '01J00000000000000000000002',
            'dev': 'pc-worker',
            'hlc': '0000000000000101-0000-pc-worker',
            'e': 'list',
            'id': otherListId,
            'f': {'name': 'Altro', 'deleted': false, 'sort_order': 1},
          }),
        ];
        // 55 videos in targetListId (more than the 50-item page size)
        for (var i = 0; i < 55; i++) {
          final id = 'VidTgt${i.toString().padLeft(5, '0')}';
          final opIdx = (10 + i * 2).toString().padLeft(4, '0');
          final stateOpIdx = (11 + i * 2).toString().padLeft(4, '0');
          ops.add(
            JournalOperation.fromJson({
              'v': 1,
              'op': '01J0000000000000000000$opIdx',
              'dev': 'pc-worker',
              'hlc': '0000000000000200-$opIdx-pc-worker',
              'e': 'video',
              'id': id,
              'f': {
                'title': 'Video $i',
                'channel_name': 'Lab',
                'first_seen_at': '2026-01-01T00:00:${(i % 60).toString().padLeft(2, '0')}Z',
              },
            }),
          );
          ops.add(
            JournalOperation.fromJson({
              'v': 1,
              'op': '01J0000000000000000000$stateOpIdx',
              'dev': 'pc-worker',
              'hlc': '0000000000000200-$stateOpIdx-pc-worker',
              'e': 'video_state',
              'id': id,
              'f': {'list_id': targetListId, 'source': 'manual'},
            }),
          );
        }
        // 1 video in another list (must NOT be selected)
        ops.add(
          JournalOperation.fromJson({
            'v': 1,
            'op': '01J00000000000000000009001',
            'dev': 'pc-worker',
            'hlc': '0000000000000300-0001-pc-worker',
            'e': 'video',
            'id': 'VidOther001',
            'f': {'title': 'Altro video', 'channel_name': 'Altro'},
          }),
        );
        ops.add(
          JournalOperation.fromJson({
            'v': 1,
            'op': '01J00000000000000000009002',
            'dev': 'pc-worker',
            'hlc': '0000000000000300-0002-pc-worker',
            'e': 'video_state',
            'id': 'VidOther001',
            'f': {'list_id': otherListId, 'source': 'manual'},
          }),
        );
        await database.applyOperations(ops);
        controller = await AppController.create(
          database: database,
          privateStore: FolderSyncStore(Directory('${tempDir.path}/private')),
        );
      });
      addTearDown(() async {
        await tester.runAsync(() async {
          controller.dispose();
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        });
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoBrowserPage(
              controller: controller,
              title: 'Elettronica',
              listId: targetListId,
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();

      // When the search field is focused, Ctrl+A should not select videos.
      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(find.text('55 selezionati'), findsNothing);

      // Unfocus text field and press Ctrl+A: selects all 55 videos in the section.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();

      expect(find.text('55 selezionati'), findsOneWidget);
    },
  );

  testWidgets('desktop sidebar lists all created lists and opens them on tap', (
    tester,
  ) async {
    final tempDir = Directory.systemTemp.createTempSync(
      'liste-youtube-sidebar-',
    );
    final database = AppDatabase.inMemory();
    const listOneId = '01J00000000000000000000010';
    const listTwoId = '01J00000000000000000000020';
    late AppController controller;
    await tester.runAsync(() async {
      await database.applyOperations([
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000001',
          'dev': 'pc-worker',
          'hlc': '0000000000000100-0000-pc-worker',
          'e': 'list',
          'id': listOneId,
          'f': {'name': 'Economia', 'deleted': false, 'sort_order': 0},
        }),
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000002',
          'dev': 'pc-worker',
          'hlc': '0000000000000101-0000-pc-worker',
          'e': 'list',
          'id': listTwoId,
          'f': {'name': 'Sport', 'deleted': false, 'sort_order': 1},
        }),
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000003',
          'dev': 'pc-worker',
          'hlc': '0000000000000102-0000-pc-worker',
          'e': 'video',
          'id': 'VidSport001',
          'f': {'title': 'Allenamento corsa', 'channel_name': 'RunLab'},
        }),
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000004',
          'dev': 'pc-worker',
          'hlc': '0000000000000103-0000-pc-worker',
          'e': 'video_state',
          'id': 'VidSport001',
          'f': {'list_id': listTwoId, 'source': 'manual'},
        }),
      ]);
      controller = await AppController.create(
        database: database,
        privateStore: FolderSyncStore(Directory('${tempDir.path}/private')),
      );
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        controller.dispose();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
    });

    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: LibraryShell(controller: controller)),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('sidebar-list-$listOneId')), findsOneWidget);
    expect(find.byKey(const ValueKey('sidebar-list-$listTwoId')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sidebar-list-$listTwoId')));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();

    expect(find.byType(VideoBrowserPage), findsOneWidget);
    expect(find.text('Allenamento corsa'), findsOneWidget);
  });

  test('auto-save syncs local edits and pushes to Drive only when dirty', () async {
    final tempDir = Directory.systemTemp.createTempSync(
      'liste-youtube-autosave-',
    );
    final syncDir = Directory('${tempDir.path}/sync')..createSync(recursive: true);
    final database = AppDatabase.inMemory();
    await database.setSetting('sync_path', syncDir.path);
    var pushCount = 0;
    final controller = await AppController.create(
      database: database,
      privateStore: FolderSyncStore(Directory('${tempDir.path}/private')),
      pushScriptOverride: '/fake/rclone-push.sh',
      drivePushRunner: (executable, arguments) async {
        pushCount++;
        return ProcessResult(0, 0, 'ok', '');
      },
    );
    try {
      // No local edits yet -> nothing to push.
      expect(await controller.runAutoSaveIfNeeded(), isFalse);
      expect(pushCount, 0);

      // Make a local edit -> auto-save copies to syncDir and pushes once.
      await controller.createList(name: 'AutoSaveTest');
      expect(await controller.runAutoSaveIfNeeded(), isTrue);
      expect(pushCount, 1);
      expect(controller.lastDriveSyncAt, isNotNull);

      // Next tick with no new edits -> skips push (0 extra Drive API calls).
      expect(await controller.runAutoSaveIfNeeded(), isFalse);
      expect(pushCount, 1);
    } finally {
      controller.dispose();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    }
  });
}
