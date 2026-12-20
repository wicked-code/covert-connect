import 'dart:io';

import 'package:covert_connect/di.dart';
import 'package:covert_connect/src/apps/apps.dart';
import 'package:covert_connect/src/rust/api/desktop_apps.dart';
import 'package:covert_connect/src/rust/api/service.dart';
import 'package:covert_connect/src/rust/frb_generated.dart';
import 'package:covert_connect/src/services/apps_info.dart';
import 'package:covert_connect/src/services/router_service.dart';
import 'package:covert_connect/src/widgets/app_icon_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _DesktopApi extends Fake implements RustLibApi {
  final paths = <String>[];
  final processPath = Platform.isWindows
      ? r'C:\Apps, Inc\sample.exe'
      : '/Applications/Sample.app/Contents/MacOS/sample';

  @override
  Future<List<RunningProcess>> crateApiDesktopAppsGetRunningProcesses() async => [
    RunningProcess(pid: 100, path: processPath),
    RunningProcess(pid: 101, path: processPath),
  ];

  @override
  Future<DesktopAppInfo> crateApiDesktopAppsGetDesktopAppInfo({required String path}) async {
    paths.add(path);
    if (path.contains('missing')) throw StateError('File unavailable');
    return DesktopAppInfo(executableName: Platform.isWindows ? 'sample.exe' : 'sample', displayName: 'Sample App');
  }
}

class _Router extends Fake implements RouterServiceBase {
  final apps = <String>[];

  @override
  Future<ClientStatus> getStatus() async => const ClientStatus(initialized: true, working: true, servers: []);

  @override
  Future<List<String>> getApps() async => apps;

  @override
  Future<void> setApp(String app, String serverHost) async => apps.add(app);
}

class _AppInfoStore extends Fake implements AppInfoService {
  final saved = <String, AppInfo>{};

  @override
  Future<void> setInfo(AppInfo info) async => saved[info.name] = info;

  @override
  AppInfo getInfo(String name) => saved[name] ?? AppInfo(name: name, displayName: name);
}

void main() {
  testWidgets('Only a confirmed route saves metadata and edited input drops the selected path', (tester) async {
    final api = _DesktopApi();
    RustLib.initMock(api: api);
    addTearDown(RustLib.dispose);
    final router = _Router();
    final store = _AppInfoStore();
    di.registerSingleton<RouterServiceBase>(router);
    di.registerSingleton<AppInfoService>(store);
    addTearDown(() => di.reset());
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AppsPage())));
    await tester.pumpAndSettle();

    Future<void> add(String value, {bool cancel = false}) async {
      await tester.enterText(find.byType(TextField), value);
      await tester.pump();
      await tester.tap(find.byWidgetPredicate((w) => w is AppIconButton && w.asset == 'assets/icons/plus.svg'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(cancel ? 'Cancel' : 'Select'));
      await tester.pumpAndSettle();
    }

    final path = Platform.isWindows ? r'C:\Program Files\Sample\sample.exe' : '/Applications/Sample.app';
    final executable = Platform.isWindows ? 'sample.exe' : 'sample';
    await add(path, cancel: true);
    expect(store.saved, isEmpty);
    expect(router.apps, isEmpty);

    await add('manual');
    expect(api.paths, [path]);
    expect(router.apps, ['manual']);
    expect(store.saved, isEmpty);

    await add(Platform.isWindows ? '"$path"' : '$path/');
    expect(api.paths, [path, path]);
    expect(router.apps.last, executable);
    expect(store.saved.keys, [executable]);
    expect(find.text('Sample App'), findsOneWidget);

    await add(Platform.isWindows ? r'C:\missing' : '/usr/bin/missing');
    expect(router.apps.last, 'missing');
    expect(store.saved.keys, [executable]);

    await tester.tap(find.byWidgetPredicate((w) => w is AppIconButton && w.asset == 'assets/icons/bullet-list.svg'));
    await tester.pumpAndSettle();
    expect(find.text(executable), findsOneWidget);
    await tester.tap(find.text(executable));
    await tester.pumpAndSettle();
    expect(api.paths.last, api.processPath);
    expect(find.text('Add application'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  }, skip: !Platform.isWindows && !Platform.isMacOS);
}
