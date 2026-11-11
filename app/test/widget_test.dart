import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liste_youtube/features/library_shell.dart';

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
}
