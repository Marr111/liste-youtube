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

  Future<void> _acceptProposal(
    BuildContext context,
    ProposalSummary proposal,
  ) async {
    final value = await showDialog<ListFormValue>(
      context: context,
      builder: (context) => ListEditorDialog(
        preset: ListFormValue(
          name: proposal.suggestedName,
          description: proposal.description,
          color: '#536B8E',
          icon: 'play_circle',
        ),
      ),
    );
    if (value == null) return;
    await controller.acceptProposal(
      proposal,
      name: value.name,
      description: value.description,
      color: value.color,
      icon: value.icon,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final proposals = controller.pendingProposals;
    return ListView(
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
                      list.fields['archived'] == true
                          ? 'Ripristina'
                          : 'Archivia',
                    ),
                  ),
                  const PopupMenuItem(value: 'delete', child: Text('Elimina')),
                ],
              ),
            ),
          ),
        const SizedBox(height: 20),
        Text('Proposte di discover', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (proposals.isEmpty)
          const Card(
            child: ListTile(
              leading: Icon(Icons.auto_awesome_outlined),
              title: Text('Nessuna proposta in attesa'),
              subtitle: Text(
                'Esegui `wlsorter discover` sul worker e sincronizza per ricevere proposte automatiche di nuove liste.',
              ),
            ),
          )
        else
          for (final proposal in proposals)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.auto_awesome_outlined),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            proposal.suggestedName,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        Text(
                          '${proposal.size} video',
                          style: theme.textTheme.labelMedium,
                        ),
                      ],
                    ),
                    if (proposal.keywords.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final word in proposal.keywords)
                            Chip(
                              label: Text(word),
                              visualDensity: VisualDensity.compact,
                            ),
                        ],
                      ),
                    ],
                    if (proposal.topChannels.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Canali principali: ${proposal.topChannels.map((c) => '${c['channel_name']} (${c['count']})').join(', ')}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                    if (proposal.representativeVideos.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Titoli rappresentativi:',
                        style: theme.textTheme.labelMedium,
                      ),
                      const SizedBox(height: 4),
                      for (final sample in proposal.representativeVideos.take(5))
                        Text(
                          '• ${sample['title'] ?? sample['id']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () =>
                              controller.dismissProposal(proposal.id),
                          child: const Text('Ignora'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonalIcon(
                          onPressed: () => _acceptProposal(context, proposal),
                          icon: const Icon(Icons.playlist_add),
                          label: const Text('Crea lista'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}
