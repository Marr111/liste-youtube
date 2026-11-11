import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../core/journal.dart';
import '../data/database.dart';

class VideoBrowserPage extends StatefulWidget {
  const VideoBrowserPage({
    super.key,
    required this.controller,
    required this.title,
    this.listId,
    this.unassignedOnly = false,
  });

  final AppController controller;
  final String title;
  final String? listId;
  final bool unassignedOnly;

  @override
  State<VideoBrowserPage> createState() => _VideoBrowserPageState();
}

class _VideoBrowserPageState extends State<VideoBrowserPage> {
  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  final _selected = <String>{};
  List<VideoRecord> _videos = [];
  List<String> _channels = [];
  bool _loading = false;
  bool _hasMore = true;
  bool _reloadPending = false;
  int _queryGeneration = 0;
  bool? _watched;
  bool? _shorts;
  int? _durationBucket;
  String? _channel;
  String _order = 'recent';
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _load(reset: true);
    _loadChannels();
  }

  @override
  void didUpdateWidget(covariant VideoBrowserPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listId != widget.listId ||
        oldWidget.unassignedOnly != widget.unassignedOnly) {
      _load(reset: true);
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  Future<void> _loadChannels() async {
    final channels = await widget.controller.channels();
    if (mounted) setState(() => _channels = channels);
  }

  void _onScroll() {
    if (_scrollController.position.extentAfter < 360) _load();
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      _queryGeneration++;
      _videos = [];
      _hasMore = true;
      _selected.clear();
    }
    if (_loading) {
      if (reset) _reloadPending = true;
      return;
    }
    if (!reset && !_hasMore) return;
    final generation = _queryGeneration;
    setState(() => _loading = true);
    try {
      final page = await widget.controller.videosPage(
        offset: _videos.length,
        limit: 50,
        search: _searchController.text,
        listId: widget.listId,
        unassignedOnly: widget.unassignedOnly,
        watched: _watched,
        shorts: _shorts,
        durationBucket: _durationBucket,
        channel: _channel,
        order: _order,
      );
      if (!mounted || generation != _queryGeneration) return;
      setState(() {
        _videos.addAll(page);
        _hasMore = page.length == 50;
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        if (_reloadPending) {
          _reloadPending = false;
          unawaited(_load());
        }
      }
    }
  }

  void _changeFilter(VoidCallback change) {
    setState(change);
    _load(reset: true);
  }

  Future<void> _assignSelected() async {
    if (_selected.isEmpty) return;
    final listId = await showDialog<String?>(
      context: context,
      builder: (context) => _ChooseListScope(
        controller: widget.controller,
        child: const _ChooseListDialog(),
      ),
    );
    if (!mounted) return;
    for (final id in _selected.toList()) {
      await widget.controller.assignVideo(id, listId);
    }
    if (!mounted) return;
    _selected.clear();
    await _load(reset: true);
  }

  Future<bool> _confirmSwipe(
    VideoRecord video,
    DismissDirection direction,
  ) async {
    if (direction == DismissDirection.endToStart &&
        video.state['suggestions'] is! List) {
      return false;
    }
    final action = direction == DismissDirection.startToEnd
        ? 'Nascondere questo video?'
        : 'Assegnare il primo suggerimento?';
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(action),
            content: Text(video.video['title'] as String? ?? video.id),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Annulla'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Conferma'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _applySwipe(
    VideoRecord video,
    DismissDirection direction,
  ) async {
    if (direction == DismissDirection.startToEnd) {
      await widget.controller.setHidden(video.id, true);
    } else {
      final suggestions = video.state['suggestions'] as List<Object?>;
      final first = suggestions.first as Map<String, Object?>;
      await widget.controller.assignVideo(video.id, first['list_id'] as String);
    }
    await _load(reset: true);
  }

  Future<void> _surprise() async {
    final id = widget.listId;
    if (id == null) return;
    final video = await widget.controller.surprise(id);
    if (!mounted) return;
    if (video == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Non ci sono video non guardati in questa lista'),
        ),
      );
      return;
    }
    await _showDetails(video);
  }

  Future<void> _showDetails(VideoRecord video) async {
    await showDialog<void>(
      context: context,
      builder: (context) =>
          VideoDetailsDialog(controller: widget.controller, video: video),
    );
    if (mounted) await _load(reset: true);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              onChanged: (_) {
                _searchDebounce?.cancel();
                _searchDebounce = Timer(
                  const Duration(milliseconds: 300),
                  () => _load(reset: true),
                );
              },
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Cerca titolo o canale',
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Cancella ricerca',
                        onPressed: () {
                          _searchController.clear();
                          _load(reset: true);
                        },
                        icon: const Icon(Icons.clear),
                      ),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  PopupMenuButton<bool?>(
                    tooltip: 'Filtra per stato',
                    initialValue: _watched,
                    onSelected: (value) =>
                        _changeFilter(() => _watched = value),
                    itemBuilder: (context) => const [
                      PopupMenuItem(value: null, child: Text('Tutti')),
                      PopupMenuItem(value: false, child: Text('Non guardati')),
                      PopupMenuItem(value: true, child: Text('Guardati')),
                    ],
                    child: Chip(
                      avatar: const Icon(Icons.visibility_outlined, size: 18),
                      label: Text(
                        _watched == null
                            ? 'Stato'
                            : _watched!
                            ? 'Guardati'
                            : 'Non guardati',
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  PopupMenuButton<int?>(
                    tooltip: 'Filtra per durata',
                    initialValue: _durationBucket,
                    onSelected: (value) =>
                        _changeFilter(() => _durationBucket = value),
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: null,
                        child: Text('Tutte le durate'),
                      ),
                      PopupMenuItem(value: 0, child: Text('Meno di 10 min')),
                      PopupMenuItem(value: 1, child: Text('10–30 min')),
                      PopupMenuItem(value: 2, child: Text('30–60 min')),
                      PopupMenuItem(value: 3, child: Text('Più di 60 min')),
                    ],
                    child: Chip(
                      avatar: const Icon(Icons.schedule, size: 18),
                      label: Text(
                        _durationBucket == null
                            ? 'Durata'
                            : const [
                                '<10 min',
                                '10–30 min',
                                '30–60 min',
                                '>60 min',
                              ][_durationBucket!],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  PopupMenuButton<bool?>(
                    tooltip: 'Filtra Shorts',
                    initialValue: _shorts,
                    onSelected: (value) => _changeFilter(() => _shorts = value),
                    itemBuilder: (context) => const [
                      PopupMenuItem(value: null, child: Text('Shorts: tutti')),
                      PopupMenuItem(value: true, child: Text('Solo Shorts')),
                      PopupMenuItem(
                        value: false,
                        child: Text('Escludi Shorts'),
                      ),
                    ],
                    child: Chip(
                      avatar: const Icon(Icons.smartphone, size: 18),
                      label: Text(
                        _shorts == null
                            ? 'Shorts'
                            : _shorts!
                            ? 'Solo Shorts'
                            : 'No Shorts',
                      ),
                    ),
                  ),
                  if (_channels.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: PopupMenuButton<String?>(
                        tooltip: 'Filtra per canale',
                        initialValue: _channel,
                        onSelected: (value) =>
                            _changeFilter(() => _channel = value),
                        itemBuilder: (context) => [
                          const PopupMenuItem(
                            value: null,
                            child: Text('Tutti i canali'),
                          ),
                          for (final channel in _channels)
                            PopupMenuItem(value: channel, child: Text(channel)),
                        ],
                        child: Chip(
                          avatar: const Icon(Icons.person_outline, size: 18),
                          label: Text(_channel ?? 'Canale'),
                        ),
                      ),
                    ),
                  const SizedBox(width: 4),
                  PopupMenuButton<String>(
                    tooltip: 'Ordina',
                    initialValue: _order,
                    onSelected: (value) => _changeFilter(() => _order = value),
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: 'recent',
                        child: Text('Più recenti'),
                      ),
                      PopupMenuItem(value: 'oldest', child: Text('Più vecchi')),
                      PopupMenuItem(value: 'duration', child: Text('Durata')),
                      PopupMenuItem(value: 'channel', child: Text('Canale')),
                    ],
                    child: const Chip(
                      avatar: Icon(Icons.sort, size: 18),
                      label: Text('Ordina'),
                    ),
                  ),
                  if (widget.listId != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: ActionChip(
                        avatar: const Icon(Icons.shuffle, size: 18),
                        label: const Text('Sorprendimi'),
                        onPressed: _surprise,
                      ),
                    ),
                ],
              ),
            ),
            if (_selected.isNotEmpty)
              Row(
                children: [
                  Expanded(child: Text('${_selected.length} selezionati')),
                  TextButton(
                    onPressed: () => setState(_selected.clear),
                    child: const Text('Annulla'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _assignSelected,
                    icon: const Icon(Icons.drive_file_move_outline),
                    label: const Text('Sposta'),
                  ),
                ],
              ),
          ],
        ),
      ),
      Expanded(
        child: _videos.isEmpty && _loading
            ? const Center(child: CircularProgressIndicator())
            : _videos.isEmpty
            ? Center(
                child: Text(
                  widget.unassignedOnly
                      ? 'Non ci sono video da smistare.'
                      : 'Questa lista è vuota.',
                ),
              )
            : RefreshIndicator(
                onRefresh: () => _load(reset: true),
                child: ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                  itemCount: _videos.length + (_hasMore ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index >= _videos.length) {
                      return const Padding(
                        padding: EdgeInsets.all(20),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    final video = _videos[index];
                    final card = VideoCard(
                      video: video,
                      lists: widget.controller.listSummaries,
                      selected: _selected.contains(video.id),
                      onSelected: (selected) => setState(() {
                        if (selected) {
                          _selected.add(video.id);
                        } else {
                          _selected.remove(video.id);
                        }
                      }),
                      onAssign: (listId) async {
                        await widget.controller.assignVideo(video.id, listId);
                        await _load(reset: true);
                      },
                      onTap: () => _showDetails(video),
                    );
                    if (!widget.unassignedOnly) return card;
                    return Dismissible(
                      key: ValueKey(video.id),
                      direction: DismissDirection.horizontal,
                      confirmDismiss: (direction) =>
                          _confirmSwipe(video, direction),
                      onDismissed: (direction) => _applySwipe(video, direction),
                      background: Container(
                        color: Theme.of(context).colorScheme.errorContainer,
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.only(left: 20),
                        child: const Icon(Icons.visibility_off),
                      ),
                      secondaryBackground: Container(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 20),
                        child: const Icon(Icons.playlist_add_check),
                      ),
                      child: card,
                    );
                  },
                ),
              ),
      ),
    ],
  );
}

class VideoCard extends StatelessWidget {
  const VideoCard({
    super.key,
    required this.video,
    required this.lists,
    required this.selected,
    required this.onSelected,
    required this.onAssign,
    required this.onTap,
  });

  final VideoRecord video;
  final List<ListSummary> lists;
  final bool selected;
  final ValueChanged<bool> onSelected;
  final ValueChanged<String?> onAssign;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = video.video['title'] as String? ?? 'Video ${video.id}';
    final channel = video.video['channel_name'] as String? ?? 'Canale non noto';
    final suggestions = video.state['suggestions'];
    final suggestionList = suggestions is List
        ? suggestions.cast<Map<String, Object?>>()
        : const <Map<String, Object?>>[];
    final listNames = {for (final list in lists) list.id: list.fields['name']};
    final stateSource = video.state['source'];
    final score = video.state['score'];
    final duration = video.video['duration_s'];
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (selected)
                    Checkbox(
                      value: selected,
                      onChanged: (value) => onSelected(value ?? false),
                    )
                  else
                    const SizedBox(width: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 148,
                      height: 84,
                      child: CachedNetworkImage(
                        imageUrl: youtubeThumbnail(video.id),
                        fit: BoxFit.cover,
                        placeholder: (context, url) => ColoredBox(
                          color: colorScheme.surfaceContainerHighest,
                          child: const Icon(Icons.play_circle_outline),
                        ),
                        errorWidget: (context, url, error) => ColoredBox(
                          color: colorScheme.surfaceContainerHighest,
                          child: const Icon(Icons.play_circle_outline),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          channel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (duration is num)
                              Text(
                                _formatDuration(duration.toInt()),
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            if (video.video['is_short'] == true)
                              const _Tag(label: 'Shorts'),
                            if (stateSource == 'auto')
                              _Tag(
                                label: score is num
                                    ? 'Automatica · ${score.toStringAsFixed(2)}'
                                    : 'Automatica',
                              ),
                            if (stateSource == 'manual')
                              const _Tag(label: 'Manuale'),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (!selected)
                    IconButton(
                      tooltip: 'Seleziona',
                      onPressed: () => onSelected(true),
                      icon: const Icon(Icons.check_box_outline_blank),
                    ),
                ],
              ),
              if (suggestionList.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final suggestion in suggestionList.take(3))
                      ActionChip(
                        avatar: const Icon(Icons.auto_awesome, size: 16),
                        label: Text(
                          '${listNames[suggestion['list_id']] ?? 'Lista'} '
                          '· ${(suggestion['score'] as num).toStringAsFixed(2)}',
                        ),
                        onPressed: () =>
                            onAssign(suggestion['list_id'] as String),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Text(label, style: Theme.of(context).textTheme.labelSmall),
    ),
  );
}

class VideoDetailsDialog extends StatefulWidget {
  const VideoDetailsDialog({
    super.key,
    required this.controller,
    required this.video,
  });

  final AppController controller;
  final VideoRecord video;

  @override
  State<VideoDetailsDialog> createState() => _VideoDetailsDialogState();
}

class _VideoDetailsDialogState extends State<VideoDetailsDialog> {
  late String? _listId;
  late bool _watched;
  late bool _hidden;
  late final TextEditingController _note;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _listId = widget.video.state['list_id'] as String?;
    _watched = widget.video.state['watched'] == true;
    _hidden = widget.video.state['hidden'] == true;
    _note = TextEditingController(
      text: widget.video.state['note'] as String? ?? '',
    );
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<bool> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      return true;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Operazione non riuscita: $error')),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final saved = await _run(() async {
      await widget.controller.assignVideo(widget.video.id, _listId);
      await widget.controller.setWatched(widget.video.id, _watched);
      await widget.controller.setHidden(widget.video.id, _hidden);
      await widget.controller.setNote(widget.video.id, _note.text);
    });
    if (saved && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final video = widget.video;
    final source = video.state['source'] as String?;
    final score = video.state['score'];
    return AlertDialog(
      title: Text(video.video['title'] as String? ?? 'Video ${video.id}'),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(video.video['channel_name'] as String? ?? 'Canale non noto'),
              const SizedBox(height: 8),
              Text(
                source == 'auto'
                    ? 'Assegnazione automatica${score is num ? ' · ${score.toStringAsFixed(2)}' : ''}'
                    : source == 'manual'
                    ? 'Assegnazione manuale'
                    : 'Non assegnato',
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: _listId,
                decoration: const InputDecoration(labelText: 'Lista'),
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('Da smistare'),
                  ),
                  for (final list in widget.controller.listSummaries)
                    if (list.fields['archived'] != true)
                      DropdownMenuItem<String?>(
                        value: list.id,
                        child: Text(list.fields['name'] as String? ?? 'Lista'),
                      ),
                ],
                onChanged: (value) => setState(() => _listId = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Guardato'),
                value: _watched,
                onChanged: (value) => setState(() => _watched = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Nascosto'),
                value: _hidden,
                onChanged: (value) => setState(() => _hidden = value),
              ),
              TextField(
                controller: _note,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Nota'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Chiudi'),
        ),
        TextButton.icon(
          onPressed: _busy
              ? null
              : () => _run(() => widget.controller.openVideo(video)),
          icon: const Icon(Icons.open_in_new),
          label: const Text('Apri su YouTube'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text('Salva'),
        ),
      ],
    );
  }
}

class _ChooseListDialog extends StatelessWidget {
  const _ChooseListDialog();

  @override
  Widget build(BuildContext context) {
    final controller = _ChooseListScope.of(context);
    return SimpleDialog(
      title: const Text('Sposta i video selezionati'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, null),
          child: const Text('Da smistare'),
        ),
        for (final list in controller.listSummaries)
          if (list.fields['archived'] != true)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, list.id),
              child: Text(list.fields['name'] as String? ?? 'Lista'),
            ),
      ],
    );
  }
}

class _ChooseListScope extends InheritedWidget {
  const _ChooseListScope({required this.controller, required super.child});

  final AppController controller;

  static AppController of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_ChooseListScope>()!
      .controller;

  @override
  bool updateShouldNotify(_ChooseListScope oldWidget) =>
      controller != oldWidget.controller;
}

String _formatDuration(int seconds) {
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final remainder = seconds % 60;
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}';
  }
  return '$minutes:${remainder.toString().padLeft(2, '0')}';
}
