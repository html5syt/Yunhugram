import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';
import 'package:yunhugram/features/messages/voice/voice_draft.dart';
import 'package:yunhugram/features/messages/voice/voice_preview_strip.dart';
import 'package:yunhugram/features/messages/voice/voice_segments.dart';
import 'package:yunhugram/features/messages/voice/voice_waveform.dart';
import 'package:yunhugram/l10n/strings.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('拖动试听手柄只修改选区，至少保留一秒', (tester) async {
    final draft = ChatVoiceDraft(
      'voice.m4a',
      const Duration(seconds: 2),
      const [1, .5],
      () {},
    );
    addTearDown(draft.close);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: ChatVoicePreviewStrip(
            draft: draft,
            strings: const Strings(Locale('zh')),
            onDelete: () {},
          ),
        ),
      ),
    );
    final target = find.byWidgetPredicate(
      (w) => w is GestureDetector && w.onHorizontalDragUpdate != null,
    );
    final bounds = tester.getRect(target);
    await tester.dragFrom(
      Offset(bounds.left + 6, bounds.center.dy),
      Offset(bounds.width * .8, 0),
    );
    await tester.pump();
    expect(draft.left, .5);
    expect(draft.right, 1);
    expect(draft.selection, const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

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
    messenger.setMockMethodCallHandler(voice, (call) async {
      expect(call.method, 'trim');
      expect(call.arguments['previous'], output);
      expect(call.arguments['left'], .25);
      expect(call.arguments['right'], .75);
      await File(call.arguments['output'] as String).writeAsString('选区录音');
      return null;
    });
    final trimmed = await segments.trim(.25, .75);
    expect(trimmed, segments.ready);
    expect(await File(output).exists(), isFalse);
    expect(await File(trimmed).exists(), isTrue);
    await segments.clear();
    expect(await temp.list().isEmpty, isTrue);
  });

  test('从 MP4 stsz 帧大小表提取归一化语音波形', () {
    Uint8List box(String type, List<int> body) {
      final out = ByteData(8 + body.length);
      out.setUint32(0, 8 + body.length);
      for (var i = 0; i < 4; i++) {
        out.setUint8(4 + i, type.codeUnitAt(i));
      }
      final bytes = out.buffer.asUint8List();
      bytes.setRange(8, 8 + body.length, body);
      return bytes;
    }

    final frameSizes = [100, 120, 450, 900, 300, 150, 800, 200];
    final stszBody = ByteData(12 + frameSizes.length * 4)
      ..setUint32(4, 0)
      ..setUint32(8, frameSizes.length);
    for (var i = 0; i < frameSizes.length; i++) {
      stszBody.setUint32(12 + i * 4, frameSizes[i]);
    }
    final mp4 = box(
      'moov',
      box(
        'trak',
        box(
          'mdia',
          box(
            'minf',
            box('stbl', box('stsz', stszBody.buffer.asUint8List())),
          ),
        ),
      ),
    );
    final bars = VoiceWaveformCache.extractFromMp4Bytes(mp4, bars: 8);
    expect(bars, isNotNull);
    expect(bars!.length, 8);
    expect(bars[0], closeTo(0.0, 0.01));
    expect(bars[3], closeTo(1.0, 0.01));
    expect(bars[6], greaterThan(bars[5]));
  });
}
