import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liste_youtube/app_controller.dart';
import 'package:liste_youtube/core/journal.dart';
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
}
