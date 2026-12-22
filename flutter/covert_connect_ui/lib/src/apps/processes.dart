import 'dart:io';

import 'package:collection/collection.dart';
import 'package:covert_connect/src/apps/widgets/app_list.dart';
import 'package:covert_connect/src/rust/api/desktop_apps.dart';
import 'package:covert_connect/src/widgets/app_icon_button.dart';
import 'package:covert_connect/src/widgets/input.dart';
import 'package:covert_connect/src/widgets/toast.dart';
import 'package:flutter/material.dart';

class ProcessPage extends StatefulWidget {
  const ProcessPage({super.key});

  @override
  State<ProcessPage> createState() => _ProcessPageState();
}

class _ProcessPageState extends State<ProcessPage> {
  List<RunningProcess> _apps = [];
  List<RunningProcess> _userApps = [];
  List<RunningProcess> get _visibleApps => _showSystem ? _apps : _userApps;
  List<RunningProcess> _filtered = [];
  final _appsDesktop = <String, DesktopAppInfo>{};
  bool _loadingInfo = false;

  final TextEditingController _inputController = TextEditingController();
  String get _inputValue => _inputController.text;

  bool _showSystem = false;

  Future<List<RunningProcess>> _getLinuxProcesses() async {
    final List<RunningProcess> results = [];
    final procDir = Directory('/proc');

    if (!procDir.existsSync()) return results;

    for (final entry in procDir.listSync()) {
      final pid = int.tryParse(entry.path.split('/').last);
      if (pid == null) continue;

      try {
        final path = Link('${entry.path}/exe').resolveSymbolicLinksSync();
        if (path.isNotEmpty) {
          results.add(RunningProcess(path: path, pid: pid));
        }
      } catch (_) {
        // Skip processes we can't read (permissions, kernel threads, etc.).
      }
    }
    return results;
  }

  Future<void> _loadProcesses() async {
    try {
      final processes = await (Platform.isLinux ? _getLinuxProcesses() : getRunningProcesses());
      if (!mounted) return;
      final seenPaths = <String>{};
      _apps = processes.where((app) => seenPaths.add(app.path)).toList();
      _userApps = _apps.where((app) => !_isSystemProcess(app.path)).toList();
    } catch (e) {
      if (mounted) Toast.error(context, caption: 'Could not list processes', text: e.toString());
      return;
    }
    _filterApps(_inputValue);
    _updateIfMounted();
    await _loadAppInfo();
  }

  Future<void> _loadAppInfo() async {
    if (_loadingInfo || (!Platform.isWindows && !Platform.isMacOS)) return;

    _loadingInfo = true;
    try {
      final apps = _visibleApps;
      final pending = apps.where((app) => !_appsDesktop.containsKey(app.path)).toList();
      for (final batch in pending.slices(16)) {
        await Future.wait(
          batch.map((app) async {
            try {
              _appsDesktop[app.path] = await getDesktopAppInfo(path: app.path);
            } catch (_) {
              // The desktop app info could not be retrieved. Continue without it.
            }
          }),
        );
        _filterApps(_inputValue);
        _updateIfMounted();
      }
    } finally {
      _loadingInfo = false;
    }
  }

  void _inputChanged(String inputValue) {
    _filterApps(_inputValue);
    _updateIfMounted();
  }

  static final _windowsDir = (Platform.environment['SystemRoot'] ?? r'C:\Windows').toLowerCase() + r'\';

  bool _isSystemProcess(String path) {
    if (Platform.isWindows) return path.toLowerCase().startsWith(_windowsDir);
    const dirs = ['/System/Library/', '/usr/libexec/', '/usr/lib/', '/lib/', '/usr/sbin/', '/sbin/'];
    return dirs.any(path.startsWith);
  }

  void _filterApps(String value) {
    if (value.isNotEmpty) {
      final lowerValue = value.toLowerCase();
      _filtered = _visibleApps.where((app) {
        final name = _appsDesktop[app.path]?.displayName;
        return (name?.toLowerCase().contains(lowerValue) ?? false) ||
            app.path.toLowerCase().contains(lowerValue) ||
            app.pid.toString().contains(value);
      }).toList();
    } else {
      _filtered = _visibleApps;
    }
  }

  void _selectApp(RunningProcess info) {
    Navigator.of(context).pop(info.path);
  }

  void _updateIfMounted() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    _loadProcesses();
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: EdgeInsets.all(8),
        child: Column(
          spacing: 8,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Input(
                      hint: "Type a name or PID to filter processes",
                      keyboardType: TextInputType.text,
                      controller: _inputController,
                      onChanged: _inputChanged,
                      icon: _inputValue.isNotEmpty
                          ? AppIconButton(
                              asset: "assets/icons/delete.svg",
                              assetColor: Colors.redAccent,
                              onPressed: () => setState(() {
                                _inputController.clear();
                                _filterApps("");
                              }),
                            )
                          : null,
                    ),
                  ),
                  AppIconButton(
                    asset: _showSystem ? "assets/icons/sys-proc-shown.svg" : "assets/icons/sys-proc-hidden.svg",
                    onPressed: () => setState(() {
                      if (_loadingInfo) return;
                      
                      _showSystem = !_showSystem;
                      _filterApps(_inputValue);
                      _loadAppInfo();
                    }),
                  ),
                ],
              ),
            ),
            Flexible(
              child: AppList(apps: _filtered, appsDesktop: _appsDesktop, onSelect: _selectApp),
            ),
          ],
        ),
      ),
    );
  }
}
