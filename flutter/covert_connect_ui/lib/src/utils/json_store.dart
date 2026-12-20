import 'dart:convert';
import 'dart:developer';
import 'dart:io';

/// Key-value store kept in memory and persisted as a JSON file.
class JsonStore {
  JsonStore._(this._file, this._data);

  final File _file;
  final Map<String, dynamic> _data;

  Future<void> _lastWrite = Future.value();
  Future<void>? _scheduledWrite;

  static Future<JsonStore> open(String path) async {
    final file = File(path);
    final lastGood = File('$path.good');
    await file.parent.create(recursive: true);

    var data = await _tryLoad(file);
    if (data != null) {
      // If the main file is readable, update the last good copy.
      try {
        await file.copy(lastGood.path);
      } catch (e) {
        log('JsonStore: failed to update last good copy: $e');
      }
    } else {
      data = await _tryLoad(lastGood) ?? <String, dynamic>{};
    }

    return JsonStore._(file, data);
  }

  static Future<Map<String, dynamic>?> _tryLoad(File file) async {
    try {
      if (!await file.exists()) {
        return null;
      }

      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }

      log('JsonStore: unexpected content in ${file.path}, ignoring');
    } catch (e) {
      log('JsonStore: failed to load ${file.path}: $e');
    }
    return null;
  }

  T? read<T>(String key) {
    final value = _data[key];
    if (value is T) return value;
    if (value is num && T == double) return value.toDouble() as T;
    return null;
  }

  /// Writing `null` removes the key. [value] must be JSON-encodable.
  Future<void> write(String key, Object? value) {
    if (value == null) {
      _data.remove(key);
    } else {
      // Fail here instead of breaking every subsequent save.
      jsonEncode(value);
      _data[key] = value;
    }
    return _save();
  }

  Future<void> writeAll(Map<String, Object?> values) {
    jsonEncode(values);
    for (final MapEntry(:key, :value) in values.entries) {
      if (value == null) {
        _data.remove(key);
      } else {
        _data[key] = value;
      }
    }
    return _save();
  }

  /// Saves are serialized; writes made while a save is pending share it.
  Future<void> _save() {
    final scheduled = _scheduledWrite;
    if (scheduled != null) return scheduled;

    final next = _lastWrite.then((_) async {
      _scheduledWrite = null;
      await _file.writeAsString(jsonEncode(_data), flush: true);
    });

    _scheduledWrite = next;
    _lastWrite = next.catchError((Object e) => log('JsonStore: failed to save ${_file.path}: $e'));
    return next;
  }
}
