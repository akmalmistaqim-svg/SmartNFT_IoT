import 'package:flutter/material.dart';

import '../models/sensor_data.dart';
import '../theme/app_colors.dart';

/// Panel hero kontrol pompa air pada Beranda (permukaan hijau hutan pekat `#123726`).
/// Menggabungkan status relay, pembacaan debit utama, status ACK ESP32, dan tombol aksi.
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
    final Color statusDotColor =
        pumpOn ? AppColors.heroActiveDot : AppColors.heroInactiveDot;

    final String flowState = (pumpOn && flowLpm > 0.05)
        ? 'Mengalir'
        : 'Berhenti';
    final String formattedFlow = flowLpm
        .toStringAsFixed(2)
        .replaceAll('.', ',');

    final _AckVisual ackVisual = _resolveAckVisual();
    final bool controlIsOn = pumpOn;
    final bool commandBlocked = isSendingCommand || isPumpAckPending;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.heroBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.heroBorder, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Baris status pompa & pill ACK
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: statusDotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  pumpLabel,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.35,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                height: 24,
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

          // Pembacaan debit hero + status aliran
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: const BoxDecoration(
              border: Border(
                top: BorderSide(color: AppColors.heroBorder, width: 1),
                bottom: BorderSide(color: AppColors.heroBorder, width: 1),
              ),
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isBackendMode ? 'Debit terukur' : 'Debit simulasi',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.heroTextMuted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                formattedFlow,
                                style: const TextStyle(
                                  fontSize: 32,
                                  height: 1.08,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.8,
                                  color: Colors.white,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              const SizedBox(width: 5),
                              const Text(
                                'L/min',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.heroTextMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 1,
                    margin: const EdgeInsets.symmetric(horizontal: 14),
                    color: AppColors.heroBorder,
                  ),
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'Aliran',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppColors.heroTextMuted,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          flowState,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: (pumpOn && flowLpm > 0.05)
                                ? AppColors.heroActiveDot
                                : Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          if (isBackendMode || isSimulatedAck) ...[
            const SizedBox(height: 12),
            _buildBackendAckPanel(ackVisual),
          ],

          const SizedBox(height: 16),

          // Tombol aksi ON/OFF
          SizedBox(
            height: 48,
            child: controlIsOn
                ? OutlinedButton.icon(
                    onPressed: commandBlocked ? null : onToggle,
                    icon: isSendingCommand
                        ? const SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFFFFD8D6),
                            ),
                          )
                        : const Icon(
                            Icons.power_settings_new_rounded,
                            size: 19,
                          ),
                    label: Text(
                      isSendingCommand
                          ? 'Mengirim...'
                          : isPumpAckPending
                              ? 'Menunggu respons...'
                              : 'Matikan Pompa',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFFFE2E0),
                      disabledForegroundColor: AppColors.heroTextMuted,
                      backgroundColor: const Color(0xFF3E1F1E),
                      side: const BorderSide(
                        color: Color(0xFFE08D89),
                        width: 1.2,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                : ElevatedButton.icon(
                    onPressed: commandBlocked ? null : onToggle,
                    icon: isSendingCommand
                        ? const SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(
                            Icons.power_settings_new_rounded,
                            size: 19,
                          ),
                    label: Text(
                      isSendingCommand
                          ? 'Mengirim...'
                          : isPumpAckPending
                              ? 'Menunggu respons...'
                              : 'Nyalakan Pompa',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: ElevatedButton.styleFrom(
                      foregroundColor: AppColors.heroBg,
                      backgroundColor: Colors.white,
                      disabledBackgroundColor: AppColors.heroSurface,
                      disabledForegroundColor: AppColors.heroTextMuted,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
          ),

          if (_footerText() case final note?) ...[
            const SizedBox(height: 10),
            Text(
              note,
              style: const TextStyle(
                fontSize: 11.5,
                height: 1.35,
                color: AppColors.heroTextMuted,
              ),
              textAlign: TextAlign.center,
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
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: ackVisual.boxBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ackVisual.boxBorder, width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(ackVisual.icon, size: 16, color: ackVisual.boxFg),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  statusTitle,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: ackVisual.boxFg,
                  ),
                ),
                Text(
                  detailText,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: ackVisual.boxSubFg,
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
      return const _AckVisual(
        pillText: 'Simulasi',
        pillBg: AppColors.heroSurface,
        pillFg: AppColors.heroTextMuted,
        boxBg: AppColors.heroSurface,
        boxBorder: AppColors.heroBorder,
        boxFg: Colors.white,
        boxSubFg: AppColors.heroTextMuted,
        icon: Icons.science_rounded,
      );
    }

    final ack = pumpDeviceState?.ackStatus ?? 'idle';
    if (isPumpAckTimedOut && ack == 'pending') {
      return const _AckVisual(
        pillText: 'Timeout',
        pillBg: Color(0xFF4C201F),
        pillFg: Color(0xFFFFD6D4),
        boxBg: Color(0xFF3E1E1D),
        boxBorder: Color(0xFFB3534F),
        boxFg: Color(0xFFFFDAD8),
        boxSubFg: Color(0xFFE8BAB7),
        icon: Icons.timer_off_rounded,
      );
    }
    switch (ack) {
      case 'pending':
        return const _AckVisual(
          pillText: 'Menunggu',
          pillBg: Color(0xFF4D3714),
          pillFg: Color(0xFFFDE3B0),
          boxBg: Color(0xFF3D2D12),
          boxBorder: Color(0xFFB07F2C),
          boxFg: Color(0xFFFDE8BE),
          boxSubFg: Color(0xFFE5CCA0),
          icon: Icons.hourglass_top_rounded,
        );
      case 'hardware_not_connected':
        return const _AckVisual(
          pillText: 'Belum terpasang',
          pillBg: Color(0xFF4D3714),
          pillFg: Color(0xFFFDE3B0),
          boxBg: Color(0xFF3D2D12),
          boxBorder: Color(0xFFB07F2C),
          boxFg: Color(0xFFFDE8BE),
          boxSubFg: Color(0xFFE5CCA0),
          icon: Icons.usb_off_rounded,
        );
      case 'command_received':
        return _AckVisual(
          pillText: 'Terkonfirmasi',
          pillBg: pumpOn ? const Color(0xFF1F5C3F) : AppColors.heroSurface,
          pillFg: pumpOn ? const Color(0xFFB8F2D1) : AppColors.heroTextMuted,
          boxBg: AppColors.heroSurface,
          boxBorder: AppColors.heroBorder,
          boxFg: const Color(0xFFC9F5DC),
          boxSubFg: AppColors.heroTextMuted,
          icon: Icons.check_circle_rounded,
        );
      case 'timeout':
        return const _AckVisual(
          pillText: 'Timeout',
          pillBg: Color(0xFF4C201F),
          pillFg: Color(0xFFFFD6D4),
          boxBg: Color(0xFF3E1E1D),
          boxBorder: Color(0xFFB3534F),
          boxFg: Color(0xFFFFDAD8),
          boxSubFg: Color(0xFFE8BAB7),
          icon: Icons.timer_off_rounded,
        );
      case 'superseded':
        return const _AckVisual(
          pillText: 'Diganti',
          pillBg: AppColors.heroSurface,
          pillFg: AppColors.heroTextMuted,
          boxBg: AppColors.heroSurface,
          boxBorder: AppColors.heroBorder,
          boxFg: Colors.white,
          boxSubFg: AppColors.heroTextMuted,
          icon: Icons.swap_horiz_rounded,
        );
      case 'idle':
        return const _AckVisual(
          pillText: 'Siaga',
          pillBg: AppColors.heroSurface,
          pillFg: AppColors.heroTextMuted,
          boxBg: AppColors.heroSurface,
          boxBorder: AppColors.heroBorder,
          boxFg: Colors.white,
          boxSubFg: AppColors.heroTextMuted,
          icon: Icons.shield_outlined,
        );
      default:
        return _AckVisual(
          pillText: ack,
          pillBg: AppColors.heroSurface,
          pillFg: Colors.white,
          boxBg: AppColors.heroSurface,
          boxBorder: AppColors.heroBorder,
          boxFg: Colors.white,
          boxSubFg: AppColors.heroTextMuted,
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
  final Color boxFg;
  final Color boxSubFg;
  final IconData icon;

  const _AckVisual({
    required this.pillText,
    required this.pillBg,
    required this.pillFg,
    required this.boxBg,
    required this.boxBorder,
    required this.boxFg,
    required this.boxSubFg,
    required this.icon,
  });
}
