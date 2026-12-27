import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/hydroponic_provider.dart';
import '../theme/app_colors.dart';
import 'dashboard_screen.dart';
import 'history_screen.dart';
import 'monitoring_screen.dart';
import 'settings_screen.dart';

/// Kontainer navigasi utama menggunakan custom Bottom Navigation Bar
/// yang dirancang persis sesuai spesifikasi UI/UX (tinggi 80dp, pill aktif #E8F3EC, dsb).
/// Menggunakan IndexedStack agar state tiap halaman tetap terjaga saat berpindah menu.
/// Dilengkapi kontroler scroll otomatis yang mereset posisi layar ke paling atas saat kembali ke tab.
class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen>
    with WidgetsBindingObserver {
  int _currentIndex = 0;

  final ScrollController _dashboardScrollController = ScrollController();
  final ScrollController _monitoringScrollController = ScrollController();
  final ScrollController _historyScrollController = ScrollController();
  final ScrollController _settingsScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached && mounted) {
      context.read<HydroponicProvider>().clearApiControlKey();
    }
  }

  void _onSelectTab(int index) {
    if (_currentIndex == index) {
      // Tap ulang tab yang sama memicu scroll halus ke paling atas
      _scrollToTop(index, animate: true);
      return;
    }

    setState(() {
      _currentIndex = index;
    });

    // Otomatis kembalikan posisi scroll ke paling atas saat berpindah ke tab lain
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToTop(index, animate: false);
    });
  }

  void _scrollToTop(int index, {required bool animate}) {
    ScrollController? controller;
    switch (index) {
      case 0:
        controller = _dashboardScrollController;
        break;
      case 1:
        controller = _monitoringScrollController;
        break;
      case 2:
        controller = _historyScrollController;
        break;
      case 3:
        controller = _settingsScrollController;
        break;
    }

    if (controller != null && controller.hasClients) {
      if (animate) {
        controller.animateTo(
          0.0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      } else {
        controller.jumpTo(0.0);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dashboardScrollController.dispose();
    _monitoringScrollController.dispose();
    _historyScrollController.dispose();
    _settingsScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      DashboardScreen(
        onNavigateTab: _onSelectTab,
        scrollController: _dashboardScrollController,
      ),
      MonitoringScreen(
        scrollController: _monitoringScrollController,
      ),
      HistoryScreen(
        onNavigateTab: _onSelectTab,
        scrollController: _historyScrollController,
      ),
      SettingsScreen(
        scrollController: _settingsScrollController,
      ),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: screens,
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(
            top: BorderSide(color: AppColors.divider, width: 1),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 66,
            child: Row(
              children: [
                _buildNavItem(
                  index: 0,
                  icon: Icons.home_rounded,
                  label: 'Beranda',
                ),
                _buildNavItem(
                  index: 1,
                  icon: Icons.show_chart_rounded,
                  label: 'Monitoring',
                ),
                _buildNavItem(
                  index: 2,
                  icon: Icons.history_rounded,
                  label: 'Riwayat',
                ),
                _buildNavItem(
                  index: 3,
                  icon: Icons.tune_rounded,
                  label: 'Pengaturan',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required int index,
    required IconData icon,
    required String label,
  }) {
    final isSelected = _currentIndex == index;

    return Expanded(
      child: InkWell(
        onTap: () => _onSelectTab(index),
        splashColor: AppColors.primarySoft,
        highlightColor: Colors.transparent,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 46,
              height: 26,
              decoration: BoxDecoration(
                color: isSelected ? AppColors.primarySoft : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Center(
                child: Icon(
                  icon,
                  size: 20,
                  color: isSelected
                      ? AppColors.primaryDark
                      : AppColors.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected
                    ? AppColors.primaryDark
                    : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

