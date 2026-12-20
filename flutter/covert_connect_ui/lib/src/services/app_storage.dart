import 'dart:io';

import 'package:covert_connect/src/utils/json_store.dart';
import 'package:path_provider/path_provider.dart';

class AppStorage {
  static late final JsonStore prefs;
  static final Map<String, JsonStore> _stores = {};

  static Future<void> init() async {
    prefs = await _initStore("preferences");
  }

  static Future<JsonStore> getStore(String name) async {
    if (_stores.containsKey(name)) {
      return _stores[name]!;
    }

    final store = await _initStore(name);
    _stores[name] = store;
    return store;
  }

  static Future<JsonStore> _initStore(String name) async {
    final dir = (await getApplicationSupportDirectory()).path;
    final sep = Platform.pathSeparator;

    return JsonStore.open('$dir$sep$name.json');
  }
}
