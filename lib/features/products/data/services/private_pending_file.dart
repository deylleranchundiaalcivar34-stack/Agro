import 'dart:convert';
import 'dart:io';

/// Serializa los accesos y publica registros completos dentro del directorio excluido de respaldo.
class PrivatePendingFile {
  const PrivatePendingFile(this.directory, this.scope);

  final Future<Directory> Function() directory;
  final String scope;
  static Future<void> _queue = Future.value();

  Future<T> locked<T>(Future<T> Function(File file) task) {
    final work = _queue.then((_) async {
      final root = await directory();
      final path = '${root.path}/inventory_pending';
      await Directory(path).create(recursive: true);
      final name = base64Url.encode(utf8.encode(scope));
      final file = File('$path/$name.json');
      final lock = await File('$path/$name.lock').open(mode: FileMode.append);
      try {
        await lock.lock(FileLock.blockingExclusive);
        return await task(file);
      } finally {
        await lock.close();
      }
    });
    _queue = work.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return work;
  }

  static Future<void> writeNew(File file, Map<String, dynamic> data) async {
    if (await file.exists()) {
      throw StateError('Ya existe una operación pendiente.');
    }
    final temporary = File('${file.path}.tmp');
    try {
      await temporary.writeAsString(jsonEncode(data), flush: true);
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }
}
