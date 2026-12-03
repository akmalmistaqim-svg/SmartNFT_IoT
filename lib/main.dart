import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'providers/hydroponic_provider.dart';
import 'screens/main_navigation_screen.dart';
import 'services/mock_hydroponic_data_source.dart';
import 'services/storage_service.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Inisialisasi locale bahasa Indonesia untuk format tanggal
  await initializeDateFormatting('id_ID', null);

  // Inisialisasi storage service lokal
  final storageService = await StorageService.init();

  // Inisialisasi mock data source simulasi
  final dataSource = MockHydroponicDataSource();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => HydroponicProvider(
            dataSource: dataSource,
            storageService: storageService,
          ),
        ),
      ],
      child: const SmartNftApp(),
    ),
  );
}

class SmartNftApp extends StatelessWidget {
  const SmartNftApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Smart NFT Hidroponik',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const MainNavigationScreen(),
    );
  }
}
