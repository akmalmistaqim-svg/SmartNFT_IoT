import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/data_source_mode.dart';
import '../models/simulation_scenario.dart';
import '../providers/hydroponic_provider.dart';
import '../theme/app_colors.dart';
import '../widgets/app_header.dart';
import '../widgets/confirmation_dialog.dart';

/// Halaman Pengaturan — sumber data, koneksi server, perangkat ESP32,
/// interval pembaruan, pengaturan lanjutan, dan skenario simulasi.
class SettingsScreen extends StatefulWidget {
  final ScrollController? scrollController;

  const SettingsScreen({super.key, this.scrollController});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _urlController;
  late final TextEditingController _wifiSsidController;
  late final TextEditingController _wifiPasswordController;
  late final TextEditingController _otaUrlController;
  late final TextEditingController _apiKeyController;
  bool _showWifiPassword = false;
  bool _showApiKey = false;
  String? _lastSyncedUrl;
  int _lastApiKeyResetCounter = 0;
  String? _provisioningMessage;

  @override
  void initState() {
    super.initState();
    final provider = context.read<HydroponicProvider>();
    _lastSyncedUrl = provider.backendUrl;
    _lastApiKeyResetCounter = provider.apiKeyResetCounter;
    _urlController = TextEditingController(text: provider.backendUrl);
    _wifiSsidController = TextEditingController();
    _wifiPasswordController = TextEditingController();
    _otaUrlController = TextEditingController();
    _apiKeyController = TextEditingController(text: provider.apiControlKey);
  }

  @override
  void dispose() {
    _urlController.dispose();
    _wifiSsidController.dispose();
    _wifiPasswordController.dispose();
    _otaUrlController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  void _showSnack(String text, {bool isSuccess = true, int seconds = 2}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              isSuccess
                  ? Icons.check_circle_rounded
                  : Icons.error_outline_rounded,
              color: isSuccess ? AppColors.secondary : AppColors.danger,
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(text)),
          ],
        ),
        duration: Duration(seconds: seconds),
      ),
    );
  }

  void _showServerHelpDialog() {
    showDialog<void>(
      context: context,
      barrierColor: AppColors.dialogBackdrop,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Alamat Server',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        content: const Text(
          '• HP fisik: gunakan IP Wi-Fi laptop (cek lewat perintah ipconfig) dengan port :8000.\n'
          '• Emulator Android: gunakan http://10.0.2.2:8000.\n'
          '• Atau tekan "Cari Otomatis" saat HP dan laptop di Wi-Fi yang sama.',
          style: TextStyle(fontSize: 13, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Mengerti'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<HydroponicProvider>(
      builder: (context, provider, child) {
        if (_lastSyncedUrl != provider.backendUrl &&
            _urlController.text.trim() != provider.backendUrl) {
          _lastSyncedUrl = provider.backendUrl;
          _urlController.text = provider.backendUrl;
        }
        if (_lastApiKeyResetCounter != provider.apiKeyResetCounter) {
          _lastApiKeyResetCounter = provider.apiKeyResetCounter;
          _apiKeyController.clear();
        }

        final isBackend = provider.isBackendMode;
        final currentScenario = provider.scenario;
        final currentInterval = provider.intervalSeconds;
        const intervals = [3, 5, 10];

        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              controller: widget.scrollController,
              padding: const EdgeInsets.only(bottom: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AppHeader(
                    title: 'Pengaturan',
                    subtitle: 'Sumber data & perangkat',
                    icon: Icons.tune_rounded,
                    showBadge: false,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 12),

                        // 1. SUMBER DATA
                        _buildSectionHeader('SUMBER DATA'),
                        const SizedBox(height: 8),
                        ...DataSourceMode.values.map(
                          (mode) => _buildModeOption(provider, mode),
                        ),
                        const SizedBox(height: 12),

                        // 2. SERVER (tampil langsung saat mode perangkat aktif)
                        if (isBackend) ...[
                          _buildSectionHeader('SERVER'),
                          const SizedBox(height: 8),
                          _buildServerCard(provider),
                          const SizedBox(height: 20),
                        ],

                        // 3. PERANGKAT ESP32 (khusus mode perangkat)
                        if (isBackend) ...[
                          _buildSectionHeader('PERANGKAT'),
                          const SizedBox(height: 8),
                          _buildDeviceCard(provider),
                          const SizedBox(height: 20),
                        ],

                        // 4. INTERVAL PEMBARUAN
                        _buildSectionHeader('INTERVAL'),
                        const SizedBox(height: 8),
                        _buildIntervalCard(provider, intervals, currentInterval),
                        const SizedBox(height: 20),

                        // 5. ATUR WI-FI ALAT (collapsible)
                        _buildCollapsibleCard(
                          icon: Icons.wifi_rounded,
                          title: 'Atur Wi-Fi Alat',
                          subtitle: 'Ubah jaringan ESP32 lewat SmartNFT-Setup',
                          child: _buildWifiProvisioningBody(provider),
                        ),
                        const SizedBox(height: 10),

                        // 6. SKENARIO SIMULASI (collapsible)
                        _buildCollapsibleCard(
                          icon: Icons.science_rounded,
                          title: 'Skenario Simulasi',
                          subtitle: currentScenario.label,
                          child: _buildScenarioList(provider, currentScenario),
                        ),
                        const SizedBox(height: 10),

                        // 7. PENGATURAN LANJUTAN (collapsible)
                        _buildCollapsibleCard(
                          icon: Icons.tune_rounded,
                          title: 'Pengaturan Lanjutan',
                          subtitle: 'API key, URL OTA, dan server manual',
                          child: _buildAdvancedBody(provider, isBackend),
                        ),
                        const SizedBox(height: 20),

                        // 8. TINDAKAN
                        _buildSectionHeader('TINDAKAN'),
                        const SizedBox(height: 8),
                        _buildActions(provider),
                        const SizedBox(height: 20),

                        // 9. TENTANG
                        _buildSectionHeader('TENTANG'),
                        const SizedBox(height: 8),
                        _buildAboutCard(provider, isBackend),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildModeOption(HydroponicProvider provider, DataSourceMode mode) {
    final isSelected = mode == provider.sourceMode;
    final icon = mode == DataSourceMode.simulation
        ? Icons.science_rounded
        : Icons.router_rounded;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: () => provider.setDataSourceMode(mode),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected ? AppColors.primary : AppColors.cardBorder,
              width: isSelected ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.primarySoft
                      : AppColors.background,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: isSelected
                      ? AppColors.primary
                      : AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mode.label,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      mode.description,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _buildRadioDot(isSelected, AppColors.primary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildServerCard(HydroponicProvider provider) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.link_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Alamat Server',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              IconButton(
                onPressed: _showServerHelpDialog,
                icon: const Icon(Icons.help_outline_rounded, size: 19),
                color: AppColors.textSecondary,
                tooltip: 'Cara mencari alamat server',
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _urlController,
            keyboardType: TextInputType.url,
            autocorrect: false,
            style: const TextStyle(fontSize: 14, color: AppColors.textPrimary),
            decoration: _inputDecoration('http://192.168.1.x:8000'),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    onPressed: () async {
                      FocusScope.of(context).unfocus();
                      final ok = await provider.saveBackendUrl(
                        _urlController.text,
                      );
                      _showSnack(
                        ok
                            ? 'Alamat server disimpan.'
                            : 'Format URL tidak valid.',
                        isSuccess: ok,
                      );
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primaryDark,
                      side: const BorderSide(
                        color: AppColors.secondary,
                        width: 1.5,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Simpan',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: ElevatedButton.icon(
                    onPressed: provider.isTestingConnection
                        ? null
                        : () async {
                            FocusScope.of(context).unfocus();
                            final res = await provider.testBackendConnection(
                              _urlController.text,
                            );
                            _showSnack(
                              res.message,
                              isSuccess: res.success,
                              seconds: 3,
                            );
                          },
                    icon: provider.isTestingConnection &&
                            !provider.isDiscoveringBackend
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.wifi_find_rounded, size: 18),
                    label: Text(
                      provider.isTestingConnection &&
                              !provider.isDiscoveringBackend
                          ? 'Menguji...'
                          : 'Tes Koneksi',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 42,
            child: OutlinedButton.icon(
              onPressed: provider.isTestingConnection
                  ? null
                  : () async {
                      FocusScope.of(context).unfocus();
                      final res = await provider.discoverBackendUrl();
                      if (res.success) {
                        _urlController.text = provider.backendUrl;
                      }
                      _showSnack(
                        res.message,
                        isSuccess: res.success,
                        seconds: 3,
                      );
                    },
              icon: provider.isDiscoveringBackend
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.radar_rounded, size: 18),
              label: Text(
                provider.isDiscoveringBackend
                    ? 'Mencari...'
                    : 'Cari Otomatis',
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primaryDark,
                side: const BorderSide(color: AppColors.secondary, width: 1.4),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          if (provider.connectionCheckMessage != null) ...[
            const SizedBox(height: 10),
            _buildStatusCallout(
              text: provider.connectionCheckMessage!,
              isError: provider.connectionCheckSuccess == false,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDeviceCard(HydroponicProvider provider) {
    final device = provider.deviceStatus;
    final actionState = provider.deviceActionState;
    final fwLabel = device.firmwareVersion != null
        ? 'v${device.firmwareVersion}'
        : '--';
    final wifiLabel = (device.wifiSsid?.isNotEmpty == true)
        ? device.wifiSsid!
        : '--';
    final ipLabel = (device.localIp?.isNotEmpty == true)
        ? device.localIp!
        : '--';
    final statusMsg =
        provider.deviceCommandError ??
        (actionState.hasCommand ? actionState.note : null);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                device.isOnline
                    ? Icons.developer_board_rounded
                    : Icons.developer_board_off_rounded,
                color: device.isOnline
                    ? AppColors.primary
                    : AppColors.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  device.isOnline ? 'ESP32 Online' : 'ESP32 Offline',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  fwLabel,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Wi-Fi: $wifiLabel · IP: $ipLabel',
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 42,
                  child: OutlinedButton.icon(
                    onPressed: provider.isSendingDeviceCommand
                        ? null
                        : () => _triggerRemoteSetupAp(provider),
                    icon: provider.isSendingDeviceCommand &&
                            actionState.action == 'open_setup_ap'
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.wifi_tethering_rounded, size: 17),
                    label: const Text(
                      'Atur Wi-Fi',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primaryDark,
                      side: const BorderSide(
                        color: AppColors.secondary,
                        width: 1.4,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 42,
                  child: ElevatedButton.icon(
                    onPressed: provider.isSendingDeviceCommand
                        ? null
                        : () => _triggerRemoteOta(provider),
                    icon: provider.isSendingDeviceCommand &&
                            actionState.action == 'check_ota'
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.system_update_alt_rounded, size: 17),
                    label: const Text(
                      'Update OTA',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (statusMsg != null) ...[
            const SizedBox(height: 10),
            _buildStatusCallout(
              text: statusMsg,
              isError: provider.deviceCommandError != null ||
                  actionState.ackStatus == 'failed' ||
                  actionState.ackStatus == 'timeout',
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildIntervalCard(
    HydroponicProvider provider,
    List<int> intervals,
    int currentInterval,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: intervals.map((sec) {
                final isSelected = sec == currentInterval;
                return Expanded(
                  child: GestureDetector(
                    onTap: () => provider.setIntervalSeconds(sec),
                    child: Container(
                      height: 40,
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
                          '$sec dtk',
                          style: TextStyle(
                            fontSize: 14,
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
        ],
      ),
    );
  }

  Widget _buildCollapsibleCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          leading: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 19, color: AppColors.primary),
          ),
          title: Text(
            title,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          subtitle: Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
          children: [
            const Divider(),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }

  Widget _buildWifiProvisioningBody(HydroponicProvider provider) {
    final status = provider.provisioningReply;
    final wifiLabel = status?.wifiConnected == true
        ? 'terhubung'
        : 'belum terhubung';
    final apLabel = status?.apActive == true ? 'aktif' : 'nonaktif';
    final canDeferFinish =
        status?.wifiConnected != true &&
        (status?.configured == true ||
            status?.status == 'connecting' ||
            _provisioningMessage != null);
    final canPressFinish =
        !provider.isProvisioning &&
        (status?.wifiConnected == true || canDeferFinish);
    final statusText = status == null
        ? (_provisioningMessage ??
              'Sambungkan HP ke Wi-Fi SmartNFT-Setup terlebih dahulu.')
        : '${status.message?.trim().isNotEmpty == true ? status.message!.trim() : status.status} · Wi-Fi: $wifiLabel · AP: $apLabel';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Sambungkan HP ke Wi-Fi "SmartNFT-Setup" (tahan tombol BOOT di ESP32 3 detik bila belum muncul).',
          style: TextStyle(
            fontSize: 12,
            height: 1.4,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            const Expanded(
              child: Text(
                '192.168.4.1',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primaryDark,
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: provider.isProvisioning || provider.isScanningWifi
                  ? null
                  : () => _scanWifiNetworks(provider),
              icon: provider.isScanningWifi
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.wifi_find_rounded, size: 16),
              label: Text(
                provider.isScanningWifi ? 'Memindai...' : 'Pindai Wi-Fi',
              ),
            ),
          ],
        ),
        if (provider.scannedWifiNetworks.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: provider.scannedWifiNetworks
                .map(
                  (net) => ActionChip(
                    avatar: Icon(
                      net.secured ? Icons.lock_outline : Icons.wifi,
                      size: 15,
                    ),
                    label: Text('${net.ssid} (${net.rssi})'),
                    onPressed: () => _wifiSsidController.text = net.ssid,
                  ),
                )
                .toList(),
          ),
        ],
        const SizedBox(height: 10),
        TextField(
          controller: _wifiSsidController,
          autocorrect: false,
          decoration: _inputDecoration('Nama Wi-Fi (SSID) 2,4 GHz'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _wifiPasswordController,
          obscureText: !_showWifiPassword,
          autocorrect: false,
          decoration: _inputDecoration('Password Wi-Fi').copyWith(
            suffixIcon: IconButton(
              onPressed: () =>
                  setState(() => _showWifiPassword = !_showWifiPassword),
              icon: Icon(
                _showWifiPassword ? Icons.visibility_off : Icons.visibility,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 44,
          child: ElevatedButton.icon(
            onPressed: provider.isProvisioning
                ? null
                : () => _sendWifiProvisioning(provider),
            icon: provider.isProvisioning
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.send_rounded, size: 17),
            label: Text(
              provider.isProvisioning ? 'Mengirim...' : 'Kirim ke ESP32',
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: provider.isProvisioning
                    ? null
                    : () => _refreshWifiProvisioning(provider),
                child: const Text('Cek Status'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: !canPressFinish
                    ? null
                    : () => _finishWifiProvisioning(
                        provider,
                        allowDeferredConnect: canDeferFinish,
                      ),
                child: Text(
                  status?.wifiConnected == true ? 'Selesai' : 'Tutup Setup',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _buildStatusCallout(
          text: statusText,
          isError: provider.provisioningError != null,
          isNeutral: status?.wifiConnected != true &&
              provider.provisioningError == null,
        ),
        if (provider.provisioningError != null) ...[
          const SizedBox(height: 6),
          Text(
            provider.provisioningError!,
            style: const TextStyle(fontSize: 11, color: AppColors.dangerText),
          ),
        ],
      ],
    );
  }

  Widget _buildScenarioList(
    HydroponicProvider provider,
    SimulationScenario currentScenario,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (provider.isBackendMode)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'Hanya aktif saat sumber data diset ke Simulasi.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ),
        ...SimulationScenario.values.map((sc) {
          final isSelected = sc == currentScenario;
          final activeColor = sc.isDanger
              ? AppColors.danger
              : sc.isWarning
              ? AppColors.warning
              : AppColors.primary;
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: InkWell(
              onTap: () => provider.setScenario(sc),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.background
                      : AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected ? activeColor : AppColors.cardBorder,
                    width: isSelected ? 1.4 : 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sc.label,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            sc.description,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _buildRadioDot(isSelected, activeColor),
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildAdvancedBody(HydroponicProvider provider, bool isBackend) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!isBackend) ...[
          const Text(
            'Alamat Server',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _urlController,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: _inputDecoration('http://192.168.1.x:8000'),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () async {
                FocusScope.of(context).unfocus();
                final ok = await provider.saveBackendUrl(_urlController.text);
                _showSnack(
                  ok ? 'Alamat server disimpan.' : 'Format URL tidak valid.',
                  isSuccess: ok,
                );
              },
              icon: const Icon(Icons.save_outlined, size: 16),
              label: const Text('Simpan URL'),
            ),
          ),
          const SizedBox(height: 6),
        ],
        const Text(
          'API Key Pompa (opsional)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _apiKeyController,
          obscureText: !_showApiKey,
          autocorrect: false,
          onChanged: provider.setApiControlKey,
          decoration: _inputDecoration('Kosongkan bila tidak dipakai').copyWith(
            suffixIcon: IconButton(
              onPressed: () => setState(() => _showApiKey = !_showApiKey),
              icon: Icon(
                _showApiKey ? Icons.visibility_off : Icons.visibility,
              ),
            ),
          ),
        ),
        const SizedBox(height: 5),
        const Text(
          'Tersimpan selama aplikasi berjalan; otomatis di-reset saat keluar aplikasi.',
          style: TextStyle(
            fontSize: 11,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'URL Server OTA (opsional)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _otaUrlController,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: _inputDecoration('Otomatis dari alamat server'),
        ),
      ],
    );
  }

  Widget _buildActions(HydroponicProvider provider) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!provider.isBackendMode) ...[
          SizedBox(
            height: 48,
            child: OutlinedButton.icon(
              onPressed: () async {
                final confirmed = await ConfirmationDialog.showResetDialog(
                  context,
                );
                if (confirmed == true) {
                  await provider.resetSimulation();
                  _showSnack('Simulasi direset ke kondisi awal.');
                }
              },
              icon: const Icon(Icons.refresh_rounded, size: 19),
              label: const Text('Reset Simulasi'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primaryDark,
                backgroundColor: Colors.white,
                side: const BorderSide(color: AppColors.secondary, width: 1.5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        SizedBox(
          height: 48,
          child: OutlinedButton.icon(
            onPressed: () async {
              final confirmed = await ConfirmationDialog.showClearHistoryDialog(
                context,
                isBackendMode: provider.isBackendMode,
              );
              if (confirmed == true) {
                await provider.clearHistory();
                _showSnack('Riwayat dihapus.');
              }
            },
            icon: const Icon(Icons.delete_outline_rounded, size: 19),
            label: const Text('Hapus Riwayat'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.dangerText,
              backgroundColor: Colors.white,
              side: const BorderSide(color: AppColors.dangerBorder, width: 1.5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              textStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAboutCard(HydroponicProvider provider, bool isBackend) {
    final statusText = !isBackend
        ? 'Simulasi offline'
        : (provider.backendError != null
              ? 'Server terputus'
              : (provider.hasTelemetryData
                    ? (provider.deviceStatus.isOnline
                          ? 'ESP32 online'
                          : 'ESP32 offline')
                    : 'Menunggu data'));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.heroBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.eco_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Smart NFT Hidroponik',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        'Versi 1.1.1',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(),
          _buildInfoRow('Sumber data', provider.sourceMode.label),
          const Divider(),
          _buildInfoRow('Status', statusText),
          if (isBackend) ...[
            const Divider(),
            _buildInfoRow('Server', provider.backendUrl),
          ],
        ],
      ),
    );
  }

  Future<void> _triggerRemoteSetupAp(HydroponicProvider provider) async {
    FocusScope.of(context).unfocus();
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: AppColors.dialogBackdrop,
      builder: (ctx) => ConfirmationDialog(
        icon: Icons.wifi_tethering_rounded,
        iconBg: AppColors.primarySoft,
        iconFg: AppColors.primary,
        title: 'Buka mode atur Wi-Fi?',
        content:
            'Pompa dimatikan sementara selama ±3 menit agar Anda bisa mengganti Wi-Fi ESP32.',
        confirmText: 'Aktifkan',
        confirmButtonColor: AppColors.primary,
        onConfirm: () => Navigator.of(ctx).pop(true),
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final res = await provider.triggerRemoteSetupAp();
      _showSnack(res.note ?? 'Mode SmartNFT-Setup diaktifkan.', seconds: 4);
    } catch (error) {
      _showSnack(error.toString(), isSuccess: false, seconds: 4);
    }
  }

  Future<void> _triggerRemoteOta(HydroponicProvider provider) async {
    FocusScope.of(context).unfocus();
    try {
      final res = await provider.triggerRemoteOtaCheck(
        otaBaseUrl: _otaUrlController.text,
      );
      _showSnack(
        res.note ?? 'Cek update selesai (${res.ackStatus}).',
        isSuccess: res.ackStatus != 'failed' && res.ackStatus != 'timeout',
        seconds: 4,
      );
    } catch (error) {
      _showSnack(error.toString(), isSuccess: false, seconds: 4);
    }
  }

  Future<void> _sendWifiProvisioning(HydroponicProvider provider) async {
    FocusScope.of(context).unfocus();
    final rawBackend = _urlController.text.trim();
    var targetBackend = '';
    if (rawBackend.isNotEmpty) {
      final saved = await provider.saveBackendUrl(rawBackend);
      if (!saved || !mounted) return;
      targetBackend = provider.backendUrl;
    }
    try {
      final result = await provider.sendDeviceWifiConfig(
        ssid: _wifiSsidController.text,
        password: _wifiPasswordController.text,
        backendBaseUrl: targetBackend,
      );
      if (mounted) {
        setState(() {
          _provisioningMessage =
              result.message ?? 'Konfigurasi terkirim ke ESP32.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _provisioningMessage = error.toString());
    } finally {
      _wifiPasswordController.clear();
    }
  }

  Future<void> _scanWifiNetworks(HydroponicProvider provider) async {
    FocusScope.of(context).unfocus();
    try {
      final nets = await provider.scanDeviceWifiNetworks();
      if (mounted) {
        setState(() {
          _provisioningMessage = nets.isEmpty
              ? 'Tidak ada Wi-Fi 2,4 GHz terdeteksi.'
              : 'Ditemukan ${nets.length} jaringan. Pilih salah satu.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _provisioningMessage = error.toString());
    }
  }

  Future<void> _refreshWifiProvisioning(HydroponicProvider provider) async {
    try {
      final result = await provider.refreshDeviceProvisioningStatus();
      if (mounted) {
        setState(() {
          _provisioningMessage = result.message ?? 'Status diperbarui.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _provisioningMessage = error.toString());
    }
  }

  Future<void> _finishWifiProvisioning(
    HydroponicProvider provider, {
    bool allowDeferredConnect = false,
  }) async {
    try {
      final result = await provider.finishDeviceProvisioning(
        allowDeferredConnect: allowDeferredConnect,
      );
      if (mounted) {
        setState(() {
          _provisioningMessage = result.message ?? 'Setup selesai.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _provisioningMessage = error.toString());
    }
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
      filled: true,
      fillColor: AppColors.background,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.cardBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.cardBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
    );
  }

  Widget _buildStatusCallout({
    required String text,
    bool isError = false,
    bool isNeutral = false,
  }) {
    final bg = isError
        ? AppColors.dangerBg
        : isNeutral
        ? AppColors.background
        : AppColors.primarySoft;
    final fg = isError
        ? AppColors.dangerText
        : isNeutral
        ? AppColors.textPrimary
        : AppColors.primaryDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }

  Widget _buildRadioDot(bool isSelected, Color color) {
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: isSelected ? color : AppColors.cardBorder,
          width: 2,
        ),
      ),
      child: isSelected
          ? Center(
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              ),
            )
          : null,
    );
  }

  Widget _buildSectionHeader(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: AppColors.textSecondary,
        letterSpacing: 0.6,
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
