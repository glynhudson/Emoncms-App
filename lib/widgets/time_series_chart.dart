import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../models/emoncms_feed.dart';

class ChartSeries {
  const ChartSeries({
    required this.label,
    required this.color,
    required this.points,
    this.tag = '',
    this.unit = '',
    this.filled = false,
    this.strokeWidth = 2.0,
  });

  final String label;
  final String tag;
  final Color color;
  final List<FeedPoint> points;
  final String unit;
  final bool filled;
  final double strokeWidth;

  /// Formats a feed display label, prefixing the feed tag (e.g. `emonpi: power1`)
  /// when [showTag] is enabled and [tag] is non-empty.
  static String formatLabel({
    required String name,
    String? tag,
    required bool showTag,
  }) {
    final cleanName = name.trim();
    final cleanTag = tag?.trim() ?? '';
    if (!showTag || cleanTag.isEmpty) return cleanName;
    if (cleanName.isEmpty) return cleanTag;
    if (cleanName.toLowerCase().startsWith('${cleanTag.toLowerCase()}:')) {
      return cleanName;
    }
    return '$cleanTag: $cleanName';
  }

  String displayLabel({required bool showTag}) =>
      formatLabel(name: label, tag: tag, showTag: showTag);
}

class TimeSeriesChart extends StatefulWidget {
  const TimeSeriesChart({
    super.key,
    required this.series,
    this.height = 240,
    this.emptyMessage = 'No data in selected time range',
    this.showLegend = true,
    this.alwaysShowLegend = false,
    this.showFeedTag = false,
  });

  final List<ChartSeries> series;
  final double height;
  final String emptyMessage;
  final bool showLegend;
  final bool alwaysShowLegend;
  final bool showFeedTag;

  static String formatTooltipLine(
    ChartSeries series,
    double value, {
    required bool showFeedTag,
  }) {
    final seriesLabel = series.displayLabel(showTag: showFeedTag);
    final valStr = '${_compactNum(value)}${series.unit.isNotEmpty ? ' ${series.unit}' : ''}';
    return '$seriesLabel: $valStr';
  }

  static String _compactNum(double v) {
    final abs = v.abs();
    if (abs >= 10000) return '${(v / 1000).toStringAsFixed(1)}k';
    if (abs >= 100) return v.toStringAsFixed(0);
    if (abs >= 10) return v.toStringAsFixed(1);
    return v.toStringAsFixed(2);
  }

  @override
  State<TimeSeriesChart> createState() => _TimeSeriesChartState();
}

class _TimeSeriesChartState extends State<TimeSeriesChart> {
  final Set<int> _hiddenIndices = {};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visibleSeries = <int, ChartSeries>{};
    for (var i = 0; i < widget.series.length; i++) {
      if (!_hiddenIndices.contains(i) && widget.series[i].points.isNotEmpty) {
        visibleSeries[i] = widget.series[i];
      }
    }

    double minX = double.infinity;
    double maxX = double.negativeInfinity;
    double minY = double.infinity;
    double maxY = double.negativeInfinity;

    for (final s in visibleSeries.values) {
      for (final p in s.points) {
        final x = p.timestampMs.toDouble();
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (p.value < minY) minY = p.value;
        if (p.value > maxY) maxY = p.value;
      }
    }

    final hasData = visibleSeries.isNotEmpty && minX.isFinite && maxX.isFinite && maxX > minX;

    if (hasData) {
      if ((maxY - minY).abs() < 0.001) {
        minY -= 1;
        maxY += 1;
      } else {
        final pad = (maxY - minY) * 0.08;
        minY = minY >= 0 ? math.max(0, minY - pad) : minY - pad;
        maxY += pad;
      }
    }

    final spanMs = hasData ? (maxX - minX) : 1.0;
    final dateFmt = spanMs > const Duration(hours: 36).inMilliseconds
        ? DateFormat('d MMM')
        : DateFormat('HH:mm');
    final tooltipFmt = DateFormat('d MMM HH:mm');
    final showLegendChips = widget.showLegend &&
        widget.series.isNotEmpty &&
        (widget.series.length > 1 || widget.alwaysShowLegend);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showLegendChips) ...[
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: List.generate(widget.series.length, (i) {
              final s = widget.series[i];
              final hidden = _hiddenIndices.contains(i);
              return FilterChip(
                selected: !hidden,
                visualDensity: VisualDensity.compact,
                avatar: CircleAvatar(
                  backgroundColor: hidden ? Colors.grey : s.color,
                  radius: 5,
                ),
                label: Text(
                  s.displayLabel(showTag: widget.showFeedTag),
                  style: TextStyle(
                    fontSize: 12,
                    decoration: hidden ? TextDecoration.lineThrough : null,
                  ),
                ),
                onSelected: (_) {
                  setState(() {
                    if (hidden) {
                      _hiddenIndices.remove(i);
                    } else {
                      _hiddenIndices.add(i);
                    }
                  });
                },
              );
            }),
          ),
          const SizedBox(height: 8),
        ],
        SizedBox(
          height: widget.height,
          child: !hasData
              ? Center(
                  child: Text(
                    widget.emptyMessage,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              : LineChart(
                  LineChartData(
                    minX: minX,
                    maxX: maxX,
                    minY: minY,
                    maxY: maxY,
                    clipData: const FlClipData.all(),
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: false,
                      getDrawingHorizontalLine: (_) => FlLine(
                        color: theme.colorScheme.outlineVariant.withValues(alpha: 0.28),
                        strokeWidth: 1,
                      ),
                    ),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 48,
                          getTitlesWidget: (value, meta) {
                            if (value == meta.min || value == meta.max) {
                              return const SizedBox.shrink();
                            }
                            return Text(
                              TimeSeriesChart._compactNum(value),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            );
                          },
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 26,
                          interval: (spanMs / 4).clamp(60000, double.infinity),
                          getTitlesWidget: (value, meta) {
                            if (value <= minX || value >= maxX) {
                              return const SizedBox.shrink();
                            }
                            final dt = DateTime.fromMillisecondsSinceEpoch(value.toInt());
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                dateFmt.format(dt),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    lineTouchData: LineTouchData(
                      touchTooltipData: LineTouchTooltipData(
                        getTooltipColor: (_) =>
                            theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.94),
                        getTooltipItems: (touchedSpots) {
                          final ordered = visibleSeries.values.toList();
                          return touchedSpots.map((spot) {
                            final s = ordered[spot.barIndex.clamp(0, ordered.length - 1)];
                            final dt = DateTime.fromMillisecondsSinceEpoch(spot.x.toInt());
                            final header =
                                spot == touchedSpots.first ? '${tooltipFmt.format(dt)}\n' : '';
                            final line = TimeSeriesChart.formatTooltipLine(
                              s,
                              spot.y,
                              showFeedTag: widget.showFeedTag,
                            );
                            return LineTooltipItem(
                              '$header$line',
                              TextStyle(
                                color: s.color,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            );
                          }).toList();
                        },
                      ),
                    ),
                    lineBarsData: visibleSeries.values.map((s) {
                      return LineChartBarData(
                        spots: s.points
                            .map((p) => FlSpot(p.timestampMs.toDouble(), p.value))
                            .toList(),
                        isCurved: false,
                        color: s.color,
                        barWidth: s.strokeWidth,
                        dotData: const FlDotData(show: false),
                        belowBarData: BarAreaData(
                          show: s.filled,
                          color: s.color.withValues(alpha: 0.18),
                        ),
                      );
                    }).toList(),
                  ),
                ),
        ),
      ],
    );
  }
}
