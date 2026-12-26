import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as webrtc;
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../l10n/strings.dart';
import '../../ui/theme/theme.dart';
import 'live_controller.dart';
import 'live_models.dart';

/// 点击信号图标后叠加显示在视频画面右上角的实时流详细信息浮层（中英文翻译）。
class LiveStreamStatsOverlay extends StatefulWidget {
  const LiveStreamStatsOverlay({
    required this.controller,
    required this.participant,
    required this.strings,
    this.onClose,
    this.compact = false,
    super.key,
  });

  final LiveCallController controller;
  final LiveParticipant participant;
  final Strings strings;
  final VoidCallback? onClose;
  final bool compact;

  @override
  State<LiveStreamStatsOverlay> createState() => _LiveStreamStatsOverlayState();
}

class _LiveStreamStatsOverlayState extends State<LiveStreamStatsOverlay> {
  Timer? _timer;
  bool _loading = true;
  List<(String, String)> _rows = const [];

  int? _lastVideoBytes;
  double? _lastVideoTsMs;
  int? _lastAudioBytes;
  double? _lastAudioTsMs;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      unawaited(_refresh());
    });
  }

  @override
  void didUpdateWidget(covariant LiveStreamStatsOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.participant.id != widget.participant.id) {
      _lastVideoBytes = null;
      _lastVideoTsMs = null;
      _lastAudioBytes = null;
      _lastAudioTsMs = null;
      unawaited(_refresh());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<List<webrtc.StatsReport>> _getTrackStats(lk.Track? track) async {
    if (track == null) return const [];
    try {
      if (track is lk.RemoteTrack) {
        final r = track.receiver;
        if (r != null) return await r.getStats();
      } else if (track is lk.LocalTrack) {
        final s = track.sender;
        if (s != null) return await s.getStats();
      }
    } catch (_) {}
    return const [];
  }

  static num? _asNum(Object? v) {
    if (v is num) return v;
    if (v is String) return num.tryParse(v);
    return null;
  }

  static String _asStr(Object? v) => v == null ? '' : v.toString().trim();

  Future<void> _refresh() async {
    final p = widget.participant;
    final s = widget.strings;
    final vTrack = p.videoTrack;
    final aTrack = widget.controller.audioTrackForParticipant(p.id);
    final vStats = await _getTrackStats(vTrack);
    final aStats = await _getTrackStats(aTrack);
    if (!mounted) return;

    final rows = <(String, String)>[];

    // 解析视频流统计
    _parseRtpStats(
      reports: vStats,
      isVideo: true,
      isSelf: p.isSelf,
      strings: s,
      out: rows,
    );

    // 若为本地 RTMP 推流且 WebRTC 统计尚未就绪，补充 RTMP 实时信息
    if (rows.isEmpty && p.isSelf && widget.controller.rtmpHasVideoInput) {
      final r = widget.controller.currentRtmpRoom;
      if (r != null) {
        if (r.bitrateKbps > 0) {
          rows.add((s('liveStatsVideoTx'), '${r.bitrateKbps} kbps'));
        }
        if (r.codec.isNotEmpty) {
          rows.add((s('liveStatsVideoCodec'), r.codec));
        }
        if (r.width > 0 && r.height > 0) {
          rows.add((
            s('liveStatsVideoSize'),
            '${r.width}x${r.height} ${r.fps.toStringAsFixed(1)}fps',
          ));
        }
      }
    }

    // 解析音频流统计
    _parseRtpStats(
      reports: aStats,
      isVideo: false,
      isSelf: p.isSelf,
      strings: s,
      out: rows,
    );

    setState(() {
      _loading = false;
      _rows = rows;
    });
  }

  void _parseRtpStats({
    required List<webrtc.StatsReport> reports,
    required bool isVideo,
    required bool isSelf,
    required Strings strings,
    required List<(String, String)> out,
  }) {
    if (reports.isEmpty) return;
    final codecs = <String, Map<dynamic, dynamic>>{};
    webrtc.StatsReport? rtp;
    final targetType = isSelf ? 'outbound-rtp' : 'inbound-rtp';
    final kind = isVideo ? 'video' : 'audio';

    for (final r in reports) {
      if (r.type == 'codec') {
        codecs[r.id] = r.values;
      } else if (r.type == targetType) {
        final mediaKind = _asStr(r.values['kind']).isNotEmpty
            ? _asStr(r.values['kind'])
            : _asStr(r.values['mediaType']);
        if (mediaKind == kind || mediaKind.isEmpty) {
          rtp ??= r;
        }
      }
    }
    if (rtp == null) return;
    final v = rtp.values;

    // 计算码率 (kbps)
    final bytes = _asNum(isSelf ? v['bytesSent'] : v['bytesReceived'])?.toInt();
    final ts = rtp.timestamp;
    int? kbps;
    if (bytes != null) {
      if (isVideo) {
        if (_lastVideoBytes != null && _lastVideoTsMs != null) {
          final dt = (ts - _lastVideoTsMs!) / 1000.0;
          if (dt > 0.05 && bytes >= _lastVideoBytes!) {
            kbps = (((bytes - _lastVideoBytes!) * 8) / dt / 1000.0).round();
          }
        }
        _lastVideoBytes = bytes;
        _lastVideoTsMs = ts;
      } else {
        if (_lastAudioBytes != null && _lastAudioTsMs != null) {
          final dt = (ts - _lastAudioTsMs!) / 1000.0;
          if (dt > 0.05 && bytes >= _lastAudioBytes!) {
            kbps = (((bytes - _lastAudioBytes!) * 8) / dt / 1000.0).round();
          }
        }
        _lastAudioBytes = bytes;
        _lastAudioTsMs = ts;
      }
    }
    if (kbps != null) {
      out.add((
        strings(
          isVideo
              ? (isSelf ? 'liveStatsVideoTx' : 'liveStatsVideoRx')
              : (isSelf ? 'liveStatsAudioTx' : 'liveStatsAudioRx'),
        ),
        '$kbps kbps',
      ));
    }

    // 编码格式
    final codecId = _asStr(v['codecId']);
    final codec = codecs[codecId];
    if (codec != null) {
      final mime = _asStr(codec['mimeType']);
      final clock = _asNum(codec['clockRate'])?.toInt();
      final ch = _asNum(codec['channels'])?.toInt();
      final pt = _asNum(codec['payloadType'])?.toInt();
      final parts = <String>[
        if (mime.isNotEmpty) mime,
        if (clock != null) '${clock}hz',
        if (!isVideo && ch != null) '${ch}ch',
        if (pt != null) 'pt: $pt',
      ];
      if (parts.isNotEmpty) {
        out.add((
          strings(isVideo ? 'liveStatsVideoCodec' : 'liveStatsAudioCodec'),
          parts.join(', '),
        ));
      }
    }

    if (isVideo) {
      final w = _asNum(v['frameWidth'])?.toInt();
      final h = _asNum(v['frameHeight'])?.toInt();
      final fps = _asNum(v['framesPerSecond'])?.toDouble();
      if (w != null && h != null && w > 0 && h > 0) {
        final fpsPart = fps != null ? ' ${fps.toStringAsFixed(1)}fps' : '';
        out.add((strings('liveStatsVideoSize'), '${w}x$h$fpsPart'));
      }
      final jitter = _asNum(v['jitter'])?.toDouble();
      if (jitter != null) {
        out.add((strings('liveStatsVideoJitter'), '${jitter.toStringAsFixed(3)} s'));
      }
      final impl = _asStr(
        isSelf ? v['encoderImplementation'] : v['decoderImplementation'],
      );
      if (impl.isNotEmpty) {
        out.add((
          strings(isSelf ? 'liveStatsVideoEncoder' : 'liveStatsVideoDecoder'),
          impl,
        ));
      }
      if (isSelf) {
        final encoded = _asNum(v['framesEncoded'])?.toInt();
        if (encoded != null) {
          out.add((strings('liveStatsFramesEncoded'), '$encoded'));
        }
      } else {
        final received = _asNum(v['framesReceived'])?.toInt();
        final decoded = _asNum(v['framesDecoded'])?.toInt();
        final dropped = _asNum(v['framesDropped'])?.toInt();
        if (received != null) {
          out.add((strings('liveStatsFramesReceived'), '$received'));
        }
        if (decoded != null) {
          out.add((strings('liveStatsFramesDecoded'), '$decoded'));
        }
        if (dropped != null) {
          out.add((strings('liveStatsFramesDropped'), '$dropped'));
        }
      }
    } else {
      final jitter = _asNum(v['jitter'])?.toDouble();
      if (jitter != null) {
        out.add((strings('liveStatsAudioJitter'), '${jitter.toStringAsFixed(3)} s'));
      }
      if (isSelf) {
        final sent = _asNum(v['packetsSent'])?.toInt();
        if (sent != null) {
          out.add((strings('liveStatsAudioPacketsSent'), '$sent'));
        }
      } else {
        final lost = _asNum(v['packetsLost'])?.toInt();
        final recv = _asNum(v['packetsReceived'])?.toInt();
        if (lost != null) {
          out.add((strings('liveStatsAudioPacketsLost'), '$lost'));
        }
        if (recv != null) {
          out.add((strings('liveStatsAudioPacketsReceived'), '$recv'));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final fontSize = widget.compact ? 10.5 : 11.5;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onClose,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: widget.compact ? 250 : 320),
        child: DecoratedBox(
          key: ValueKey('live_stream_stats_${widget.participant.id}'),
          decoration: BoxDecoration(
            color: const Color(0xb80b1118),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0x28ffffff)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      s('liveStatsTitle'),
                      style: Tg.text(
                        fontSize,
                        color: const Color(0xff7ec8ff),
                        weight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '×',
                      style: Tg.text(
                        fontSize + 1,
                        color: const Color(0xaaeef3f8),
                        weight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                if (_loading)
                  Text(
                    s('liveStatsLoading'),
                    style: Tg.text(fontSize, color: const Color(0xccffffff)),
                  )
                else if (_rows.isEmpty)
                  Text(
                    s('liveStatsUnavailable'),
                    style: Tg.text(fontSize, color: const Color(0xccffffff)),
                  )
                else
                  for (final row in _rows)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        '${row.$1}: ${row.$2}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tg.text(
                          fontSize,
                          color: const Color(0xf0ffffff),
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
