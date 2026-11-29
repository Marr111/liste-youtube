import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liste_youtube/app_controller.dart';
import 'package:liste_youtube/core/journal.dart';
import 'package:liste_youtube/data/ai_organizer_service.dart';
import 'package:liste_youtube/data/database.dart';
import 'package:liste_youtube/data/sync_store.dart';
import 'package:liste_youtube/features/list_management_page.dart';

void main() {
  test('accepting a proposal creates a list without overriding manual videos', () async {
    final tempDir = Directory.systemTemp.createTempSync(
      'liste-youtube-proposals-',
    );
    final database = AppDatabase.inMemory();
    const existingListId = '01J00000000000000000000010';
    const proposalId = '01J00000000000000000000030';
    await database.applyOperations([
      JournalOperation.fromJson({
        'v': 1,
        'op': '01J00000000000000000000001',
        'dev': 'pc-worker',
        'hlc': '0000000000000100-0000-pc-worker',
        'e': 'list',
        'id': existingListId,
        'f': {'name': 'Manuale', 'deleted': false, 'sort_order': 0},
      }),
      JournalOperation.fromJson({
        'v': 1,
        'op': '01J00000000000000000000002',
        'dev': 'pc-worker',
        'hlc': '0000000000000101-0000-pc-worker',
        'e': 'video',
        'id': 'ELT00000001',
        'f': {'title': 'Video 1', 'channel_name': 'Banco Elettronico'},
      }),
      JournalOperation.fromJson({
        'v': 1,
        'op': '01J00000000000000000000003',
        'dev': 'pc-worker',
        'hlc': '0000000000000102-0000-pc-worker',
        'e': 'video',
        'id': 'ELT00000002',
        'f': {'title': 'Video 2', 'channel_name': 'Banco Elettronico'},
      }),
      JournalOperation.fromJson({
        'v': 1,
        'op': '01J00000000000000000000004',
        'dev': 'phone',
        'hlc': '0000000000000103-0000-phone',
        'e': 'video_state',
        'id': 'ELT00000002',
        'f': {'list_id': existingListId, 'source': 'manual'},
      }),
      JournalOperation.fromJson({
        'v': 1,
        'op': '01J00000000000000000000005',
        'dev': 'pc-worker',
        'hlc': '0000000000000104-0000-pc-worker',
        'e': 'proposal',
        'id': proposalId,
        'f': {
          'signature': 'sig-elt',
          'suggested_name': 'Elettronica Base',
          'description': 'Parole chiave: circuiti, sensori',
          'size': 2,
          'keywords': ['circuiti', 'sensori'],
          'top_channels': [
            {'channel_name': 'Banco Elettronico', 'count': 2},
          ],
          'representative_videos': [
            {
              'id': 'ELT00000001',
              'title': 'Video 1',
              'channel_name': 'Banco Elettronico',
            },
          ],
          'video_ids': ['ELT00000001', 'ELT00000002'],
          'status': 'pending',
        },
      }),
    ]);

    final controller = await AppController.create(
      database: database,
      privateStore: FolderSyncStore(Directory('${tempDir.path}/private')),
    );
    try {
      expect(controller.pendingProposals, hasLength(1));
      final proposal = controller.pendingProposals.single;
      final newListId = await controller.acceptProposal(
        proposal,
        name: 'Elettronica Base',
        description: proposal.description,
      );

      expect(controller.pendingProposals, isEmpty);
      final updatedProposal = await database.record('proposal', proposalId);
      expect(updatedProposal?['status'], 'accepted');
      expect(updatedProposal?['created_list_id'], newListId);

      final v1 = await database.record('video_state', 'ELT00000001');
      final v2 = await database.record('video_state', 'ELT00000002');
      expect(v1?['list_id'], newListId);
      expect(v1?['source'], 'manual');
      expect(v2?['list_id'], existingListId);
      expect(v2?['source'], 'manual');
    } finally {
      controller.dispose();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    }
  });

  testWidgets('ListManagementPage renders proposals and allows dismissing them', (
    tester,
  ) async {
    final tempDir = Directory.systemTemp.createTempSync(
      'liste-youtube-proposal-ui-',
    );
    final database = AppDatabase.inMemory();
    const proposalId = '01J00000000000000000000040';
    late AppController controller;
    await tester.runAsync(() async {
      await database.applyOperations([
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000041',
          'dev': 'pc-worker',
          'hlc': '0000000000000104-0000-pc-worker',
          'e': 'proposal',
          'id': proposalId,
          'f': {
            'signature': 'sig-cucina',
            'suggested_name': 'Cucina Casa',
            'description': 'Parole chiave: pane, pasta',
            'size': 3,
            'keywords': ['pane', 'pasta'],
            'top_channels': [
              {'channel_name': 'Ricette di casa', 'count': 3},
            ],
            'representative_videos': [
              {
                'id': 'CUC00000001',
                'title': 'Pane fatto in casa',
                'channel_name': 'Ricette di casa',
              },
            ],
            'video_ids': ['CUC00000001'],
            'status': 'pending',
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

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: controller,
            builder: (context, _) => ListManagementPage(controller: controller),
          ),
        ),
      ),
    );

    expect(find.text('Cucina Casa'), findsOneWidget);
    expect(find.text('• Pane fatto in casa'), findsOneWidget);
    expect(find.text('Crea lista'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.text('Ignora'));
      for (var attempt = 0; attempt < 20; attempt++) {
        if (controller.pendingProposals.isEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    await tester.pump();

    expect(find.text('Cucina Casa'), findsNothing);
    expect(find.text('Nessuna proposta in attesa'), findsOneWidget);
  });

  testWidgets(
    'ListManagementPage runs AI discovery and auto-sorting with injected worker',
    (tester) async {
      final tempDir = Directory.systemTemp.createTempSync(
        'liste-youtube-ai-organizer-',
      );
      final syncDir = Directory('${tempDir.path}/sync')..createSync(recursive: true);
      final configFile = File('${tempDir.path}/config.json')
        ..writeAsStringSync(
          '{"discovery":{"llm_naming":true,"llm_model":"qwen3:1.7b"}}',
        );
      final database = AppDatabase.inMemory();
      const existingListId = '01J00000000000000000000070';
      late AppController controller;
      final invokedCommands = <List<String>>[];

      await tester.runAsync(() async {
        await database.setSetting('sync_path', syncDir.path);
        await database.applyOperations([
          JournalOperation.fromJson({
            'v': 1,
            'op': '01J00000000000000000000071',
            'dev': 'pc-worker',
            'hlc': '0000000000000100-0000-pc-worker',
            'e': 'list',
            'id': existingListId,
            'f': {'name': 'Python', 'deleted': false, 'sort_order': 0},
          }),
          JournalOperation.fromJson({
            'v': 1,
            'op': '01J00000000000000000000072',
            'dev': 'pc-worker',
            'hlc': '0000000000000101-0000-pc-worker',
            'e': 'video',
            'id': 'PYT00000001',
            'f': {'title': 'Guida Python', 'channel_name': 'Officina Python'},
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

      final organizer = AiOrganizerService(
        isAndroidOverride: false,
        executableOverride: '/fake/wlsorter',
        configPathOverride: configFile.path,
        processRunner: (executable, arguments, {environment}) async {
          invokedCommands.add([executable, ...arguments]);
          if (arguments.contains('discover')) {
            final workerJournal = Directory(
              '${syncDir.path}/devices/pc-worker/journal/2026-11',
            )..createSync(recursive: true);
            File('${workerJournal.path}/01J00000000000000000000080.jsonl')
                .writeAsStringSync(
                  '{"v":1,"op":"01J00000000000000000000080","dev":"pc-worker",'
                  '"hlc":"0000000000000200-0000-pc-worker","e":"proposal",'
                  '"id":"01J00000000000000000000081","f":{"signature":"sig-py",'
                  '"suggested_name":"Sviluppo Python","description":"Parole chiave: python",'
                  '"size":1,"keywords":["python"],"top_channels":[{"channel_name":"Officina Python","count":1}],'
                  '"representative_videos":[{"id":"PYT00000001","title":"Guida Python","channel_name":"Officina Python"}],'
                  '"video_ids":["PYT00000001"],"status":"pending"}}\n',
                );
            return ProcessResult(
              0,
              0,
              'Proposals: 1; published: 1; silhouette: 0.900\n',
              '',
            );
          }
          if (arguments.contains('assign')) {
            final workerJournal = Directory(
              '${syncDir.path}/devices/pc-worker/journal/2026-11',
            )..createSync(recursive: true);
            File('${workerJournal.path}/01J00000000000000000000082.jsonl')
                .writeAsStringSync(
                  '{"v":1,"op":"01J00000000000000000000082","dev":"pc-worker",'
                  '"hlc":"0000000000000300-0000-pc-worker","e":"video_state",'
                  '"id":"PYT00000001","f":{"list_id":"$existingListId","source":"auto","score":0.95}}\n',
                );
            return ProcessResult(0, 0, 'New assignment operations: 1\n', '');
          }
          if (arguments.contains('embed')) {
            return ProcessResult(0, 0, 'New embeddings: 1\n', '');
          }
          return ProcessResult(0, 0, 'Applied operations: 0\n', '');
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnimatedBuilder(
              animation: controller,
              builder: (context, _) => ListManagementPage(
                controller: controller,
                aiOrganizer: organizer,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Suggerisci nuove liste'), findsOneWidget);
      expect(find.text('Smista automaticamente'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.text('Suggerisci nuove liste'));
        for (var attempt = 0; attempt < 30; attempt++) {
          if (controller.pendingProposals.isNotEmpty) break;
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      });
      await tester.pumpAndSettle();

      expect(find.text('Sviluppo Python'), findsOneWidget);
      expect(
        find.text('Generate 1 nuove proposte di liste (1 cluster trovati).'),
        findsOneWidget,
      );
      expect(
        invokedCommands.map((cmd) => cmd.sublist(1)).toList(),
        [
          ['--sync-root', syncDir.path, 'read-journal'],
          ['--sync-root', syncDir.path, 'embed'],
          [
            '--sync-root',
            syncDir.path,
            'discover',
            '--llm-model',
            'qwen3:1.7b',
          ],
        ],
      );

      invokedCommands.clear();
      await tester.runAsync(() async {
        await tester.tap(find.text('Smista automaticamente'));
        for (var attempt = 0; attempt < 30; attempt++) {
          if (controller.listSummaries.single.total == 1) break;
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      });
      await tester.pumpAndSettle();

      expect(controller.listSummaries.single.total, 1);
      expect(find.textContaining('1 video · 1 non guardati'), findsOneWidget);
      expect(
        invokedCommands.map((cmd) => cmd.sublist(1)).toList(),
        [
          ['--sync-root', syncDir.path, 'read-journal'],
          ['--sync-root', syncDir.path, 'embed'],
          ['--sync-root', syncDir.path, 'assign'],
        ],
      );
    },
  );

  test('AiOrganizerService reports Linux worker requirement on Android', () async {
    final tempDir = Directory.systemTemp.createTempSync(
      'liste-youtube-ai-android-',
    );
    final controller = await AppController.create(
      database: AppDatabase.inMemory(),
      privateStore: FolderSyncStore(Directory('${tempDir.path}/private')),
    );
    try {
      final organizer = AiOrganizerService(isAndroidOverride: true);
      final discoverMsg = await organizer.suggestNewLists(controller);
      final sortMsg = await organizer.autoSortVideos(controller);
      expect(discoverMsg, contains('worker Linux'));
      expect(sortMsg, contains('worker Linux'));
    } finally {
      controller.dispose();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    }
  });

  test('AiOrganizerService resolves repo .venv/bin/wlsorter from bundle path', () {
    final tempDir = Directory.systemTemp.createTempSync(
      'liste-youtube-worker-resolve-',
    );
    try {
      final workerFile = File('${tempDir.path}/.venv/bin/wlsorter')
        ..createSync(recursive: true);
      final exeFile = File(
        '${tempDir.path}/app/build/linux/x64/release/bundle/liste_youtube',
      )..createSync(recursive: true);

      final organizer = AiOrganizerService(
        resolvedExecutableOverride: exeFile.path,
      );
      expect(organizer.resolveWorkerExecutable(), workerFile.path);
    } finally {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    }
  });
}
