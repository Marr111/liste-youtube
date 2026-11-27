import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../data/database.dart';
import 'library_shell.dart';
import 'list_identity_icon.dart';

class ListManagementPage extends StatelessWidget {
  const ListManagementPage({super.key, required this.controller});

  final AppController controller;

  Future<void> _edit(BuildContext context, ListSummary? initial) async {
    final value = await showDialog<ListFormValue>(
      context: context,
      builder: (context) => ListEditorDialog(initial: initial),
    );
    if (value == null) return;
    if (initial == null) {
      await controller.createList(
        name: value.name,
        description: value.description,
        color: value.color,
        icon: value.icon,
      );
    } else {
      await controller.updateList(initial.id, {
        'name': value.name,
        'description': value.description,
        'color': value.color,
        'icon': value.icon,
      });
    }
  }

  Future<void> _delete(BuildContext context, ListSummary list) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminare la lista?'),
        content: const Text(
          'Verrà aggiunta una tombstone al journal. I video resteranno nel catalogo e torneranno in Da smistare.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await controller.updateList(list.id, {'deleted': true});
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton.tonalIcon(
          onPressed: () => _edit(context, null),
          icon: const Icon(Icons.add),
          label: const Text('Nuova lista'),
        ),
      ),
      const SizedBox(height: 8),
      for (final list in controller.listSummaries)
        Card(
          child: ListTile(
            leading: ListIdentityIcon(
              colorValue: list.fields['color'],
              iconValue: list.fields['icon'] as String?,
            ),
            title: Text(list.fields['name'] as String? ?? 'Lista'),
            subtitle: Text(
              '${list.total} video · ${list.unwatched} non guardati'
              '${list.fields['archived'] == true ? ' · Archiviata' : ''}'
              '${(list.fields['description'] as String? ?? '').isEmpty ? '' : '\n${list.fields['description']}'}',
            ),
            isThreeLine:
                (list.fields['description'] as String? ?? '').isNotEmpty,
            trailing: PopupMenuButton<String>(
              tooltip: 'Azioni lista',
              onSelected: (action) async {
                switch (action) {
                  case 'edit':
                    await _edit(context, list);
                  case 'archive':
                    await controller.updateList(list.id, {
                      'archived': list.fields['archived'] != true,
                    });
                  case 'delete':
                    await _delete(context, list);
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(value: 'edit', child: Text('Modifica')),
                PopupMenuItem(
                  value: 'archive',
                  child: Text(
                    list.fields['archived'] == true ? 'Ripristina' : 'Archivia',
                  ),
                ),
                const PopupMenuItem(value: 'delete', child: Text('Elimina')),
              ],
            ),
          ),
        ),
      const SizedBox(height: 16),
      const Card(
        child: ListTile(
          leading: Icon(Icons.auto_awesome_outlined),
          title: Text('Proposte automatiche'),
          subtitle: Text(
            'Le proposte generate dal worker restano nel suo database locale: la v1 del journal non definisce un formato condiviso per approvarle dall’app. Crea qui la lista e assegna i video manualmente.',
          ),
        ),
      ),
    ],
  );
}
