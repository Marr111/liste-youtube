import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../data/ai_organizer_service.dart';
import '../data/database.dart';
import 'library_shell.dart';
import 'list_identity_icon.dart';

class ListManagementPage extends StatefulWidget {
  const ListManagementPage({
    super.key,
    required this.controller,
    this.aiOrganizer,
  });

  final AppController controller;
  final AiOrganizerService? aiOrganizer;

  @override
  State<ListManagementPage> createState() => _ListManagementPageState();
}

class _ListManagementPageState extends State<ListManagementPage> {
  late final AiOrganizerService _aiOrganizer =
      widget.aiOrganizer ?? AiOrganizerService();
  bool _isDiscovering = false;
  bool _isSorting = false;

  bool get _isBusy => _isDiscovering || _isSorting;

  Future<void> _edit(BuildContext context, ListSummary? initial) async {
    final value = await showDialog<ListFormValue>(
      context: context,
      builder: (context) => ListEditorDialog(initial: initial),
    );
    if (value == null) return;
    if (initial == null) {
      await widget.controller.createList(
        name: value.name,
        description: value.description,
        color: value.color,
        icon: value.icon,
      );
    } else {
      await widget.controller.updateList(initial.id, {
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
      await widget.controller.updateList(list.id, {'deleted': true});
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
    await widget.controller.acceptProposal(
      proposal,
      name: value.name,
      description: value.description,
      color: value.color,
      icon: value.icon,
    );
  }

  Future<void> _runDiscover() async {
    if (_isBusy) return;
    setState(() => _isDiscovering = true);
    String message;
    try {
      message = await _aiOrganizer.suggestNewLists(widget.controller);
    } catch (error) {
      message = 'Errore durante la scoperta AI: $error';
    } finally {
      if (mounted) {
        setState(() => _isDiscovering = false);
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 12),
          showCloseIcon: true,
        ),
      );
  }

  Future<void> _runAutoSort() async {
    if (_isBusy) return;
    setState(() => _isSorting = true);
    String message;
    try {
      message = await _aiOrganizer.autoSortVideos(widget.controller);
    } catch (error) {
      message = 'Errore durante lo smistamento automatico: $error';
    } finally {
      if (mounted) {
        setState(() => _isSorting = false);
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 12),
          showCloseIcon: true,
        ),
      );
  }

  Widget _buttonIcon(IconData icon, bool loading) {
    if (!loading) return Icon(icon);
    return const SizedBox(
      width: 18,
      height: 18,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = widget.controller;
    final proposals = controller.pendingProposals;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: _isBusy ? null : _runDiscover,
              icon: _buttonIcon(Icons.auto_awesome, _isDiscovering),
              label: const Text('Suggerisci nuove liste'),
            ),
            FilledButton.tonalIcon(
              onPressed: _isBusy ? null : _runAutoSort,
              icon: _buttonIcon(Icons.auto_fix_high, _isSorting),
              label: const Text('Smista automaticamente'),
            ),
            FilledButton.tonalIcon(
              onPressed: () => _edit(context, null),
              icon: const Icon(Icons.add),
              label: const Text('Nuova lista'),
            ),
          ],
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
                'Premi "Suggerisci nuove liste" per analizzare i video in locale oppure sincronizza il worker.',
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
