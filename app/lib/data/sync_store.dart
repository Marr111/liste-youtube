import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

abstract interface class SyncStore {
  Future<void> ensureRoot();
  Future<List<String>> listProtocolPaths();
  Future<Uint8List> readFile(String relativePath);
  Future<bool> writeImmutable(String relativePath, Uint8List bytes);
}

class FolderSyncStore implements SyncStore {
  FolderSyncStore(this.root);

  final Directory root;

  static Future<FolderSyncStore> privateRoot() async {
    final directory = await getApplicationSupportDirectory();
    return FolderSyncStore(Directory('${directory.path}/local-library'));
  }

  static Future<String?> chooseFolder() =>
      FilePicker.getDirectoryPath(dialogTitle: 'Scegli la cartella YTLibrary');

  @override
  Future<void> ensureRoot() async {
    if (await Link(root.path).exists()) {
      throw FileSystemException(
        'La cartella di sincronizzazione è un link',
        root.path,
      );
    }
    await root.create(recursive: true);
  }

  String _validatePath(String path) {
    if (!_isProtocolFile(path) ||
        path.startsWith('/') ||
        path
            .split('/')
            .any((part) => part.isEmpty || part == '.' || part == '..')) {
      throw FormatException(
        'Percorso di sincronizzazione non consentito: $path',
      );
    }
    return path.replaceAll('/', Platform.pathSeparator);
  }

  Future<File> _file(String relativePath, {bool createParent = false}) async {
    await ensureRoot();
    final safe = _validatePath(relativePath);
    final parts = safe.split(Platform.pathSeparator);
    final target = File('${root.path}${Platform.pathSeparator}$safe');
    final resolvedRoot = await root.resolveSymbolicLinks();
    var parent = root;
    for (final part in parts.take(parts.length - 1)) {
      parent = Directory('${parent.path}${Platform.pathSeparator}$part');
      if (await Link(parent.path).exists()) {
        throw FileSystemException(
          'I link simbolici non sono consentiti',
          parent.path,
        );
      }
      if (!await parent.exists()) {
        if (!createParent) {
          throw FileSystemException('Directory inesistente', parent.path);
        }
        await parent.create();
      }
      final resolvedParent = await parent.resolveSymbolicLinks();
      if (!resolvedParent.startsWith(
        '$resolvedRoot${Platform.pathSeparator}',
      )) {
        throw FileSystemException(
          'Percorso fuori dalla cartella scelta',
          parent.path,
        );
      }
    }
    if (await Link(target.path).exists()) {
      throw FileSystemException(
        'I link simbolici non sono consentiti',
        target.path,
      );
    }
    return target;
  }

  @override
  Future<List<String>> listProtocolPaths() async {
    await ensureRoot();
    final result = <String>[];
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is! File || entity.path.endsWith('.part')) continue;
      final path = entity.path
          .substring(root.path.length + 1)
          .replaceAll(Platform.pathSeparator, '/');
      if (_isProtocolFile(path)) result.add(path);
    }
    result.sort();
    return result;
  }

  @override
  Future<Uint8List> readFile(String relativePath) async {
    final file = await _file(relativePath);
    return Uint8List.fromList(await file.readAsBytes());
  }

  @override
  Future<bool> writeImmutable(String relativePath, Uint8List bytes) async {
    final file = await _file(relativePath, createParent: true);
    if (await file.exists()) return false;
    final part = File('${file.path}.part');
    if (await Link(part.path).exists()) {
      throw FileSystemException(
        'Il file temporaneo è un link simbolico',
        part.path,
      );
    }
    if (await part.exists()) {
      throw FileSystemException(
        'Esiste già un file temporaneo incompleto',
        part.path,
      );
    }
    await part.writeAsBytes(bytes, flush: true);
    await part.rename(file.path);
    return true;
  }
}

class AndroidSafSyncStore implements SyncStore {
  static const _channel = MethodChannel('it.marr111.liste_youtube/saf_sync');

  static Future<bool> chooseFolder() async =>
      await _channel.invokeMethod<bool>('chooseFolder') ?? false;

  static Future<String?> getSelectedFolderUri() =>
      _channel.invokeMethod<String>('getFolderUri');

  static Future<String?> consumeInitialSharedText() =>
      _channel.invokeMethod<String>('getInitialSharedText');

  static Future<bool> openYoutube(String url) async =>
      await _channel.invokeMethod<bool>('openYoutube', {'url': url}) ?? false;

  static Future<bool> saveBackup(Uint8List bytes) async =>
      await _channel.invokeMethod<bool>('saveBackup', {'bytes': bytes}) ??
      false;

  static void setSharedTextHandler(
    Future<void> Function(String text) onSharedText,
  ) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'sharedText' && call.arguments is String) {
        await onSharedText(call.arguments as String);
      }
    });
  }

  @override
  Future<void> ensureRoot() async {
    final uri = await _channel.invokeMethod<String>('getFolderUri');
    if (uri == null) {
      throw StateError(
        'Scegli prima una cartella tramite Accesso ai documenti',
      );
    }
  }

  @override
  Future<List<String>> listProtocolPaths() async {
    await ensureRoot();
    final paths = await _channel.invokeListMethod<String>('listProtocolPaths');
    return paths ?? const [];
  }

  @override
  Future<Uint8List> readFile(String relativePath) async {
    _validatePath(relativePath);
    final bytes = await _channel.invokeMethod<Uint8List>('readFile', {
      'path': relativePath,
    });
    if (bytes == null) {
      throw FileSystemException(
        'Impossibile leggere il file SAF',
        relativePath,
      );
    }
    return bytes;
  }

  @override
  Future<bool> writeImmutable(String relativePath, Uint8List bytes) async {
    _validatePath(relativePath);
    return await _channel.invokeMethod<bool>('writeImmutable', {
          'path': relativePath,
          'bytes': bytes,
        }) ??
        false;
  }
}

bool _isProtocolFile(String path) {
  if (path == 'format.json') return true;
  final parts = path.split('/');
  if (parts.length == 3 &&
      parts[0] == 'devices' &&
      RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(parts[1]) &&
      parts[2] == 'meta.json') {
    return true;
  }
  if (parts.length != 5 ||
      parts[0] != 'devices' ||
      !RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(parts[1]) ||
      parts[2] != 'journal' ||
      !RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(parts[3])) {
    return false;
  }
  return RegExp(r'^[0-7][0-9A-HJKMNP-TV-Z]{25}\.jsonl$').hasMatch(parts[4]);
}

void _validatePath(String path) {
  if (!_isProtocolFile(path) || path.split('/').contains('..')) {
    throw FormatException('Percorso di sincronizzazione non consentito: $path');
  }
}
