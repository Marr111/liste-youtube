import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liste_youtube/data/database.dart';
import 'package:liste_youtube/features/library_shell.dart';
import 'package:liste_youtube/features/list_destination_dialog.dart';
import 'package:liste_youtube/features/video_browser_page.dart';

void main() {
  testWidgets('list editor validates and returns the entered name', (
    tester,
  ) async {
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
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();

    expect(find.text('Da studiare'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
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
}
