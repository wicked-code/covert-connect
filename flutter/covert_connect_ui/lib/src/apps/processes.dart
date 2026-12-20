import 'dart:io';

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
  List<RunningProcess> _filtered = [];

  final TextEditingController _inputController = TextEditingController();
  String get _inputValue => _inputController.text;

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
    } catch (e) {
      if (mounted) Toast.error(context, caption: 'Could not list processes', text: e.toString());
      return;
    }
    _filterApps(_inputValue);
    _updateIfMounted();
  }

  void _inputChanged(String inputValue) {
    _filterApps(_inputValue);
    _updateIfMounted();
  }

  void _filterApps(String value) {
    if (value.isNotEmpty) {
      final lowerValue = value.toLowerCase();
      _filtered = _apps
          .where((d) => d.path.toLowerCase().contains(lowerValue) || d.pid.toString().contains(value))
          .toList();
    } else {
      _filtered = _apps;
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
            Flexible(
              child: AppList(apps: _filtered, onSelect: _selectApp),
            ),
          ],
        ),
      ),
    );
  }
}
