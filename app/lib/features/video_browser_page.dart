import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_controller.dart';
import '../core/journal.dart';
import '../data/database.dart';
import 'list_destination_dialog.dart';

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
  bool _includeHidden = false;
  int? _durationBucket;
  String? _channel;
  String _order = 'recent';
  Timer? _searchDebounce;
  VideoRecord? _activeVideo;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    _scrollController.addListener(_onScroll);
    _load(reset: true);
    _loadChannels();
  }

  @override
  void didUpdateWidget(covariant VideoBrowserPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listId != widget.listId ||
        oldWidget.unassignedOnly != widget.unassignedOnly) {
      _activeVideo = null;
      _load(reset: true);
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    _searchDebounce?.cancel();
    _searchController.dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey != LogicalKeyboardKey.keyA) return false;
    final keyboard = HardwareKeyboard.instance;
    final primaryModifier = keyboard.isControlPressed || keyboard.isMetaPressed;
    if (!primaryModifier || keyboard.isAltPressed || keyboard.isShiftPressed) {
      return false;
    }
    if (!mounted) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    if (_isEditableTextFocused()) return false;
    unawaited(_selectAllInSection());
    return true;
  }

  bool _isEditableTextFocused() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    if (focusContext.widget is EditableText) return true;
    return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  Future<void> _selectAllInSection() async {
    final generation = _queryGeneration;
    final ids = await widget.controller.videoIds(
      search: _searchController.text,
      listId: widget.listId,
      unassignedOnly: widget.unassignedOnly,
      watched: _watched,
      shorts: _shorts,
      durationBucket: _durationBucket,
      channel: _channel,
      includeHidden: _includeHidden,
    );
    if (!mounted || generation != _queryGeneration) return;
    setState(() {
      _selected
        ..clear()
        ..addAll(ids);
    });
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
        includeHidden: _includeHidden,
      );
      if (!mounted || generation != _queryGeneration) return;
      setState(() {
        _videos.addAll(page);
        _hasMore = page.length == 50;
        if (_activeVideo != null) {
          final updated = _videos
              .where((item) => item.id == _activeVideo!.id)
              .firstOrNull;
          _activeVideo = updated;
        }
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
    final destination = await showDialog<ListDestinationChoice>(
      context: context,
      builder: (context) =>
          ListDestinationDialog(lists: widget.controller.listSummaries),
    );
    if (!mounted || destination == null) return;
    await widget.controller.assignVideos(
      _selected.toList(),
      destination.listId,
    );
    if (!mounted) return;
    _selected.clear();
    await _load(reset: true);
  }

  Future<void> _deleteSelected() async {
    if (_selected.isEmpty) return;
    final count = _selected.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Eliminare $count video selezionati?'),
        content: const Text(
          'I video verranno rimossi dal catalogo locale e dai dispositivi sincronizzati, ma resteranno su YouTube.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    final ids = _selected.toList();
    await widget.controller.deleteVideos(ids);
    if (!mounted) return;
    if (_activeVideo != null && ids.contains(_activeVideo!.id)) {
      _activeVideo = null;
    }
    _selected.clear();
    await _load(reset: true);
    await _loadChannels();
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

  Future<void> _surprise(bool wideLayout) async {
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
    await _openDetails(video, wideLayout: wideLayout);
  }

  Future<void> _openDetails(
    VideoRecord video, {
    required bool wideLayout,
  }) async {
    if (wideLayout) {
      setState(() => _activeVideo = video);
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) =>
          VideoDetailsDialog(controller: widget.controller, video: video),
    );
    if (mounted) {
      await _load(reset: true);
      await _loadChannels();
    }
  }

  Widget _buildListPane({required bool wideLayout}) => Column(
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
                  FilterChip(
                    label: const Text('Includi nascosti'),
                    selected: _includeHidden,
                    onSelected: (value) =>
                        _changeFilter(() => _includeHidden = value),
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
                        onPressed: () => _surprise(wideLayout),
                      ),
                    ),
                ],
              ),
            ),
            if (_selected.isNotEmpty)
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text('${_selected.length} selezionati'),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton(
                          onPressed: () => setState(_selected.clear),
                          child: const Text('Annulla'),
                        ),
                        TextButton.icon(
                          onPressed: _deleteSelected,
                          style: TextButton.styleFrom(
                            foregroundColor: Theme.of(
                              context,
                            ).colorScheme.error,
                          ),
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('Elimina'),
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
                      highlighted: wideLayout && _activeVideo?.id == video.id,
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
                      onTap: () => _openDetails(video, wideLayout: wideLayout),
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

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wideLayout = constraints.maxWidth >= 760;
      final listPane = _buildListPane(wideLayout: wideLayout);
      if (!wideLayout) return listPane;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: listPane),
          const VerticalDivider(width: 1),
          SizedBox(
            width: 380,
            child: _activeVideo == null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Seleziona un video per vedere dettagli, note e azioni.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  )
                : VideoDetailPanel(
                    key: ValueKey(_activeVideo!.id),
                    controller: widget.controller,
                    video: _activeVideo!,
                    onChanged: () => _load(reset: true),
                    onDeleted: () async {
                      setState(() => _activeVideo = null);
                      await _load(reset: true);
                      await _loadChannels();
                    },
                    onClose: () => setState(() => _activeVideo = null),
                  ),
          ),
        ],
      );
    },
  );
}

class VideoCard extends StatelessWidget {
  const VideoCard({
    super.key,
    required this.video,
    required this.lists,
    required this.selected,
    this.highlighted = false,
    required this.onSelected,
    required this.onAssign,
    required this.onTap,
  });

  final VideoRecord video;
  final List<ListSummary> lists;
  final bool selected;
  final bool highlighted;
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
      color: highlighted ? colorScheme.secondaryContainer.withAlpha(90) : null,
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
                            if (video.state['hidden'] == true)
                              const _Tag(label: 'Nascosto'),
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
                  Tooltip(
                    message: selected ? 'Deseleziona' : 'Seleziona',
                    child: Checkbox(
                      value: selected,
                      onChanged: (value) => onSelected(value ?? false),
                    ),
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

class VideoDetailsDialog extends StatelessWidget {
  const VideoDetailsDialog({
    super.key,
    required this.controller,
    required this.video,
  });

  final AppController controller;
  final VideoRecord video;

  @override
  Widget build(BuildContext context) => Dialog(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520, maxHeight: 680),
      child: VideoDetailPanel(
        controller: controller,
        video: video,
        onChanged: () => Navigator.of(context).maybePop(),
        onClose: () => Navigator.of(context).maybePop(),
      ),
    ),
  );
}

class VideoDetailPanel extends StatefulWidget {
  const VideoDetailPanel({
    super.key,
    required this.controller,
    required this.video,
    required this.onChanged,
    this.onDeleted,
    this.onClose,
  });

  final AppController controller;
  final VideoRecord video;
  final FutureOr<void> Function() onChanged;
  final FutureOr<void> Function()? onDeleted;
  final VoidCallback? onClose;

  @override
  State<VideoDetailPanel> createState() => _VideoDetailPanelState();
}

class _VideoDetailPanelState extends State<VideoDetailPanel> {
  late String? _initialListId;
  late String? _listId;
  late bool _initialWatched;
  late bool _watched;
  late bool _initialHidden;
  late bool _hidden;
  late String _initialNote;
  late final TextEditingController _note;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _syncFromWidget(initial: true);
  }

  @override
  void didUpdateWidget(covariant VideoDetailPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.video.id != widget.video.id ||
        oldWidget.video.state != widget.video.state) {
      _syncFromWidget(initial: false);
    }
  }

  void _syncFromWidget({required bool initial}) {
    final rawListId = widget.video.state['list_id'] as String?;
    final knownIds = {
      for (final list in widget.controller.listSummaries) list.id,
    };
    final effectiveListId = rawListId != null && knownIds.contains(rawListId)
        ? rawListId
        : null;
    _initialListId = effectiveListId;
    _listId = effectiveListId;
    _initialWatched = widget.video.state['watched'] == true;
    _watched = _initialWatched;
    _initialHidden = widget.video.state['hidden'] == true;
    _hidden = _initialHidden;
    _initialNote = widget.video.state['note'] as String? ?? '';
    if (initial) {
      _note = TextEditingController(text: _initialNote);
    } else {
      _note.text = _initialNote;
    }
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
        ScaffoldMessenger.of(context)
          ..removeCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Operazione non riuscita: $error'),
              duration: const Duration(seconds: 12),
              showCloseIcon: true,
            ),
          );
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmAutomatic() async {
    final targetListId = _listId;
    if (targetListId == null) return;
    final ok = await _run(
      () => widget.controller.assignVideo(widget.video.id, targetListId),
    );
    if (ok && mounted) await widget.onChanged();
  }

  Future<void> _save() async {
    final noteText = _note.text;
    final listChanged = _listId != _initialListId;
    final watchedChanged = _watched != _initialWatched;
    final hiddenChanged = _hidden != _initialHidden;
    final noteChanged = noteText != _initialNote;
    final saved = await _run(
      () => widget.controller.updateVideoDetails(
        widget.video.id,
        updateAssignment: listChanged,
        listId: _listId,
        watched: watchedChanged ? _watched : null,
        hidden: hiddenChanged ? _hidden : null,
        updateNote: noteChanged,
        note: noteText,
      ),
    );
    if (saved && mounted) await widget.onChanged();
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminare il video?'),
        content: const Text(
          'Il video verrà rimosso dal catalogo locale e dai dispositivi sincronizzati, ma resterà su YouTube.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    final deleted = await _run(
      () => widget.controller.deleteVideo(widget.video.id),
    );
    if (deleted && mounted) {
      if (widget.onDeleted != null) {
        await widget.onDeleted!();
      } else {
        await widget.onChanged();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final video = widget.video;
    final source = video.state['source'] as String?;
    final score = video.state['score'];
    final description = video.video['description_snippet'] as String?;
    final activeLists = widget.controller.listSummaries
        .where((list) => list.fields['archived'] != true)
        .toList();
    final archivedSelected = _listId == null
        ? null
        : widget.controller.listSummaries
              .where(
                (list) => list.id == _listId && list.fields['archived'] == true,
              )
              .firstOrNull;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  video.video['title'] as String? ?? 'Video ${video.id}',
                  style: theme.textTheme.titleLarge,
                ),
              ),
              if (widget.onClose != null)
                IconButton(
                  tooltip: 'Chiudi dettaglio',
                  onPressed: _busy ? null : widget.onClose,
                  icon: const Icon(Icons.close),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: CachedNetworkImage(
                        imageUrl: youtubeThumbnail(video.id),
                        fit: BoxFit.cover,
                        placeholder: (context, url) => ColoredBox(
                          color: theme.colorScheme.surfaceContainerHighest,
                          child: const Icon(Icons.play_circle_outline),
                        ),
                        errorWidget: (context, url, error) => ColoredBox(
                          color: theme.colorScheme.surfaceContainerHighest,
                          child: const Icon(Icons.play_circle_outline),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    video.video['channel_name'] as String? ?? 'Canale non noto',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _Tag(
                        label: source == 'auto'
                            ? 'Assegnazione automatica${score is num ? ' · ${score.toStringAsFixed(2)}' : ''}'
                            : source == 'manual'
                            ? 'Assegnazione manuale'
                            : 'Non assegnato',
                      ),
                      if (source == 'auto' && _initialListId != null)
                        FilledButton.tonalIcon(
                          onPressed: _busy ? null : _confirmAutomatic,
                          icon: const Icon(Icons.verified_outlined, size: 18),
                          label: const Text('Conferma'),
                        ),
                    ],
                  ),
                  if (description != null && description.trim().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      description.trim(),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    key: ValueKey('list-select-${video.id}-$_listId'),
                    initialValue: _listId,
                    decoration: const InputDecoration(labelText: 'Lista'),
                    items: [
                      const DropdownMenuItem(
                        value: null,
                        child: Text('Da smistare'),
                      ),
                      for (final list in activeLists)
                        DropdownMenuItem<String?>(
                          value: list.id,
                          child: Text(list.fields['name'] as String? ?? 'Lista'),
                        ),
                      if (archivedSelected != null)
                        DropdownMenuItem<String?>(
                          value: archivedSelected.id,
                          child: Text(
                            '${archivedSelected.fields['name'] as String? ?? 'Lista'} (archiviata)',
                          ),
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
                    maxLines: 4,
                    decoration: const InputDecoration(labelText: 'Nota'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton.icon(
                onPressed: _busy ? null : _delete,
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Elimina'),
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
          ),
        ],
      ),
    );
  }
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
