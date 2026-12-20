import 'dart:convert';
import 'dart:io';

import 'package:covert_connect/src/utils/json_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('json_store_test');
    path = '${dir.path}${Platform.pathSeparator}prefs.json';
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test('good file stored after read without error', () async {
    final store = await JsonStore.open(path);
    await store.write('flag', true);
    await store.writeAll({'x': 10.0, 'y': 20.5});

    final reopened = await JsonStore.open(path);
    expect(reopened.read<bool>('flag'), isTrue);
    expect(reopened.read<double>('x'), 10.0);
    expect(reopened.read<double>('y'), 20.5);
    expect(File('$path.good').existsSync(), isTrue);
  });

  test('concurrent writes end with the latest state on disk', () async {
    final store = await JsonStore.open(path);
    await Future.wait([for (var i = 0; i < 20; i++) store.write('n', i)]);
    await store.write('n', null);
    await store.write('last', 'value');

    final reopened = await JsonStore.open(path);
    expect(reopened.read<int>('n'), isNull);
    expect(reopened.read<String>('last'), 'value');
  });

  test('corrupted file falls back to good file, then to empty', () async {
    File(path).writeAsStringSync('{"broken": ');
    File('$path.good').writeAsStringSync('{"k": "from tmp"}');
    expect((await JsonStore.open(path)).read<String>('k'), 'from tmp');

    File('$path.good').deleteSync();
    final store = await JsonStore.open(path);
    expect(store.read<String>('k'), isNull);

    await store.write('k', 'new');
    expect((await JsonStore.open(path)).read<String>('k'), 'new');
  });

  test('rejects non-encodable values without breaking later saves', () async {
    final store = await JsonStore.open(path);
    expect(() => store.write('bad', Object()), throwsA(isA<JsonUnsupportedObjectError>()));

    await store.write('good', 1);
    expect((await JsonStore.open(path)).read<int>('good'), 1);
  });

  test('read returns null for mismatched type and accepts int as double', () async {
    File(path).writeAsStringSync('{"w": 800, "s": "text"}');
    final store = await JsonStore.open(path);
    expect(store.read<double>('w'), 800.0);
    expect(store.read<bool>('s'), isNull);
  });
}
