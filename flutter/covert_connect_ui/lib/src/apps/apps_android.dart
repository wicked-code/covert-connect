import 'package:covert_connect/src/widgets/app_icon_button.dart';
import 'package:covert_connect/src/widgets/button.dart';
import 'package:covert_connect/src/widgets/input.dart';
import 'package:flutter/material.dart';
import 'package:installed_apps/installed_apps.dart';
import 'package:covert_connect/src/apps/widgets/app_list_android.dart';

class AppsAndroidPage extends StatefulWidget {
  const AppsAndroidPage({super.key});

  @override
  State<AppsAndroidPage> createState() => _AndroidAppsPageState();
}

class _AndroidAppsPageState extends State<AppsAndroidPage> {
  List<AppInfo> _apps = [];
  List<AppInfo> _filtered = [];
  final List<AppInfo> _selected = [];

  final TextEditingController _inputController = TextEditingController();
  String get _inputValue => _inputController.text;

  bool _showSystem = false;
  bool _loading = false;

  Future<void> _loadProcesses() async {
    if (_loading) return;

    _loading = true;
    try {
      _apps = await InstalledApps.getInstalledApps(withIcon: false, excludeSystemApps: !_showSystem);
    } finally {
      _loading = false;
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
          .where((a) => a.name.toLowerCase().contains(lowerValue) || a.packageName.toLowerCase().contains(lowerValue))
          .toList();
    } else {
      _filtered = _apps;
    }
  }

  void _toggleApp(AppInfo info) {
    if (!_selected.contains(info)) {
      _selected.add(info);
    } else {
      _selected.remove(info);
    }
    _updateIfMounted();
  }

  void _back() {
    Navigator.of(context).pop();
  }

  void _select() {
    Navigator.of(context).pop(_selected.map((a) => a.packageName).toList());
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
      body: SafeArea(
        bottom: false,
        child: Padding(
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
                        hint: "Type a name to filter apps",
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
                        if (_loading) return;

                        _showSystem = !_showSystem;
                        _loadProcesses();
                      }),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: AppListAndroid(apps: _filtered, selected: _selected, onSelect: _toggleApp),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Button(label: "Cancel", onTap: _back),
                  Button(label: "Select", onTap: _selected.isNotEmpty ? _select : null, primary: true),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
