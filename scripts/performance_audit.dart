// Reads Flutter FrameTiming events from a local profile build. No app data is
// changed: navigation and keyboard scenarios never submit a form.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  if (args.length != 3) {
    stderr.writeln(
      'dart scripts/performance_audit.dart <vm-service-url> '
      '<navigation|keyboard|idle> <output.json>',
    );
    exitCode = 64;
    return;
  }
  final service = Uri.parse(args[0]);
  final socket = await WebSocket.connect(
    service.replace(scheme: 'ws', path: '${service.path}ws').toString(),
  );
  final requests = <String, Completer<Map<String, dynamic>>>{};
  final frames = <Map<String, dynamic>>[];
  var sequence = 0;
  socket.listen((data) {
    final message = jsonDecode(data as String) as Map<String, dynamic>;
    final id = message['id']?.toString();
    if (id != null) requests.remove(id)?.complete(message);
    final event = message['params']?['event'];
    if (event?['extensionKind'] == 'Flutter.Frame') {
      frames.add(Map<String, dynamic>.from(event['extensionData'] as Map));
    }
  });
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) {
    final id = '${++sequence}';
    final response = Completer<Map<String, dynamic>>();
    requests[id] = response;
    socket.add(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        'params': ?params,
      }),
    );
    return response.future.timeout(const Duration(seconds: 10));
  }

  Future<void> adb(List<String> command) async {
    final result = await Process.run('adb', ['shell', ...command]);
    if (result.exitCode != 0) throw StateError('${result.stderr}');
  }

  Future<void> tap(int x, int y) => adb(['input', 'tap', '$x', '$y']);
  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));
  Future<List<Map<String, String>>> screen() async {
    await adb(['uiautomator', 'dump', '/sdcard/agro-benchmark.xml']);
    final result = await Process.run('adb', [
      'shell',
      'cat',
      '/sdcard/agro-benchmark.xml',
    ]);
    return RegExp(r'<node\b([^>]*)>')
        .allMatches('${result.stdout}')
        .map(
          (node) => {
            for (final attr in RegExp(
              r'([\w-]+)="([^"]*)"',
            ).allMatches(node[1]!))
              attr[1]!: attr[2]!
                  .replaceAll('&#10;', '\n')
                  .replaceAll('&amp;', '&'),
          },
        )
        .toList();
  }

  Map<String, String> destination(
    List<Map<String, String>> nodes,
    String label,
  ) => nodes.firstWhere(
    (node) =>
        node['clickable'] == 'true' &&
        (node['content-desc'] ?? '').split('\n').first == label,
    orElse: () => throw StateError(
      'Missing destination $label. Open the main modules first.',
    ),
  );
  Future<void> tapNode(Map<String, String> node) async {
    final coordinates = RegExp(r'\d+')
        .allMatches(node['bounds']!)
        .map((m) => int.parse(m[0]!))
        .toList();
    await tap(
      (coordinates[0] + coordinates[2]) ~/ 2,
      (coordinates[1] + coordinates[3]) ~/ 2,
    );
  }

  Future<void> requireSelected(String label) async {
    if (destination(await screen(), label)['selected'] != 'true') {
      throw StateError('Destination $label was not selected. Sample rejected.');
    }
  }

  Future<void> requireKeyboard(bool shown) async {
    final state = await Process.run('adb', [
      'shell',
      'dumpsys',
      'input_method',
    ]);
    if (!'${state.stdout}'.contains('mInputShown=$shown')) {
      throw StateError('Unexpected keyboard state. Sample rejected.');
    }
  }

  Future<void> checkForeground() async {
    final state = await Process.run('adb', [
      'shell',
      'dumpsys',
      'activity',
      'activities',
    ]);
    final resumed = '${state.stdout}'
        .split('\n')
        .where((line) => line.contains('topResumedActivity='))
        .join();
    if (!resumed.contains('com.agro.app.proyecto_agro')) {
      throw StateError(
        'Agro+ must remain in the foreground for a valid sample.',
      );
    }
  }

  await checkForeground();
  await requireKeyboard(false);
  final initialScreen = await screen();
  final navigationMode = await Process.run('adb', [
    'shell',
    'settings',
    'get',
    'secure',
    'navigation_mode',
  ]);
  Map<String, String>? home;
  Map<String, String>? catalogue;
  Map<String, String>? nameField;
  if (args[1] == 'navigation') {
    home = destination(initialScreen, 'Inicio');
    catalogue = destination(initialScreen, 'Comprar');
    await tapNode(catalogue);
    await wait(650);
    await requireSelected('Comprar');
    await tapNode(home);
    await wait(650);
    await requireSelected('Inicio');
  } else if (args[1] == 'keyboard') {
    nameField = initialScreen.firstWhere(
      (node) => node['hint'] == 'Nombre del producto',
      orElse: () =>
          throw StateError('Open the product creation form at its top.'),
    );
  }
  await rpc('streamListen', {'streamId': 'Extension'});
  await rpc('clearVMTimeline');
  Future<int> timestamp() async =>
      ((await rpc('getVMTimelineMicros'))['result']['timestamp']) as int;
  final startMicros = await timestamp();
  int? openingStart;
  int? openingEnd;
  int? typingStart;
  int? typingEnd;
  final watch = Stopwatch()..start();
  switch (args[1]) {
    case 'navigation':
      for (var cycle = 0; cycle < 6; cycle++) {
        await tapNode(catalogue!);
        await wait(650);
        await tapNode(home!);
        await wait(650);
        await checkForeground();
      }
    case 'keyboard':
      // Open the product form at its top before running.
      // Typing only changes the unsaved draft.
      openingStart = await timestamp();
      await tapNode(nameField!);
      await wait(650);
      openingEnd = await timestamp();
      await requireKeyboard(true);
      typingStart = await timestamp();
      await adb(['input', 'text', 'AgroAudit12345']);
      await wait(650);
      for (var cycle = 0; cycle < 4; cycle++) {
        await adb(['input', 'keyevent', 'KEYCODE_DEL']);
        await wait(100);
        await adb(['input', 'text', 'x']);
        await wait(100);
      }
      typingEnd = await timestamp();
    case 'idle':
      await wait(6000);
    default:
      throw ArgumentError('Unknown scenario ${args[1]}');
  }
  await wait(1200); // Flutter batches FrameTiming reports.
  final endMicros =
      ((await rpc('getVMTimelineMicros'))['result']['timestamp']) as int;
  await checkForeground();
  if (args[1] == 'navigation') await requireSelected('Inicio');
  if (args[1] == 'keyboard') {
    await requireKeyboard(true);
    if (!(await screen()).any(
      (node) =>
          node['class'] == 'android.widget.EditText' &&
          (node['text'] ?? '').contains('AgroAudit1234x'),
    )) {
      throw StateError(
        'The draft did not receive the expected text. Sample rejected.',
      );
    }
  }
  frames.removeWhere(
    (frame) =>
        (frame['startTime'] as int) < startMicros ||
        (frame['startTime'] as int) > endMicros,
  );
  if (frames.isEmpty && args[1] != 'idle') {
    throw StateError('No new FrameTiming events received. Sample rejected.');
  }
  final trace = (await rpc('getVMTimeline'))['result'];
  Map<String, Object> stats(String key, List<Map<String, dynamic>> sample) {
    final values = sample.map((f) => (f[key] as num).toDouble() / 1000).toList()
      ..sort();
    if (values.isEmpty) return {'count': 0};
    return {
      'count': values.length,
      'mean_ms': values.reduce((a, b) => a + b) / values.length,
      'p95_ms': values[(values.length * .95).ceil() - 1],
      'max_ms': values.last,
      'over_16_67_ms': values.where((v) => v > 1000 / 60).length,
    };
  }

  Map<String, Object> summarize(List<Map<String, dynamic>> sample) => {
    'build': stats('build', sample),
    'raster': stats('raster', sample),
    'slow_frames': sample
        .where(
          (frame) =>
              (frame['build'] as num) > 1000000 / 60 ||
              (frame['raster'] as num) > 1000000 / 60,
        )
        .length,
  };
  Map<String, Object> window(int start, int end) {
    final sample = frames.where((frame) {
      final time = frame['startTime'] as int;
      return time >= start && time <= end;
    }).toList();
    if (sample.isEmpty) throw StateError('No frames between $start and $end.');
    return {
      ...summarize(sample),
      'window_us': [start, end],
    };
  }

  final result = {
    'scenario': args[1],
    'elapsed_ms': watch.elapsedMilliseconds,
    'validation':
        'Foreground, destination selection or keyboard/draft text verified',
    'measurement_window_us': [startMicros, endMicros],
    'environment': 'Android emulator API 37, x86_64, 1080x2400, density 420',
    'navigation_mode': '${navigationMode.stdout}'.trim(),
    ...summarize(frames),
    if (openingStart != null) 'opening': window(openingStart, openingEnd!),
    if (typingStart != null) 'typing': window(typingStart, typingEnd!),
    'frames': frames,
  };
  await File(args[2])
      .writeAsString(const JsonEncoder.withIndent('  ').convert(result));
  await File(args[2].replaceFirst('.json', '-timeline.json'))
      .writeAsString(jsonEncode(trace));
  stdout.writeln(jsonEncode({...result}..remove('frames')));
  await socket.close();
}
