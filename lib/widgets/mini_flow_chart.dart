import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Kartu grafik ringkas debit aliran 60 detik terakhir di Beranda (PRD Bagian 7.1).
/// Juga mendukung tampilan riwayat titik dari backend lokal atau state belum ada data.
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
    this.subtitle = 'Data simulasi · 1 titik tiap 3 detik',
    this.hasData = true,
  });

  @override
  Widget build(BuildContext context) {
    final String formattedCurrent = hasData
        ? currentFlow.toStringAsFixed(2).replaceAll('.', ',')
        : '--';

    final spots = <FlSpot>[];
    if (hasData && flowHistory.isNotEmpty) {
      for (int i = 0; i < flowHistory.length; i++) {
        spots.add(FlSpot(i.toDouble(), flowHistory[i]));
      }
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header grafik
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Debit aliran',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 12,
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
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  children: [
                    TextSpan(text: formattedCurrent),
                    const TextSpan(
                      text: ' L/min',
                      style: TextStyle(
                        fontSize: 12,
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

          // Area Grafik LineChart atau Empty State
          SizedBox(
            height: 124,
            child: spots.isEmpty
                ? const Center(
                    child: Text(
                      'Belum ada data aliran untuk ditampilkan',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  )
                : LineChart(
                    LineChartData(
                      minX: 0,
                      maxX: (spots.length > 1)
                          ? (spots.length - 1).toDouble()
                          : 1,
                      minY: 0,
                      maxY: 2.2,
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: 1.0,
                        getDrawingHorizontalLine: (value) {
                          if (value == 0) {
                            return const FlLine(
                              color: AppColors.cardBorder,
                              strokeWidth: 1,
                            );
                          }
                          return const FlLine(
                            color: AppColors.cardBorder,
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
                            reservedSize: 28,
                            interval: 1.0,
                            getTitlesWidget: (value, meta) {
                              String text = '';
                              if (value == 2.0) text = '2,0';
                              if (value == 1.0) text = '1,0';
                              if (value == 0.0) text = '0';
                              return Text(
                                text,
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: AppColors.textSecondary,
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
                          curveSmoothness: 0.25,
                          color: AppColors.primary,
                          barWidth: 2.5,
                          isStrokeCapRound: true,
                          dotData: const FlDotData(show: false),
                          belowBarData: BarAreaData(
                            show: true,
                            color: AppColors.primarySoft,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 16),

          // Tombol Lihat Monitoring
          SizedBox(
            height: 48,
            child: OutlinedButton(
              onPressed: onSeeMonitoring,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primaryDark,
                side: const BorderSide(color: AppColors.secondary, width: 1.5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('Lihat Monitoring'),
                  SizedBox(width: 6),
                  Icon(Icons.chevron_right_rounded, size: 18),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
