import 'package:flutter/material.dart';

import '../models/sensor_data.dart';
import '../theme/app_colors.dart';

/// Kartu kontrol pompa air (mendukung Mode Simulasi Offline maupun Mode Backend API).
/// Pada Mode Backend API, menampilkan status perintah dan acknowledgement/status
/// relay aktual dari ESP32 (`pending`, `command_received`, `hardware_not_connected`, dll).
class PumpControlCard extends StatelessWidget {
  final bool pumpOn;
  final double flowLpm;
  final VoidCallback onToggle;
  final bool isBackendMode;
  final PumpDeviceState? pumpDeviceState;
  final bool? desiredPumpOn;
  final bool isSendingCommand;
  final bool isPumpAckPending;
  final bool isPumpAckTimedOut;
  final bool isSimulatedAck;

  const PumpControlCard({
    super.key,
    required this.pumpOn,
    required this.flowLpm,
    required this.onToggle,
    this.isBackendMode = false,
    this.pumpDeviceState,
    this.desiredPumpOn,
    this.isSendingCommand = false,
    this.isPumpAckPending = false,
    this.isPumpAckTimedOut = false,
    this.isSimulatedAck = false,
  });

  @override
  Widget build(BuildContext context) {
    final String pumpLabel = pumpOn ? 'Pompa ON' : 'Pompa OFF';
    final Color iconBg = pumpOn ? AppColors.primary : AppColors.chipInactive;
    final Color iconFg = pumpOn ? Colors.white : AppColors.textSecondary;

    final String flowState = (pumpOn && flowLpm > 0.05)
        ? 'Terdeteksi'
        : 'Berhenti';
    final String formattedFlow = flowLpm
        .toStringAsFixed(2)
        .replaceAll('.', ',');

    // Badge header pojok kanan atas kartu
    final _AckVisual ackVisual = _resolveAckVisual();

    // Tampilan ON/OFF mengikuti state aktual terkonfirmasi, bukan target command.
    final bool controlIsOn = pumpOn;
    final bool commandBlocked = isSendingCommand || isPumpAckPending;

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
          // Header kontrol pompa
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Center(
                  child: Icon(
                    Icons.power_settings_new_rounded,
                    color: iconFg,
                    size: 26,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'KONTROL POMPA',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      pumpLabel,
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontSize: 22, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              Container(
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: ackVisual.pillBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Center(
                  child: Text(
                    ackVisual.pillText,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: ackVisual.pillFg,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Sub-kartu ringkasan debit & aliran
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isBackendMode ? 'Debit terukur' : 'Debit simulasi',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$formattedFlow L/min',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Aliran',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        flowState,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: (pumpOn && flowLpm > 0.05)
                              ? AppColors.primary
                              : AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          // Panel konfirmasi / acknowledgement perangkat saat menggunakan Mode Backend API
          if (isBackendMode || isSimulatedAck) ...[
            const SizedBox(height: 12),
            _buildBackendAckPanel(ackVisual),
          ],

          const SizedBox(height: 16),

          // Tombol aksi ON/OFF (52dp height)
          SizedBox(
            height: 52,
            child: controlIsOn
                ? OutlinedButton.icon(
                    onPressed: commandBlocked ? null : onToggle,
                    icon: isSendingCommand
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(
                            Icons.power_settings_new_rounded,
                            size: 20,
                          ),
                    label: Text(
                      isSendingCommand
                          ? 'Mengirim...'
                          : isPumpAckPending
                          ? 'Menunggu respons...'
                          : 'Matikan Pompa',
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.dangerText,
                      backgroundColor: Colors.white,
                      side: const BorderSide(
                        color: AppColors.dangerBorder,
                        width: 1.5,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                : ElevatedButton.icon(
                    onPressed: commandBlocked ? null : onToggle,
                    icon: isSendingCommand
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(
                            Icons.power_settings_new_rounded,
                            size: 20,
                          ),
                    label: Text(
                      isSendingCommand
                          ? 'Mengirim...'
                          : isPumpAckPending
                          ? 'Menunggu respons...'
                          : 'Nyalakan Pompa',
                    ),
                    style: ElevatedButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: AppColors.primary,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 12),

          // Keterangan singkat hanya saat benar-benar diperlukan
          if (_footerText() case final note?) ...[
            const SizedBox(height: 10),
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

  Widget _buildBackendAckPanel(_AckVisual ackVisual) {
    final state = pumpDeviceState ?? PumpDeviceState.idle();
    final String statusTitle;
    if (isPumpAckTimedOut && state.ackStatus == 'pending') {
      statusTitle = 'Alat belum merespons';
    } else {
      statusTitle = switch (state.ackStatus) {
        'pending' => 'Menunggu respons alat...',
        'command_received' => 'Terkonfirmasi oleh alat',
        'hardware_not_connected' => 'Relay belum terpasang',
        'timeout' => 'Tidak ada respons alat',
        'superseded' => 'Digantikan perintah baru',
        'idle' => 'Siap dikontrol',
        _ => state.ackStatus,
      };
    }

    final String detailText;
    if (state.actualPumpOn != null) {
      detailText = 'Relay aktual: ${state.actualPumpOn! ? 'ON' : 'OFF'}';
    } else if (state.ackStatus == 'timeout') {
      detailText = 'Status alat terbaru: ${pumpOn ? 'ON' : 'OFF'}';
    } else if (state.hasCommand) {
      detailText = 'Perintah: ${state.desiredPumpState}';
    } else {
      detailText = 'Belum ada perintah';
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ackVisual.boxBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ackVisual.boxBorder, width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(ackVisual.icon, size: 16, color: ackVisual.pillFg),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  statusTitle,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: ackVisual.pillFg,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detailText,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String? _footerText() {
    if (isSimulatedAck && isPumpAckTimedOut) {
      return 'Simulasi timeout — status pompa tidak berubah.';
    }
    if (isSimulatedAck) {
      return 'Simulasi menunggu respons selama 10 detik.';
    }
    if (!isBackendMode) {
      return 'Mode simulasi — tidak terhubung ke pompa fisik.';
    }
    if (isPumpAckTimedOut) {
      return 'Coba lagi saat alat kembali online.';
    }
    return null;
  }

  _AckVisual _resolveAckVisual() {
    if (!isBackendMode && !isSimulatedAck) {
      return _AckVisual(
        pillText: 'Simulasi',
        pillBg: pumpOn ? AppColors.primarySoft : AppColors.chipInactive,
        pillFg: pumpOn ? AppColors.primaryDark : AppColors.textSecondary,
        boxBg: AppColors.background,
        boxBorder: AppColors.cardBorder,
        icon: Icons.science_rounded,
      );
    }

    final ack = pumpDeviceState?.ackStatus ?? 'idle';
    if (isPumpAckTimedOut && ack == 'pending') {
      return const _AckVisual(
        pillText: 'Timeout',
        pillBg: AppColors.dangerBg,
        pillFg: AppColors.dangerText,
        boxBg: AppColors.dangerBg,
        boxBorder: AppColors.danger,
        icon: Icons.timer_off_rounded,
      );
    }
    switch (ack) {
      case 'pending':
        return const _AckVisual(
          pillText: 'Menunggu',
          pillBg: AppColors.warningBg,
          pillFg: AppColors.warningText,
          boxBg: AppColors.warningCardBg,
          boxBorder: AppColors.warning,
          icon: Icons.hourglass_top_rounded,
        );
      case 'hardware_not_connected':
        return const _AckVisual(
          pillText: 'Belum terpasang',
          pillBg: AppColors.warningBg,
          pillFg: AppColors.warningText,
          boxBg: AppColors.warningCardBg,
          boxBorder: AppColors.warning,
          icon: Icons.usb_off_rounded,
        );
      case 'command_received':
        return _AckVisual(
          pillText: 'Terkonfirmasi',
          pillBg: pumpOn ? AppColors.primarySoft : AppColors.chipInactive,
          pillFg: pumpOn ? AppColors.primaryDark : AppColors.textPrimary,
          boxBg: AppColors.primarySoft,
          boxBorder: AppColors.secondary,
          icon: Icons.check_circle_rounded,
        );
      case 'timeout':
        return const _AckVisual(
          pillText: 'Timeout',
          pillBg: AppColors.dangerBg,
          pillFg: AppColors.dangerText,
          boxBg: AppColors.dangerBg,
          boxBorder: AppColors.danger,
          icon: Icons.timer_off_rounded,
        );
      case 'superseded':
        return const _AckVisual(
          pillText: 'Diganti',
          pillBg: AppColors.chipInactive,
          pillFg: AppColors.textSecondary,
          boxBg: AppColors.background,
          boxBorder: AppColors.cardBorder,
          icon: Icons.swap_horiz_rounded,
        );
      case 'idle':
        return const _AckVisual(
          pillText: 'Siaga',
          pillBg: AppColors.chipInactive,
          pillFg: AppColors.textSecondary,
          boxBg: AppColors.background,
          boxBorder: AppColors.cardBorder,
          icon: Icons.shield_outlined,
        );
      default:
        return _AckVisual(
          pillText: ack,
          pillBg: AppColors.chipInactive,
          pillFg: AppColors.textPrimary,
          boxBg: AppColors.background,
          boxBorder: AppColors.cardBorder,
          icon: Icons.info_outline_rounded,
        );
    }
  }
}

class _AckVisual {
  final String pillText;
  final Color pillBg;
  final Color pillFg;
  final Color boxBg;
  final Color boxBorder;
  final IconData icon;

  const _AckVisual({
    required this.pillText,
    required this.pillBg,
    required this.pillFg,
    required this.boxBg,
    required this.boxBorder,
    required this.icon,
  });
}
