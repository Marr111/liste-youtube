import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../data/sync_store.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _deviceName;
  late final TextEditingController _syncCommand;
  bool _exporting = false;
  bool _runningCommand = false;

  @override
  void initState() {
    super.initState();
    _deviceName = TextEditingController(text: widget.controller.deviceName);
    _syncCommand = TextEditingController(text: widget.controller.syncCommand);
  }

  @override
  void dispose() {
    _deviceName.dispose();
    _syncCommand.dispose();
    super.dispose();
  }

  Future<void> _exportBackup() async {
    setState(() => _exporting = true);
    try {
      final bytes = Uint8List.fromList(
        utf8.encode(await widget.controller.exportBackup()),
      );
      bool saved;
      if (Platform.isAndroid) {
        saved = await AndroidSafSyncStore.saveBackup(bytes);
      } else {
        final destination = await FilePicker.saveFile(
          dialogTitle: 'Esporta backup Liste YouTube',
          fileName: 'liste-youtube-backup.json',
          bytes: bytes,
          mimeType: 'application/json',
        );
        saved = destination != null;
      }
      if (mounted && saved) _message('Backup JSON esportato');
    } catch (error) {
      if (mounted) _message('Esportazione non riuscita: $error');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _runSyncCommand() async {
    setState(() => _runningCommand = true);
    try {
      final output = await widget.controller.runLinuxSyncCommand();
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Comando completato'),
            content: SelectableText(
              output.isEmpty ? 'Comando terminato senza output.' : output,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Chiudi'),
              ),
            ],
          ),
        );
      }
    } catch (error) {
      if (mounted) _message('Comando non riuscito: $error', isError: true);
    } finally {
      if (mounted) setState(() => _runningCommand = false);
    }
  }

  Future<void> _syncNow() async {
    try {
      await widget.controller.syncNow();
      if (mounted) {
        _message(
          'Lettura completata: ${widget.controller.lastAppliedOperations} operazioni applicate',
        );
      }
    } catch (error) {
      if (mounted) _message('Lettura non riuscita: $error', isError: true);
    }
  }

  void _message(String value, {bool isError = false}) {
    final messenger = ScaffoldMessenger.of(context);
    if (isError) messenger.removeCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(value),
        duration: Duration(seconds: isError ? 12 : 4),
        showCloseIcon: isError,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Dispositivo', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        TextField(
          controller: _deviceName,
          decoration: const InputDecoration(labelText: 'Nome visualizzato'),
          onSubmitted: controller.updateDeviceName,
        ),
        const SizedBox(height: 8),
        InputDecorator(
          decoration: const InputDecoration(labelText: 'ID dispositivo'),
          child: SelectableText(controller.deviceId),
        ),
        const SizedBox(height: 24),
        Text('Sincronizzazione', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: controller.chooseSyncFolder,
          icon: const Icon(Icons.folder_open),
          label: Text(
            controller.syncLocation == null
                ? 'Scegli cartella sincronizzata'
                : Platform.isAndroid
                ? 'Cambia cartella SAF'
                : 'Cambia cartella',
          ),
        ),
        if (controller.syncLocation != null) ...[
          const SizedBox(height: 4),
          SelectableText(
            Platform.isAndroid
                ? 'Cartella SAF autorizzata'
                : controller.syncLocation!,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: controller.isSyncing ? null : _syncNow,
          icon: controller.isSyncing
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.sync),
          label: const Text('Sincronizza ora'),
        ),
        const SizedBox(height: 8),
        Text(
          controller.lastSyncAt == null
              ? 'Ultima lettura: mai'
              : 'Ultima lettura: ${controller.lastSyncAt!.toLocal()}',
        ),
        Text(
          'Operazioni applicate nell’ultima lettura: ${controller.lastAppliedOperations}',
        ),
        Text(
          'Segmenti journal controllati nell’ultima lettura: ${controller.lastSyncSegments}',
        ),
        Text('File copiati nell’ultima lettura: ${controller.lastCopiedFiles}'),
        if (controller.lastError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              controller.lastError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (!Platform.isAndroid) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _syncCommand,
            decoration: const InputDecoration(
              labelText: 'Percorso comando di sync Linux',
              helperText:
                  'Eseguibile richiamato direttamente, senza shell. Lascia vuoto per usare solo la cartella locale.',
            ),
            onSubmitted: controller.updateSyncCommand,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _runningCommand || controller.syncCommand.isEmpty
                  ? null
                  : _runSyncCommand,
              icon: _runningCommand
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.play_arrow),
              label: const Text('Esegui comando configurato'),
            ),
          ),
        ],
        const SizedBox(height: 24),
        Text('Preferenze', style: Theme.of(context).textTheme.titleLarge),
        DropdownButtonFormField<ThemeMode>(
          initialValue: controller.themeMode,
          decoration: const InputDecoration(labelText: 'Tema'),
          items: const [
            DropdownMenuItem(value: ThemeMode.system, child: Text('Sistema')),
            DropdownMenuItem(value: ThemeMode.light, child: Text('Chiaro')),
            DropdownMenuItem(value: ThemeMode.dark, child: Text('Scuro')),
          ],
          onChanged: (value) {
            if (value != null) controller.updateTheme(value);
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Segna come guardato quando apro YouTube'),
          subtitle: const Text('Disattivato per impostazione predefinita'),
          value: controller.markWatchedOnOpen,
          onChanged: controller.updateMarkWatchedOnOpen,
        ),
        const SizedBox(height: 24),
        Text('Backup e privacy', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: _exporting ? null : _exportBackup,
          icon: _exporting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_alt),
          label: const Text('Esporta backup JSON'),
        ),
        const SizedBox(height: 8),
        const Text(
          'Database ed embedding restano locali. La sincronizzazione legge e scrive solo format.json, meta.json e journal JSONL; non sincronizza il database SQLite. Il backup esportato contiene operazioni del journal.',
        ),
      ],
    );
  }
}
