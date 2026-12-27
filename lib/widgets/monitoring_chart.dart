import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../models/sensor_data.dart';
import '../theme/app_colors.dart';

enum MonitoringParam {
  air('air', 'Suhu udara', '°C', 20.0, 40.0, 1, 'dht22'),
  hum('hum', 'Kelembapan', '%', 35.0, 95.0, 0, 'dht22'),
  water('water', 'Suhu air', '°C', 20.0, 35.0, 1, 'ds18b20'),
  tds('tds', 'TDS', 'ppm', 0.0, 1000.0, 0, 'tds'),
  flow('flow', 'Flow', 'L/min', 0.0, 2.4, 2, 'flow');

  final String id;
  final String label;
  final String unit;
  final double minY;
  final double maxY;
  final int decimals;
  final String validityKey;

  const MonitoringParam(
    this.id,
    this.label,
    this.unit,
    this.minY,
    this.maxY,
    this.decimals,
    this.validityKey,
  );
}

enum MonitoringRange {
  range15m('15m', '15 menit', 1.0, '−15 mnt', '−7 mnt'),
  range1h('1h', '1 jam', 2.4, '−60 mnt', '−30 mnt'),
  range6h('6h', '6 jam', 5.5, '−6 jam', '−3 jam');

  final String id;
  final String label;
  final double scale;
  final String x0;
  final String x1;

  const MonitoringRange(
    this.id,
    this.label,
    this.scale,
    this.x0,
    this.x1,
  );
}

/// Komponen grafik interaktif lengkap pada halaman Monitoring.
/// Memungkinkan pergantian parameter sensor dan rentang waktu di Mode Simulasi,
/// serta menampilkan riwayat 20 titik riil saat terhubung ke Mode Backend API.
class MonitoringChart extends StatefulWidget {
  final HydroponicSnapshot currentSnapshot;
  final List<HydroponicSnapshot> remoteHistory;
  final bool isBackendMode;
  final bool hasTelemetryData;

  const MonitoringChart({
    super.key,
    required this.currentSnapshot,
    this.remoteHistory = const [],
    this.isBackendMode = false,
    this.hasTelemetryData = true,
  });

  @override
  State<MonitoringChart> createState() => _MonitoringChartState();
}

class _MonitoringChartState extends State<MonitoringChart> {
  MonitoringParam _selectedParam = MonitoringParam.flow;
  MonitoringRange _selectedRange = MonitoringRange.range15m;

  double _extractValue(HydroponicSnapshot snap, MonitoringParam param) {
    switch (param) {
      case MonitoringParam.air:
        return snap.airTemperatureC;
      case MonitoringParam.hum:
        return snap.humidityPercent;
      case MonitoringParam.water:
        return snap.waterTemperatureC;
      case MonitoringParam.tds:
        return widget.isBackendMode
            ? (snap.tdsRaw ?? 0).toDouble()
            : snap.tdsPpm;
      case MonitoringParam.flow:
        return snap.flowLpm;
    }
  }

  String get _selectedUnit =>
      (widget.isBackendMode && _selectedParam == MonitoringParam.tds)
      ? 'ADC'
      : _selectedParam.unit;

  /// Menghasilkan 30 titik data simulasi yang konsisten dan mulus mengikuti parameter & range.
  List<double> _generateSimulatedSeries(
      MonitoringParam param, MonitoringRange range) {
    const int count = 30;
    final List<double> result = [];
    final currentVal = _extractValue(widget.currentSnapshot, param);

    double base;
    double amplitude;
    double seedPhase;

    switch (param) {
      case MonitoringParam.air:
        base = 29.5;
        amplitude = 1.6;
        seedPhase = 0.3;
        break;
      case MonitoringParam.hum:
        base = 68.0;
        amplitude = 7.0;
        seedPhase = 1.7;
        break;
      case MonitoringParam.water:
        base = 26.8;
        amplitude = 1.2;
        seedPhase = 2.9;
        break;
      case MonitoringParam.tds:
        base = 650.0;
        amplitude = 70.0;
        seedPhase = 4.1;
        break;
      case MonitoringParam.flow:
        if (!widget.currentSnapshot.pumpOn || currentVal == 0.0) {
          return List.filled(count, 0.0);
        }
        base = 1.42;
        amplitude = 0.20;
        seedPhase = 5.3;
        break;
    }

    final k = range.scale;
    for (int i = 0; i < count - 1; i++) {
      final t = i.toDouble();
      final val = base +
          amplitude *
              (0.6 * math.sin(t * 0.17 * k + seedPhase) +
                  0.4 * math.sin(t * 0.53 + seedPhase * 2));
      result.add(val.clamp(param.minY, param.maxY));
    }
    result.add(currentVal);
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final bool isCurrentValid = widget.isBackendMode
        ? (widget.hasTelemetryData &&
              widget.currentSnapshot.isSensorValid(
                _selectedParam.validityKey,
              ) &&
              (_selectedParam != MonitoringParam.tds ||
                  widget.currentSnapshot.tdsRaw != null))
        : true;

    List<double> data;
    if (widget.isBackendMode) {
      data = widget.remoteHistory
          .where(
            (snap) =>
                snap.isSensorValid(_selectedParam.validityKey) &&
                (_selectedParam != MonitoringParam.tds || snap.tdsRaw != null),
          )
          .map((snap) => _extractValue(snap, _selectedParam))
          .toList();
    } else {
      data = _generateSimulatedSeries(_selectedParam, _selectedRange);
    }

    final bool hasChartPoints = data.isNotEmpty;
    final double currentVal = _extractValue(widget.currentSnapshot, _selectedParam);
    final double minVal = hasChartPoints ? data.reduce(math.min) : 0.0;
    final double maxVal = hasChartPoints ? data.reduce(math.max) : 0.0;
    final double avgVal =
        hasChartPoints ? data.reduce((a, b) => a + b) / data.length : 0.0;

    final String formattedCurrent = isCurrentValid
        ? currentVal.toStringAsFixed(_selectedParam.decimals).replaceAll('.', ',')
        : '--';
    final String formattedMin = hasChartPoints
        ? minVal.toStringAsFixed(_selectedParam.decimals).replaceAll('.', ',')
        : '--';
    final String formattedAvg = hasChartPoints
        ? avgVal.toStringAsFixed(_selectedParam.decimals).replaceAll('.', ',')
        : '--';
    final String formattedMax = hasChartPoints
        ? maxVal.toStringAsFixed(_selectedParam.decimals).replaceAll('.', ',')
        : '--';

    final double effectiveMinY = _selectedParam.minY;
    final double baseMaxY =
        (widget.isBackendMode && _selectedParam == MonitoringParam.tds)
        ? 4096.0
        : _selectedParam.maxY;
    final double effectiveMaxY = (_selectedParam == MonitoringParam.flow &&
            hasChartPoints &&
            maxVal > baseMaxY)
        ? (((maxVal * 1.15) / 2.0).ceil() * 2.0).clamp(2.4, 200.0)
        : (widget.isBackendMode &&
                  _selectedParam == MonitoringParam.tds &&
                  hasChartPoints)
              ? (((maxVal * 1.25) / 500.0).ceil() * 500.0).clamp(500.0, 4096.0)
              : baseMaxY;

    final spots = <FlSpot>[];
    for (int i = 0; i < data.length; i++) {
      final raw = data[i].isFinite ? data[i] : effectiveMinY;
      spots.add(FlSpot(i.toDouble(), raw.clamp(effectiveMinY, effectiveMaxY)));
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
          // Header grafik
          Text(
            'Grafik',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 2),
          Text(
            widget.isBackendMode
                ? '${data.length} titik terakhir'
                : 'Pilih parameter dan rentang waktu',
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 14),

          // Pilihan Parameter Chips (lebar mengikuti teks, tidak memenuhi layar)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: MonitoringParam.values.map((p) {
              final isSelected = p == _selectedParam;
              return Material(
                color: isSelected ? AppColors.primaryDark : AppColors.background,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(
                    color: isSelected
                        ? AppColors.primaryDark
                        : AppColors.cardBorder,
                    width: 1,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(() => _selectedParam = p),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Text(
                      p.label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color:
                            isSelected ? Colors.white : AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),

          // Segment Selector Rentang Waktu (khusus Mode Simulasi)
          if (!widget.isBackendMode) ...[
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: MonitoringRange.values.map((r) {
                  final isSelected = r == _selectedRange;
                  return Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _selectedRange = r),
                      child: Container(
                        height: 36,
                        decoration: BoxDecoration(
                          color: isSelected ? Colors.white : Colors.transparent,
                          borderRadius: BorderRadius.circular(9),
                          boxShadow: isSelected
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.06),
                                    blurRadius: 4,
                                    offset: const Offset(0, 1),
                                  ),
                                ]
                              : null,
                        ),
                        child: Center(
                          child: Text(
                            r.label,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: isSelected
                                  ? AppColors.textPrimary
                                  : AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Nilai saat ini dari parameter terpilih
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  _selectedParam.label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              RichText(
                text: TextSpan(
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  children: [
                    TextSpan(text: formattedCurrent),
                    TextSpan(
                      text: ' $_selectedUnit',
                      style: const TextStyle(
                        fontSize: 13,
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

          // LineChart Area atau Empty State
          SizedBox(
            height: 196,
            child: !hasChartPoints
                ? const Center(
                    child: Text(
                      'Belum ada data valid untuk parameter ini.',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.only(top: 8, right: 8),
                    child: LineChart(
                      LineChartData(
                        clipData: const FlClipData.none(),
                        minX: 0,
                        maxX: (data.length > 1) ? (data.length - 1).toDouble() : 1,
                        minY: effectiveMinY,
                        maxY: effectiveMaxY,
                        gridData: FlGridData(
                          show: true,
                          drawVerticalLine: false,
                          horizontalInterval:
                              (effectiveMaxY - effectiveMinY) / 2,
                          getDrawingHorizontalLine: (value) {
                            if (value == effectiveMinY) {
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
                              reservedSize: 38,
                              interval:
                                  (effectiveMaxY - effectiveMinY) / 2,
                              getTitlesWidget: (value, meta) {
                                final rounded = value.round();
                                return SideTitleWidget(
                                  meta: meta,
                                  space: 8,
                                  child: Text(
                                    rounded.toString(),
                                    textAlign: TextAlign.end,
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: AppColors.textSecondary,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 28,
                              interval:
                                  (data.length > 2) ? (data.length - 1) / 2 : 1,
                              getTitlesWidget: (value, meta) {
                                String? label;
                                if (value == 0) {
                                  label = widget.isBackendMode
                                      ? 'awal'
                                      : _selectedRange.x0;
                                } else if (value >= (data.length - 1) - 0.5) {
                                  label = 'sekarang';
                                } else if (!widget.isBackendMode) {
                                  label = _selectedRange.x1;
                                }
                                if (label == null) {
                                  return const SizedBox.shrink();
                                }
                                return SideTitleWidget(
                                  meta: meta,
                                  space: 8,
                                  fitInside:
                                      SideTitleFitInsideData.fromTitleMeta(
                                        meta,
                                        distanceFromEdge: 0,
                                      ),
                                  child: Text(
                                    label,
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        borderData: FlBorderData(show: false),
                        lineTouchData: LineTouchData(
                          enabled: true,
                          touchTooltipData: LineTouchTooltipData(
                            getTooltipItems: (touchedSpots) {
                              return touchedSpots.map((spot) {
                                return LineTooltipItem(
                                  '${spot.y.toStringAsFixed(_selectedParam.decimals)} $_selectedUnit',
                                  const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                );
                              }).toList();
                            },
                          ),
                        ),
                        lineBarsData: [
                          LineChartBarData(
                            spots: spots,
                            isCurved: true,
                            curveSmoothness: 0.25,
                            preventCurveOverShooting: true,
                            color: AppColors.primary,
                            barWidth: 2.2,
                            isStrokeCapRound: true,
                            dotData: FlDotData(
                              show: true,
                              checkToShowDot: (spot, barData) {
                                return spot.x == (data.length - 1);
                              },
                              getDotPainter: (spot, percent, barData, index) {
                                return FlDotCirclePainter(
                                  radius: 4.5,
                                  color: Colors.white,
                                  strokeWidth: 2.2,
                                  strokeColor: AppColors.primary,
                                );
                              },
                            ),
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
          ),
          const SizedBox(height: 16),

          // 3 Kartu Statistik (Minimum, Rata-rata, Maksimum)
          Row(
            children: [
              Expanded(
                child: _buildStatTile('Minimum', formattedMin),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildStatTile('Rata-rata', formattedAvg),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildStatTile('Maksimum', formattedMax),
              ),
            ],
          ),
          if (_footerNote() case final note?) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 15,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    note,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontSize: 12,
                      height: 16 / 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  String? _footerNote() {
    if (!widget.isBackendMode) {
      return 'Data simulasi lokal.';
    }
    if (!widget.hasTelemetryData) {
      return 'Menunggu data pertama dari ESP32.';
    }
    if (widget.currentSnapshot.isSimulated) {
      return 'ESP32 masih dalam mode simulasi.';
    }
    return null;
  }

  Widget _buildStatTile(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.divider, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
