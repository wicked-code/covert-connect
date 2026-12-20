import 'dart:convert';
import 'dart:developer';
import 'dart:typed_data';

import 'package:covert_connect/src/services/app_storage.dart';
import 'package:covert_connect/src/utils/json_store.dart';

class AppInfo {
  Uint8List? icon;
  String name;
  String displayName;

  AppInfo({required this.name, required this.displayName, this.icon});

  factory AppInfo.fromJson(Map<String, dynamic> json) {
    final info = AppInfo(name: json['name'] as String, displayName: json['displayName'] as String);
    final icon = json['icon'];
    if (icon is String) {
      try {
        info.icon = base64Decode(icon);
      } on FormatException {
        // icon is optional
      }
    }
    return info;
  }

  Map<String, String?> toJson() => {
    'name': name,
    'displayName': displayName,
    'icon': icon == null ? null : base64Encode(icon!),
  };
}

class AppInfoService {
  static const _key = "app_info";

  final Map<String, AppInfo> _appsInfo = {};
  late final JsonStore _store;

  Future<void> init() async {
    try {
      _store = await AppStorage.getStore("apps_info");

      try {
        final jsonString = _store.read<String>(_key);
        if (jsonString == null || jsonString.isEmpty) return;

        final decoded = jsonDecode(jsonString);
        if (decoded is! Map<String, dynamic>) return;

        for (final MapEntry(:key, :value) in decoded.entries) {
          try {
            _appsInfo[key] = AppInfo.fromJson(value as Map<String, dynamic>);
          } catch (e) {
            log('AppInfoService: skipping broken entry "$key": $e');
          }
        }
      } catch (e) {
        log('Failed to initialize AppInfoService: $e');
      }
    } catch (e) {
      log('Failed to initialize AppInfoService: $e');
    }
  }

  AppInfo getInfo(String name) {
    return _appsInfo[name] ?? AppInfo(name: name, displayName: name);
  }

  Future<void> removeInfo(String name) async {
    _appsInfo.remove(name);
    await _save();
  }

  Future<void> setInfo(AppInfo info) async {
    _appsInfo[info.name] = info;
    await _save();
  }

  Future<void> setInfos(List<AppInfo> info) async {
    _appsInfo.addAll({for (var i in info) i.name: i});
    await _save();
  }

  Future<void> _save() async {
    final jsonMap = _appsInfo.map((key, value) => MapEntry(key, value.toJson()));
    await _store.write(_key, jsonEncode(jsonMap));
  }
}
