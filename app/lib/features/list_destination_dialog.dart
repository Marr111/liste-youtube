import 'package:flutter/material.dart';

import '../data/database.dart';

class ListDestinationChoice {
  const ListDestinationChoice(this.listId);

  final String? listId;
}

class ListDestinationDialog extends StatelessWidget {
  const ListDestinationDialog({super.key, required this.lists});

  final List<ListSummary> lists;

  @override
  Widget build(BuildContext context) => SimpleDialog(
    title: const Text('Sposta i video selezionati'),
    children: [
      SimpleDialogOption(
        onPressed: () =>
            Navigator.pop(context, const ListDestinationChoice(null)),
        child: const Text('Da smistare'),
      ),
      for (final list in lists)
        if (list.fields['archived'] != true && list.fields['deleted'] != true)
          SimpleDialogOption(
            onPressed: () =>
                Navigator.pop(context, ListDestinationChoice(list.id)),
            child: Text(list.fields['name'] as String? ?? 'Lista'),
          ),
      SimpleDialogOption(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annulla'),
      ),
    ],
  );
}
