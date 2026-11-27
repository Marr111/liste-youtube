import 'dart:io';

import 'package:flutter/material.dart';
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
}
