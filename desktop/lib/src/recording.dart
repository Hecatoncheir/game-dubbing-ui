import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'audio.dart';
import 'theme.dart';

class Recording extends StatefulWidget {
  const Recording({
    required this.deck,
    required this.path,
    required this.title,
    required this.subtitle,
    this.highlighted = false,
    super.key,
  });
  final AudioDeck deck;
  final String path;
  final String title;
  final String subtitle;
  final bool highlighted;

  @override
  State<Recording> createState() => _RecordingState();
}

class _RecordingState extends State<Recording> {
  late Future<Waveform?> _waveform = Waveform.load(widget.path);

  @override
  void didUpdateWidget(Recording oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.path != oldWidget.path) _waveform = Waveform.load(widget.path);
  }

  Future<void> _play([int? offset]) async {
    try {
      await widget.deck.play(widget.path, seek: offset);
    } catch (error) {
      if (mounted) notice(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _waveform,
    builder: (context, snap) => ListenableBuilder(
      listenable: widget.deck,
      builder: (context, _) {
        final deck = widget.deck;
        final active = deck.path == widget.path;
        final playing = active && deck.playing;
        final rawDuration = snap.data?.duration ?? 0;
        final duration = active && deck.duration > 0
            ? deck.duration
            : rawDuration;
        final progress = !active || duration == 0
            ? 0.0
            : (deck.position / duration).clamp(0.0, 1.0);
        return Panel(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Row(
            children: [
              IconButton(
                tooltip: playing
                    ? 'Пауза'
                    : 'Слушать ${widget.title.toLowerCase()}',
                onPressed: _play,
                iconSize: 19,
                color: widget.highlighted ? orange : ink,
                icon: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                ),
                style: IconButton.styleFrom(backgroundColor: raised),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      widget.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: muted, fontSize: 10),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 7),
              SizedBox(
                width: 90,
                height: 32,
                child: Tooltip(
                  message: 'Перейти к моменту',
                  child: LayoutBuilder(
                    builder: (context, constraints) => GestureDetector(
                      onTapUp: duration > 0
                          ? (tap) => _play(
                              (duration *
                                      tap.localPosition.dx /
                                      constraints.maxWidth)
                                  .round()
                                  .clamp(0, math.max(0, duration - 1)),
                            )
                          : null,
                      child: CustomPaint(
                        painter: _WavePainter(snap.data?.peaks, progress),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 48,
                child: mono(
                  duration == 0
                      ? '—'
                      : '${((playing ? deck.position : duration) / 1000).toStringAsFixed(2)} с',
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _WavePainter extends CustomPainter {
  const _WavePainter(this.peaks, this.progress);
  final List<double>? peaks;
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final count = math.max(1, (size.width / 3.3).floor());
    final step = size.width / count;
    final brush = Paint();
    for (var i = 0; i < count; i++) {
      final peak = peaks == null
          ? 0.0
          : peaks![(i * peaks!.length / count).floor()];
      final height = math.max(2.0, peak * size.height * .76);
      brush.color = i / count < progress ? orange : const Color(0xff877962);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            i * step,
            (size.height - height) / 2,
            step * .50,
            height,
          ),
          const Radius.circular(1),
        ),
        brush,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter oldDelegate) =>
      oldDelegate.peaks != peaks || oldDelegate.progress != progress;
}
