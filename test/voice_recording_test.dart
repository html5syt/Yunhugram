import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';
import 'package:yunhugram/features/messages/voice_segments.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  test('封装首段后续录，合并成功才删除原始片段', () async {
    final temp = await Directory.systemTemp.createTemp('voice-test-');
    final messenger = binding.defaultBinaryMessenger;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    const record = MethodChannel('com.llfbandit.record/messages');
    const voice = MethodChannel('yunhugram/voice');
    final segments = ChatVoiceSegments();
    addTearDown(() async {
      for (final channel in [paths, record, voice]) {
        messenger.setMockMethodCallHandler(channel, null);
      }
      await segments.clear();
      await temp.delete();
    });
    messenger.setMockMethodCallHandler(paths, (_) async => temp.path);
    final started = <String>[];
    messenger.setMockMethodCallHandler(record, (call) async {
      if (call.method == 'start') {
        final path = call.arguments['path'] as String;
        started.add(path);
        await File(path).writeAsString('录音片段');
      }
      return call.method == 'stop' ? started.last : null;
    });
    final recorder = AudioRecorder();
    addTearDown(recorder.dispose);
    await segments.start(recorder);
    expect(await segments.seal(recorder), started.single);
    await segments.start(recorder);
    messenger.setMockMethodCallHandler(voice, (call) async {
      expect(call.method, 'join');
      expect(call.arguments['previous'], started.first);
      expect(call.arguments['segment'], started.last);
      expect(await File(started.first).exists(), isTrue);
      expect(await File(started.last).exists(), isTrue);
      await File(call.arguments['output'] as String).writeAsString('合并录音');
      return null;
    });
    final output = await segments.seal(recorder);
    expect(output, segments.ready);
    expect(await File(output).exists(), isTrue);
    expect(await Future.wait(started.map((path) => File(path).exists())), [
      false,
      false,
    ]);
    await segments.clear();
    expect(await temp.list().isEmpty, isTrue);
  });
}
