import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AudioDeck extends ChangeNotifier {
  final channel = const MethodChannel('game_dubbing_studio/audio');
  String? path;
  bool playing = false;
  int duration = 0;
  int position = 0;
  Timer? _timer;
  bool _querying = false;
  bool _disposed = false;
  Future<void> _actions = Future.value();

  Future<void> play(String file, {int? seek}) {
    final action = _actions.then((_) => _play(file, seek));
    _actions = action.then<void>((_) {}, onError: (Object _) {});
    return action;
  }

  Future<void> _play(String file, int? seek) async {
    if (_disposed) return;
    if (path == file && playing && seek == null) {
      await channel.invokeMethod<void>('pause');
      playing = false;
      _refresh();
      return;
    }
    if (path != file) {
      await channel.invokeMethod<void>('open', file);
      path = file;
      position = 0;
      duration = 0;
    }
    await channel.invokeMethod<void>(
      'play',
      seek ?? (duration > 0 && position >= duration - 20 ? 0 : null),
    );
    playing = true;
    _refresh();
    _timer ??= Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => _refresh(),
    );
  }

  Future<void> _refresh() async {
    if (_querying || _disposed || path == null) return;
    _querying = true;
    try {
      final data = await channel.invokeMapMethod<String, dynamic>('status');
      if (_disposed || data == null || path == null) return;
      duration = (data['duration'] as num?)?.toInt() ?? 0;
      position = (data['position'] as num?)?.toInt() ?? 0;
      playing = data['playing'] == true;
      if (!playing) {
        _timer?.cancel();
        _timer = null;
      }
      notifyListeners();
    } on PlatformException {
      _timer?.cancel();
      _timer = null;
      playing = false;
      if (!_disposed) notifyListeners();
    } finally {
      _querying = false;
    }
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    playing = false;
    path = null;
    position = duration = 0;
    _actions = _actions
        .then((_) async {
          await channel.invokeMethod<void>('stop');
        })
        .then<void>((_) {}, onError: (Object _) {});
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}

class Waveform {
  const Waveform(this.peaks, this.duration);
  final List<double> peaks;
  final int duration;

  static Future<Waveform?> load(String path) => compute(_load, path);

  static Waveform? _load(String path) {
    try {
      final file = File(path);
      if (file.lengthSync() > 32 << 20) return null;
      final bytes = file.readAsBytesSync();
      if (bytes.length < 44 ||
          String.fromCharCodes(bytes.sublist(8, 12)) != 'WAVE') {
        return null;
      }
      final data = ByteData.sublistView(bytes);
      var sound = 0, length = 0, frame = 0, sampleRate = 0;
      for (var i = 12; i + 8 <= bytes.length;) {
        final size = data.getUint32(i + 4, Endian.little);
        final start = i + 8;
        if (size > bytes.length - start) break;
        switch (String.fromCharCodes(bytes.sublist(i, i + 4))) {
          case 'fmt ':
            if (size < 16 || data.getUint16(start + 14, Endian.little) != 16) {
              return null;
            }
            frame = data.getUint16(start + 12, Endian.little);
            sampleRate = data.getUint32(start + 4, Endian.little);
          case 'data':
            sound = start;
            length = size;
        }
        i = start + size + size % 2;
      }
      if (sound == 0 || frame < 2 || sampleRate == 0 || length < frame) {
        return null;
      }
      final frames = length ~/ frame;
      const bars = 68;
      final peaks = List.generate(bars, (bar) {
        final from = bar * frames ~/ bars;
        final until = (bar + 1) * frames ~/ bars;
        var peak = 0;
        for (var i = from; i < until; i += math.max(1, (until - from) ~/ 140)) {
          peak = math.max(
            peak,
            data.getInt16(sound + i * frame, Endian.little).abs(),
          );
        }
        return peak.toDouble();
      });
      final max = peaks.fold(1.0, math.max);
      return Waveform(
        peaks.map((v) => math.pow(v / max, .73).toDouble()).toList(),
        frames * 1000 ~/ sampleRate,
      );
    } on FileSystemException {
      return null;
    }
  }
}
