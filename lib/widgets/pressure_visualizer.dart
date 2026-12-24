import 'package:flutter/material.dart';

/// Renders a lightweight real-time audio waveform using CustomPainter.
class WaveformPainter extends CustomPainter {
  WaveformPainter({
    required this.samples,
    required this.color,
    required this.isActive,
  });

  final List<double> samples;
  final Color color;
  final bool isActive;

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    final baselinePaint = Paint()
      ..color = color.withValues(alpha: 0.18)
      ..strokeWidth = 1.0;
    canvas.drawLine(
      Offset(0, centerY),
      Offset(size.width, centerY),
      baselinePaint,
    );

    if (samples.isEmpty) return;

    final wavePaint = Paint()
      ..color = isActive ? color : color.withValues(alpha: 0.45)
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final path = Path();
    final stepX = size.width / (samples.length - 1).clamp(1, 1000);
    for (var i = 0; i < samples.length; i++) {
      final x = i * stepX;
      final y = centerY - (samples[i].clamp(-1.0, 1.0) * (size.height * 0.42));
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, wavePaint);
  }

  @override
  bool shouldRepaint(covariant WaveformPainter oldDelegate) => true;
}

/// Displays Pen Down/Up status, pressure percentage, pressure bar, and waveform.
class PressureVisualizerCard extends StatelessWidget {
  const PressureVisualizerCard({
    super.key,
    required this.pressure,
    required this.isPenDown,
    required this.tierLabel,
    required this.waveform,
  });

  final double pressure;
  final bool isPenDown;
  final String tierLabel;
  final List<double> waveform;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final pct = (pressure * 100).round().clamp(0, 100);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _StatusBadge(isPenDown: isPenDown),
                const SizedBox(width: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    tierLabel,
                    style: theme.textTheme.labelMedium,
                  ),
                ),
                const Spacer(),
                Text(
                  '$pct%',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: isPenDown ? accent : theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: pressure.clamp(0.0, 1.0),
                minHeight: 14,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(
                  Color.lerp(accent, Colors.pinkAccent, pressure) ?? accent,
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 64,
              width: double.infinity,
              child: CustomPaint(
                painter: WaveformPainter(
                  samples: waveform,
                  color: accent,
                  isActive: isPenDown,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.isPenDown});

  final bool isPenDown;

  @override
  Widget build(BuildContext context) {
    final color = isPenDown ? Colors.greenAccent : Colors.grey;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            isPenDown ? 'Pen Down' : 'Pen Up',
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
