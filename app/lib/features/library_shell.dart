import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../data/database.dart';
import 'list_identity_icon.dart';
import 'list_management_page.dart';
import 'settings_page.dart';
import 'video_browser_page.dart';

class LibraryShell extends StatefulWidget {
  const LibraryShell({super.key, required this.controller});

  final AppController controller;

  @override
  State<LibraryShell> createState() => _LibraryShellState();
}

class _LibraryShellState extends State<LibraryShell> {
  int _section = 0;
  String? _selectedListId;
  String _selectedListName = '';

  AppController get controller => widget.controller;

  String get _title {
    if (_selectedListId != null) {
      final current = controller.listSummaries
          .where((summary) => summary.id == _selectedListId)
          .firstOrNull;
      return current?.fields['name'] as String? ?? _selectedListName;
    }
    return switch (_section) {
      0 => 'Le tue liste',
      1 => 'Da smistare',
      2 => 'Gestione liste',
      _ => 'Impostazioni',
    };
  }

  Future<void> _addLink() async {
    final link = await showDialog<String>(
      context: context,
      builder: (context) => const _AddLinkDialog(),
    );
    if (!mounted || link == null) return;
    try {
      final added = await controller.addSharedText(link);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            added == 0
                ? 'Nessun nuovo video trovato'
                : '$added video aggiunti a Da smistare',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Importazione non riuscita: $error'),
            duration: const Duration(seconds: 12),
            showCloseIcon: true,
          ),
        );
    }
  }

  Future<void> _syncNow() async {
    try {
      await controller.syncNow();
      final pushedToDrive = await controller.runAutoSaveIfNeeded();
      if (!mounted) return;
      final suffix = pushedToDrive ? ' · salvato su Drive' : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Lettura completata: ${controller.lastAppliedOperations} operazioni, '
            '${controller.lastCopiedFiles} file copiati$suffix',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Sync non riuscita: $error'),
            duration: const Duration(seconds: 12),
            showCloseIcon: true,
          ),
        );
    }
  }

  void _openList(String id, String name) {
    setState(() {
      _selectedListId = id;
      _selectedListName = name;
    });
  }

  void _selectSection(int index) {
    setState(() {
      _section = index;
      _selectedListId = null;
    });
  }

  Widget _body() {
    if (_selectedListId != null) {
      return VideoBrowserPage(
        key: ValueKey('list-$_selectedListId'),
        controller: controller,
        listId: _selectedListId,
        title: _selectedListName,
      );
    }
    return switch (_section) {
      0 => HomePage(
        controller: controller,
        onOpenInbox: () => _selectSection(1),
        onOpenList: _openList,
      ),
      1 => VideoBrowserPage(
        key: const ValueKey('inbox'),
        controller: controller,
        unassignedOnly: true,
        title: 'Da smistare',
      ),
      2 => ListManagementPage(controller: controller),
      _ => SettingsPage(controller: controller),
    };
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final desktop = constraints.maxWidth >= 900;
      final selectedIndex = _selectedListId == null ? _section : 0;
      final navigation = [
        const NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home),
          label: 'Home',
        ),
        NavigationDestination(
          icon: const Icon(Icons.inbox_outlined),
          selectedIcon: const Icon(Icons.inbox),
          label: 'Da smistare (${controller.inbox.total})',
        ),
        const NavigationDestination(
          icon: Icon(Icons.playlist_add_check_outlined),
          selectedIcon: Icon(Icons.playlist_add_check),
          label: 'Liste',
        ),
        const NavigationDestination(
          icon: Icon(Icons.settings_outlined),
          selectedIcon: Icon(Icons.settings),
          label: 'Impostazioni',
        ),
      ];
      return Scaffold(
        appBar: AppBar(
          title: Text(_title),
          actions: [
            IconButton(
              tooltip: 'Aggiungi link YouTube',
              onPressed: _addLink,
              icon: const Icon(Icons.add_link),
            ),
            IconButton(
              tooltip: controller.isSyncing
                  ? 'Sincronizzazione in corso'
                  : controller.isAutoPushing
                  ? 'Salvataggio su Google Drive in corso'
                  : 'Sincronizza ora (salvataggio automatico su Drive ogni 10s)',
              onPressed: (controller.isSyncing || controller.isAutoPushing)
                  ? null
                  : _syncNow,
              icon: (controller.isSyncing || controller.isAutoPushing)
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync),
            ),
          ],
        ),
        body: desktop
            ? Row(
                children: [
                  _DesktopSidebar(
                    controller: controller,
                    selectedSection: _selectedListId == null ? _section : null,
                    selectedListId: _selectedListId,
                    onSelectSection: _selectSection,
                    onSelectList: _openList,
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: _body()),
                ],
              )
            : _body(),
        bottomNavigationBar: desktop
            ? null
            : NavigationBar(
                selectedIndex: selectedIndex,
                onDestinationSelected: _selectSection,
                destinations: navigation,
              ),
      );
    },
  );
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.controller,
    required this.selectedSection,
    required this.selectedListId,
    required this.onSelectSection,
    required this.onSelectList,
  });

  final AppController controller;
  final int? selectedSection;
  final String? selectedListId;
  final ValueChanged<int> onSelectSection;
  final void Function(String id, String name) onSelectList;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeLists = controller.listSummaries
        .where((summary) => summary.fields['archived'] != true)
        .toList();
    final archivedLists = controller.listSummaries
        .where((summary) => summary.fields['archived'] == true)
        .toList();
    final orderedLists = [...activeLists, ...archivedLists];
    return SizedBox(
      width: 240,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        children: [
          _SidebarItem(
            selected: selectedSection == 0,
            leading: Icon(
              selectedSection == 0 ? Icons.home : Icons.home_outlined,
            ),
            label: 'Home',
            onTap: () => onSelectSection(0),
          ),
          _SidebarItem(
            selected: selectedSection == 1,
            leading: Icon(
              selectedSection == 1 ? Icons.inbox : Icons.inbox_outlined,
            ),
            label: 'Da smistare',
            trailing: '${controller.inbox.total}',
            onTap: () => onSelectSection(1),
          ),
          _SidebarItem(
            selected: selectedSection == 2,
            leading: Icon(
              selectedSection == 2
                  ? Icons.playlist_add_check
                  : Icons.playlist_add_check_outlined,
            ),
            label: 'Liste',
            onTap: () => onSelectSection(2),
          ),
          _SidebarItem(
            selected: selectedSection == 3,
            leading: Icon(
              selectedSection == 3
                  ? Icons.settings
                  : Icons.settings_outlined,
            ),
            label: 'Impostazioni',
            onTap: () => onSelectSection(3),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(height: 1),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
            child: Text(
              'Le tue liste',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (orderedLists.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(
                'Nessuna lista creata',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else
            for (final list in orderedLists)
              _SidebarItem(
                key: ValueKey('sidebar-list-${list.id}'),
                selected: selectedListId == list.id,
                leading: ListIdentityIcon(
                  colorValue: list.fields['color'],
                  iconValue: list.fields['icon'] as String?,
                  radius: 13,
                ),
                label: list.fields['archived'] == true
                    ? '${list.fields['name'] as String? ?? 'Lista'} (arch.)'
                    : list.fields['name'] as String? ?? 'Lista',
                trailing: '${list.total}',
                muted: list.fields['archived'] == true,
                onTap: () => onSelectList(
                  list.id,
                  list.fields['name'] as String? ?? 'Lista',
                ),
              ),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    super.key,
    required this.selected,
    required this.leading,
    required this.label,
    this.trailing,
    this.muted = false,
    required this.onTap,
  });

  final bool selected;
  final Widget leading;
  final String label;
  final String? trailing;
  final bool muted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final foreground = selected
        ? colorScheme.onSecondaryContainer
        : muted
        ? colorScheme.onSurfaceVariant
        : colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? colorScheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                IconTheme(
                  data: IconThemeData(color: foreground, size: 22),
                  child: leading,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: foreground,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    trailing!,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: selected
                          ? colorScheme.onSecondaryContainer
                          : colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({
    super.key,
    required this.controller,
    required this.onOpenInbox,
    required this.onOpenList,
  });

  final AppController controller;
  final VoidCallback onOpenInbox;
  final void Function(String id, String name) onOpenList;

  Future<void> _newList(BuildContext context) async {
    final value = await showDialog<ListFormValue>(
      context: context,
      builder: (context) => const ListEditorDialog(),
    );
    if (value == null) return;
    await controller.createList(
      name: value.name,
      description: value.description,
      color: value.color,
      icon: value.icon,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeLists = controller.listSummaries
        .where((summary) => summary.fields['archived'] != true)
        .toList();
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${controller.totalVideos} video catalogati',
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: Badge(
                label: Text('${controller.inbox.total}'),
                child: const CircleAvatar(child: Icon(Icons.inbox_outlined)),
              ),
              title: const Text('Da smistare'),
              subtitle: Text('${controller.inbox.unwatched} non guardati'),
              trailing: const Icon(Icons.chevron_right),
              onTap: onOpenInbox,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text('Le tue liste', style: theme.textTheme.titleMedium),
              ),
              FilledButton.tonalIcon(
                onPressed: () => _newList(context),
                icon: const Icon(Icons.add),
                label: const Text('Nuova lista'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (controller.isLoading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (activeLists.isEmpty)
            const Expanded(
              child: Center(
                child: Text(
                  'Crea una lista per iniziare a organizzare i video.',
                ),
              ),
            )
          else
            Expanded(
              child: ReorderableListView.builder(
                itemCount: activeLists.length,
                onReorder: controller.reorderLists,
                itemBuilder: (context, index) {
                  final list = activeLists[index];
                  final name = list.fields['name'] as String? ?? 'Lista';
                  return Card(
                    key: ValueKey(list.id),
                    child: ListTile(
                      leading: ListIdentityIcon(
                        colorValue: list.fields['color'],
                        iconValue: list.fields['icon'] as String?,
                      ),
                      title: Text(name),
                      subtitle: Text(
                        '${list.total} video · ${list.unwatched} non guardati',
                      ),
                      trailing: const Icon(Icons.drag_handle),
                      onTap: () => onOpenList(list.id, name),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _AddLinkDialog extends StatefulWidget {
  const _AddLinkDialog();

  @override
  State<_AddLinkDialog> createState() => _AddLinkDialogState();
}

class _AddLinkDialogState extends State<_AddLinkDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Aggiungi un video'),
    content: TextField(
      controller: _text,
      autofocus: true,
      minLines: 1,
      maxLines: 4,
      decoration: const InputDecoration(
        labelText: 'Link YouTube o testo condiviso',
        hintText: 'https://youtu.be/…',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annulla'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _text.text),
        child: const Text('Aggiungi'),
      ),
    ],
  );
}

class ListEditorDialog extends StatefulWidget {
  const ListEditorDialog({super.key, this.initial, this.preset});

  final ListSummary? initial;
  final ListFormValue? preset;

  @override
  State<ListEditorDialog> createState() => _ListEditorDialogState();
}

class _ListEditorDialogState extends State<ListEditorDialog> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _color;
  late String _icon;
  String? _colorError;

  @override
  void initState() {
    super.initState();
    final fields = widget.initial?.fields ?? const <String, Object?>{};
    final preset = widget.preset;
    _name = TextEditingController(
      text: fields['name'] as String? ?? preset?.name ?? '',
    );
    _description = TextEditingController(
      text: fields['description'] as String? ?? preset?.description ?? '',
    );
    _color = TextEditingController(
      text: fields['color'] as String? ?? preset?.color ?? '#536B8E',
    );
    _icon = fields['icon'] as String? ?? preset?.icon ?? 'play_circle';
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _color.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(_color.text)) {
      setState(() => _colorError = 'Inserisci un colore esadecimale valido');
      return;
    }
    Navigator.pop(
      context,
      ListFormValue(
        name: name,
        description: _description.text.trim(),
        color: _color.text.toUpperCase(),
        icon: _icon,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.initial == null ? 'Crea lista' : 'Modifica lista'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Nome'),
            ),
            TextField(
              controller: _description,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Descrizione / tema',
              ),
            ),
            TextField(
              controller: _color,
              onChanged: (_) {
                if (_colorError != null) setState(() => _colorError = null);
              },
              decoration: InputDecoration(
                labelText: 'Colore esadecimale',
                helperText: 'Per esempio #536B8E',
                errorText: _colorError,
              ),
            ),
            DropdownButtonFormField<String>(
              initialValue: _icon,
              decoration: const InputDecoration(labelText: 'Icona'),
              items: [
                for (final entry in listIconChoices.entries)
                  DropdownMenuItem(
                    value: entry.key,
                    child: Row(
                      children: [
                        Icon(entry.value),
                        const SizedBox(width: 8),
                        Text(entry.key),
                      ],
                    ),
                  ),
                if (!listIconChoices.containsKey(_icon))
                  DropdownMenuItem(
                    value: _icon,
                    child: Text('Icona non riconosciuta: $_icon'),
                  ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _icon = value);
              },
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annulla'),
      ),
      FilledButton(onPressed: _save, child: const Text('Salva')),
    ],
  );
}

class ListFormValue {
  const ListFormValue({
    required this.name,
    required this.description,
    required this.color,
    required this.icon,
  });

  final String name;
  final String description;
  final String color;
  final String icon;
}
