import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Custom-painted live energy flow diagram for MyElectricFlow (Solar, Grid, Battery, Home).
class EnergyFlowDiagram extends StatelessWidget {
  const EnergyFlowDiagram({
    super.key,
    required this.solarWatts,
    required this.useWatts,
    required this.gridWatts,
    this.batteryWatts,
    this.batterySoc,
  });

  final double solarWatts;
  final double useWatts;

  /// Positive = importing from grid, Negative = exporting to grid.
  final double gridWatts;

  /// Positive = discharging to home, Negative = charging battery.
  final double? batteryWatts;
  final double? batterySoc;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasBattery = batteryWatts != null;
    final gridImporting = gridWatts >= 0;
    final batDischarging = (batteryWatts ?? 0) >= 0;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SizedBox(
          height: 250,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final h = constraints.maxHeight;
              final topCenter = Offset(w * 0.5, 42);
              final leftCenter = Offset(w * 0.18, h * 0.52);
              final rightCenter = Offset(w * 0.82, h * 0.52);
              final bottomCenter = Offset(w * 0.5, h - 42);
              final hubCenter = Offset(w * 0.5, h * 0.52);

              return Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _FlowLinesPainter(
                        solarPos: topCenter,
                        gridPos: leftCenter,
                        homePos: rightCenter,
                        batteryPos: bottomCenter,
                        hubPos: hubCenter,
                        solarWatts: solarWatts,
                        gridWatts: gridWatts,
                        useWatts: useWatts,
                        batteryWatts: batteryWatts,
                        idleColor: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                  // Center hub dot
                  Positioned(
                    left: hubCenter.dx - 7,
                    top: hubCenter.dy - 7,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFF44B3E2),
                          width: 2.5,
                        ),
                      ),
                    ),
                  ),
                  // Solar (Top)
                  _FlowNode(
                    center: topCenter,
                    icon: Icons.wb_sunny_rounded,
                    label: 'Solar',
                    value: '${solarWatts.round()} W',
                    color: const Color(0xFFFACC15),
                  ),
                  // Grid (Left)
                  _FlowNode(
                    center: leftCenter,
                    icon: Icons.electrical_services_rounded,
                    label: gridImporting ? 'Import' : 'Export',
                    value: '${gridWatts.abs().round()} W',
                    color: gridImporting
                        ? const Color(0xFFF87171)
                        : const Color(0xFF4ADE80),
                  ),
                  // Home Use (Right)
                  _FlowNode(
                    center: rightCenter,
                    icon: Icons.home_rounded,
                    label: 'Home',
                    value: '${useWatts.round()} W',
                    color: const Color(0xFF3399FF),
                  ),
                  // Battery (Bottom)
                  if (hasBattery)
                    _FlowNode(
                      center: bottomCenter,
                      icon: batDischarging
                          ? Icons.battery_charging_full_rounded
                          : Icons.battery_std_rounded,
                      label: batterySoc != null
                          ? 'Battery ${batterySoc!.round()}%'
                          : (batDischarging ? 'Discharging' : 'Charging'),
                      value: '${batteryWatts!.abs().round()} W',
                      color: const Color(0xFFA78BFA),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _FlowNode extends StatelessWidget {
  const _FlowNode({
    required this.center,
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final Offset center;
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const width = 104.0;
    const height = 74.0;
    return Positioned(
      left: center.dx - width / 2,
      top: center.dy - height / 2,
      width: width,
      height: height,
      child: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.7), width: 1.6),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.14),
              blurRadius: 10,
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(height: 2),
            Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: color,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FlowLinesPainter extends CustomPainter {
  const _FlowLinesPainter({
    required this.solarPos,
    required this.gridPos,
    required this.homePos,
    required this.batteryPos,
    required this.hubPos,
    required this.solarWatts,
    required this.gridWatts,
    required this.useWatts,
    required this.batteryWatts,
    required this.idleColor,
  });

  final Offset solarPos;
  final Offset gridPos;
  final Offset homePos;
  final Offset batteryPos;
  final Offset hubPos;
  final double solarWatts;
  final double gridWatts;
  final double useWatts;
  final double? batteryWatts;
  final Color idleColor;

  @override
  void paint(Canvas canvas, Size size) {
    // Solar -> Hub
    _drawFlow(
      canvas,
      from: solarPos,
      to: hubPos,
      watts: solarWatts,
      color: const Color(0xFFFACC15),
    );
    // Grid <-> Hub
    _drawFlow(
      canvas,
      from: gridWatts >= 0 ? gridPos : hubPos,
      to: gridWatts >= 0 ? hubPos : gridPos,
      watts: gridWatts.abs(),
      color: gridWatts >= 0 ? const Color(0xFFF87171) : const Color(0xFF4ADE80),
    );
    // Hub -> Home
    _drawFlow(
      canvas,
      from: hubPos,
      to: homePos,
      watts: useWatts,
      color: const Color(0xFF3399FF),
    );
    // Battery <-> Hub
    if (batteryWatts != null) {
      final discharging = batteryWatts! >= 0;
      _drawFlow(
        canvas,
        from: discharging ? batteryPos : hubPos,
        to: discharging ? hubPos : batteryPos,
        watts: batteryWatts!.abs(),
        color: const Color(0xFFA78BFA),
      );
    }
  }

  void _drawFlow(
    Canvas canvas, {
    required Offset from,
    required Offset to,
    required double watts,
    required Color color,
  }) {
    final active = watts > 5;
    final stroke = active ? (2.2 + (watts / 1500).clamp(0.0, 3.8)) : 1.6;
    final paint = Paint()
      ..color = active ? color.withValues(alpha: 0.85) : idleColor
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(from, to, paint);

    if (active) {
      final mid = Offset((from.dx + to.dx) / 2, (from.dy + to.dy) / 2);
      final angle = math.atan2(to.dy - from.dy, to.dx - from.dx);
      const arrowSize = 8.0;
      final path = Path()
        ..moveTo(mid.dx + arrowSize * math.cos(angle), mid.dy + arrowSize * math.sin(angle))
        ..lineTo(
          mid.dx - arrowSize * math.cos(angle - 0.55),
          mid.dy - arrowSize * math.sin(angle - 0.55),
        )
        ..lineTo(
          mid.dx - arrowSize * math.cos(angle + 0.55),
          mid.dy - arrowSize * math.sin(angle + 0.55),
        )
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _FlowLinesPainter oldDelegate) => true;
}
