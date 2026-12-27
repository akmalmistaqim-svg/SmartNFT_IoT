import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Kartu grafik ringkas debit aliran di Beranda.
class MiniFlowChart extends StatelessWidget {
  final List<double> flowHistory;
  final double currentFlow;
  final VoidCallback onSeeMonitoring;
  final String subtitle;
  final bool hasData;

  const MiniFlowChart({
    super.key,
    required this.flowHistory,
    required this.currentFlow,
    required this.onSeeMonitoring,
    this.subtitle = 'Simulasi · tiap 3 dtk',
    this.hasData = true,
  });

  @override
  Widget build(BuildContext context) {
    final String formattedCurrent = hasData
        ? currentFlow.toStringAsFixed(2).replaceAll('.', ',')
        : '--';

    double maxFlow = 0.0;
    if (hasData && flowHistory.isNotEmpty) {
      for (final value in flowHistory) {
        if (value.isFinite && value > maxFlow) {
          maxFlow = value;
        }
      }
    }
    final double topTick = maxFlow <= 2.0
        ? 2.0
        : (((maxFlow * 1.15) / 2.0).ceil() * 2.0).clamp(2.0, 200.0);
    final double chartMaxY = maxFlow <= 2.0 ? 2.2 : topTick;
    final double yInterval = topTick / 2.0;

    final spots = <FlSpot>[];
    if (hasData && flowHistory.isNotEmpty) {
      for (int i = 0; i < flowHistory.length; i++) {
        final raw = flowHistory[i].isFinite ? flowHistory[i] : 0.0;
        spots.add(FlSpot(i.toDouble(), raw.clamp(0.0, chartMaxY)));
      }
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tren debit aliran',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              RichText(
                text: TextSpan(
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  children: [
                    TextSpan(text: formattedCurrent),
                    const TextSpan(
                      text: ' L/min',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 120,
            child: spots.isEmpty
                ? const Center(
                    child: Text(
                      'Belum ada data aliran',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  )
                : LineChart(
                    LineChartData(
                      clipData: const FlClipData.all(),
                      minX: 0,
                      maxX: (spots.length > 1)
                          ? (spots.length - 1).toDouble()
                          : 1,
                      minY: 0,
                      maxY: chartMaxY,
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: yInterval,
                        getDrawingHorizontalLine: (value) {
                          if (value == 0) {
                            return const FlLine(
                              color: AppColors.cardBorder,
                              strokeWidth: 1,
                            );
                          }
                          return const FlLine(
                            color: AppColors.divider,
                            strokeWidth: 1,
                            dashArray: [3, 4],
                          );
                        },
                      ),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: topTick >= 10 ? 32 : 26,
                            interval: yInterval,
                            getTitlesWidget: (value, meta) {
                              String text = '';
                              if (value.abs() < 0.01) {
                                text = '0';
                              } else if ((value - yInterval).abs() < 0.01 ||
                                  (value - topTick).abs() < 0.01) {
                                text = value
                                    .toStringAsFixed(topTick >= 10 ? 0 : 1)
                                    .replaceAll('.', ',');
                              }
                              return Text(
                                text,
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: AppColors.textSecondary,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              );
                            },
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 20,
                            interval: (spots.length > 1)
                                ? (spots.length - 1).toDouble()
                                : 1,
                            getTitlesWidget: (value, meta) {
                              if (value == 0) {
                                return Text(
                                  spots.length < 20 ? 'awal' : '−60 dtk',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: AppColors.textSecondary,
                                  ),
                                );
                              }
                              return const Text(
                                'sekarang',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: AppColors.textSecondary,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      borderData: FlBorderData(show: false),
                      lineTouchData: const LineTouchData(enabled: false),
                      lineBarsData: [
                        LineChartBarData(
                          spots: spots,
                          isCurved: true,
                          curveSmoothness: 0.22,
                          preventCurveOverShooting: true,
                          color: AppColors.primary,
                          barWidth: 2.0,
                          isStrokeCapRound: true,
                          dotData: const FlDotData(show: false),
                          belowBarData: BarAreaData(
                            show: true,
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                AppColors.primary.withValues(alpha: 0.14),
                                AppColors.primary.withValues(alpha: 0.0),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 12),
          const Divider(),
          const SizedBox(height: 6),
          InkWell(
            onTap: onSeeMonitoring,
            borderRadius: BorderRadius.circular(8),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Lihat Monitoring',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primaryDark,
                    ),
                  ),
                  SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: AppColors.primaryDark,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
