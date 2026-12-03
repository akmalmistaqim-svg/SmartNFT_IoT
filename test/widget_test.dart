import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_nft_hidroponik/main.dart';
import 'package:smart_nft_hidroponik/models/data_source_mode.dart';
import 'package:smart_nft_hidroponik/models/simulation_scenario.dart';
import 'package:smart_nft_hidroponik/providers/hydroponic_provider.dart';
import 'package:smart_nft_hidroponik/services/api_hydroponic_data_source.dart';
import 'package:smart_nft_hidroponik/services/mock_hydroponic_data_source.dart';
import 'package:smart_nft_hidroponik/services/storage_service.dart';
import 'package:smart_nft_hidroponik/widgets/demo_banner.dart';
import 'package:smart_nft_hidroponik/widgets/pump_control_card.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('id_ID', null);
  });

  testWidgets(
      'App loads Dashboard, displays title, DEMO badge, and navigates tabs',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    SharedPreferences.setMockInitialValues({});
    final storageService = await StorageService.init();
    final dataSource = MockHydroponicDataSource();
    final provider = HydroponicProvider(
      dataSource: dataSource,
      storageService: storageService,
    );

    try {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: provider),
          ],
          child: const SmartNftApp(),
        ),
      );

      await tester.pumpAndSettle();

      // Pastikan judul aplikasi dan badge DEMO muncul
      expect(find.text('Smart NFT Hidroponik'), findsWidgets);
      expect(find.text('DEMO'), findsWidgets);
      expect(find.text('Selamat datang'), findsOneWidget);
      expect(find.byType(DemoBanner), findsWidgets);

      // Pastikan 4 menu navigasi ada
      expect(find.text('Beranda'), findsOneWidget);
      expect(find.text('Monitoring'), findsOneWidget);
      expect(find.text('Riwayat'), findsOneWidget);
      expect(find.text('Pengaturan'), findsOneWidget);

      // Uji klik tab Monitoring
      await tester.tap(find.text('Monitoring'));
      await tester.pumpAndSettle();
      expect(find.text('Monitoring Sensor'), findsOneWidget);
      expect(find.text('Detail sensor'), findsOneWidget);

      // Uji klik tab Riwayat
      await tester.tap(find.text('Riwayat'));
      await tester.pumpAndSettle();
      expect(find.text('Riwayat Aktivitas'), findsOneWidget);

      // Uji klik tab Pengaturan
      await tester.tap(find.text('Pengaturan'));
      await tester.pumpAndSettle();
      expect(find.text('SUMBER DATA & KONEKSI'), findsOneWidget);
      expect(find.text('MODE SIMULASI'), findsOneWidget);
      expect(find.text('SKENARIO DEMO'), findsOneWidget);
      expect(find.text('Reset Simulasi'), findsOneWidget);
    } finally {
      provider.dispose();
    }
  });

  testWidgets('Pump button toggles pump status and flow rate in simulation',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    SharedPreferences.setMockInitialValues({});
    final storageService = await StorageService.init();
    final dataSource = MockHydroponicDataSource();
    final provider = HydroponicProvider(
      dataSource: dataSource,
      storageService: storageService,
    );

    try {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: provider),
          ],
          child: const SmartNftApp(),
        ),
      );

      await tester.pumpAndSettle();

      // Awal: Pompa ON
      expect(provider.pumpOn, true);
      expect(find.text('Pompa ON'), findsOneWidget);
      final buttonFinder = find.text('Matikan Pompa (Simulasi)');
      expect(buttonFinder, findsOneWidget);

      // Tekan tombol Matikan Pompa
      await tester.ensureVisible(buttonFinder);
      await tester.tap(buttonFinder);
      await tester.pumpAndSettle();

      // Setelah dimatikan: Pompa OFF
      expect(provider.pumpOn, false);
      expect(provider.snapshot.flowLpm, 0.0);
      expect(find.text('Pompa OFF'), findsWidgets);
      expect(find.text('Nyalakan Pompa (Simulasi)'), findsOneWidget);
    } finally {
      provider.dispose();
    }
  });

  testWidgets('Scenario changes update simulation snapshot accordingly',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final storageService = await StorageService.init();
    final dataSource = MockHydroponicDataSource();
    final provider = HydroponicProvider(
      dataSource: dataSource,
      storageService: storageService,
    );

    try {
      expect(provider.scenario, SimulationScenario.normal);

      // Ubah ke skenario air rendah
      await provider.setScenario(SimulationScenario.lowWater);
      expect(provider.scenario, SimulationScenario.lowWater);
      expect(provider.snapshot.waterSensorRaw < 1000, true);
      expect(provider.snapshot.waterLevelStatus, 'Rendah · demo');

      // Ubah ke skenario aliran tidak terdeteksi
      await provider.setScenario(SimulationScenario.noFlow);
      expect(provider.scenario, SimulationScenario.noFlow);
      expect(provider.snapshot.flowLpm, 0.0);
    } finally {
      provider.dispose();
    }
  });

  test('ApiHydroponicDataSource handles empty telemetry (hasData: false)',
      () async {
    final mockClient = MockClient((request) async {
      expect(request.url.path, '/api/telemetry/latest');
      return http.Response(
        jsonEncode({
          'status': 'empty',
          'hasData': false,
          'count': 0,
          'latest': null,
          'history': [],
          'pumpState': {
            'status': 'ok',
            'hasCommand': false,
            'commandId': null,
            'deviceId': 'esp32-nft-01',
            'desiredPumpState': 'OFF',
            'desiredPumpOn': false,
            'ackStatus': 'idle',
          },
        }),
        200,
      );
    });

    final api = ApiHydroponicDataSource(
      baseUrl: 'http://192.168.1.15:8000/',
      client: mockClient,
    );
    expect(api.baseUrl, 'http://192.168.1.15:8000');

    final bundle = await api.fetchLatestBundle();
    expect(bundle.hasData, false);
    expect(bundle.snapshot.hasData, false);
    expect(bundle.history, isEmpty);
    expect(bundle.pumpState.ackStatus, 'idle');
  });

  test('ApiHydroponicDataSource parses nullable telemetry and sends pump command',
      () async {
    final mockClient = MockClient((request) async {
      if (request.method == 'GET' && request.url.path == '/api/telemetry/latest') {
        return http.Response(
          jsonEncode({
            'status': 'ok',
            'hasData': true,
            'count': 1,
            'latest': {
              'timestamp': '2026-12-03T11:40:00+07:00',
              'airTemperatureC': null,
              'humidityPercent': null,
              'waterTemperatureC': 26.8,
              'tdsPpm': 650.0,
              'waterSensorRaw': 1620,
              'waterLevelStatus': 'Cukup · simulasi',
              'flowLpm': 0.0,
              'pumpOn': false,
              'systemStatus': 'pumpOff',
              'isSimulated': true,
              'sensorValidity': {
                'dht22': false,
                'ds18b20': true,
                'tds': true,
                'waterLevel': true,
                'flow': true,
              },
            },
            'history': [
              {
                'timestamp': '2026-12-03T11:40:00+07:00',
                'airTemperatureC': null,
                'humidityPercent': null,
                'waterTemperatureC': 26.8,
                'tdsPpm': 650.0,
                'waterSensorRaw': 1620,
                'waterLevelStatus': 'Cukup · simulasi',
                'flowLpm': 0.0,
                'pumpOn': false,
                'systemStatus': 'pumpOff',
                'isSimulated': true,
              }
            ],
            'pumpState': {
              'hasCommand': true,
              'commandId': 'cmd-123',
              'desiredPumpState': 'ON',
              'desiredPumpOn': true,
              'ackStatus': 'hardware_not_connected',
              'actualPumpOn': false,
              'actualRelayState': 'RELAY_OFF_SIMULATED',
              'hardwareConnected': false,
            },
          }),
          200,
        );
      }

      if (request.method == 'POST' && request.url.path == '/api/pump/command') {
        final reqJson = jsonDecode(request.body) as Map<String, dynamic>;
        expect(reqJson['desiredPumpState'], 'ON');
        return http.Response(
          jsonEncode({
            'status': 'ok',
            'hasCommand': true,
            'commandId': 'cmd-999',
            'deviceId': 'esp32-nft-01',
            'desiredPumpState': 'ON',
            'desiredPumpOn': true,
            'ackStatus': 'pending',
          }),
          200,
        );
      }

      return http.Response('Not Found', 404);
    });

    final api = ApiHydroponicDataSource(
      baseUrl: 'http://192.168.1.20:8000',
      client: mockClient,
    );
    final bundle = await api.fetchLatestBundle();
    expect(bundle.hasData, true);
    expect(bundle.snapshot.isSensorValid('dht22'), false);
    expect(bundle.snapshot.isSensorValid('ds18b20'), true);
    expect(bundle.pumpState.ackStatus, 'hardware_not_connected');

    final cmdRes = await api.sendPumpCommand(pumpOn: true);
    expect(cmdRes.commandId, 'cmd-999');
    expect(cmdRes.ackStatus, 'pending');
    expect(cmdRes.desiredPumpState, 'ON');
  });

  testWidgets('Backend mode saves URL and PumpControlCard renders ACK status',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    SharedPreferences.setMockInitialValues({});
    final storageService = await StorageService.init();

    String ackStage = 'idle';
    final mockClient = MockClient((request) async {
      if (request.url.path == '/') {
        return http.Response(
          jsonEncode({'service': 'Smart NFT Hidroponik Local API', 'status': 'ok'}),
          200,
        );
      }
      if (request.url.path == '/api/telemetry/latest') {
        return http.Response(
          jsonEncode({
            'status': 'ok',
            'hasData': true,
            'count': 1,
            'latest': {
              'timestamp': '2026-12-03T11:40:00+07:00',
              'airTemperatureC': 29.1,
              'humidityPercent': 67.0,
              'waterTemperatureC': 26.4,
              'tdsPpm': 640.0,
              'waterSensorRaw': 1610,
              'waterLevelStatus': 'Cukup · simulasi',
              'flowLpm': 0.0,
              'pumpOn': false,
              'systemStatus': 'pumpOff',
              'isSimulated': true,
              'sensorValidity': {'dht22': true, 'ds18b20': true},
            },
            'history': [
              {
                'timestamp': '2026-12-03T11:40:00+07:00',
                'airTemperatureC': 29.1,
                'humidityPercent': 67.0,
                'waterTemperatureC': 26.4,
                'tdsPpm': 640.0,
                'waterSensorRaw': 1610,
                'waterLevelStatus': 'Cukup · simulasi',
                'flowLpm': 0.0,
                'pumpOn': false,
                'systemStatus': 'pumpOff',
                'isSimulated': true,
              }
            ],
            'pumpState': {
              'hasCommand': ackStage != 'idle',
              'commandId': ackStage == 'idle' ? null : 'cmd-abc',
              'desiredPumpState': ackStage == 'idle' ? 'OFF' : 'ON',
              'desiredPumpOn': ackStage != 'idle',
              'ackStatus': ackStage,
              'actualPumpOn': false,
              'actualRelayState': 'RELAY_OFF_SIMULATED',
              'hardwareConnected': false,
              'note': ackStage == 'hardware_not_connected'
                  ? 'Relay fisik belum terpasang'
                  : null,
            },
          }),
          200,
        );
      }
      if (request.method == 'POST' && request.url.path == '/api/pump/command') {
        ackStage = 'pending';
        return http.Response(
          jsonEncode({
            'status': 'ok',
            'hasCommand': true,
            'commandId': 'cmd-abc',
            'desiredPumpState': 'ON',
            'desiredPumpOn': true,
            'ackStatus': 'pending',
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    final apiSource = ApiHydroponicDataSource(
      baseUrl: 'http://192.168.1.99:8000',
      client: mockClient,
    );
    final provider = HydroponicProvider(
      dataSource: MockHydroponicDataSource(),
      storageService: storageService,
      apiDataSource: apiSource,
    );

    try {
      await provider.saveBackendUrl('http://192.168.1.77:8000');
      expect(storageService.loadBackendUrl(), 'http://192.168.1.77:8000');

      await provider.setDataSourceMode(DataSourceMode.backendApi);
      expect(provider.isBackendMode, true);
      expect(storageService.loadDataSourceMode(), DataSourceMode.backendApi);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: provider),
          ],
          child: const SmartNftApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Tombol kirim ON tersedia & PumpControlCard menampilkan mode backend
      expect(find.byType(PumpControlCard), findsOneWidget);
      final sendOnBtn = find.text('Nyalakan Pompa (Kirim ON)');
      expect(sendOnBtn, findsOneWidget);

      await tester.ensureVisible(sendOnBtn);
      await tester.tap(sendOnBtn);
      await tester.pumpAndSettle();

      expect(find.text('Status Perangkat: pending'), findsOneWidget);

      // Simulasikan ESP32 merespons ack hardware_not_connected
      ackStage = 'hardware_not_connected';
      await provider.syncFromBackend();
      await tester.pumpAndSettle();

      expect(
        find.text('Status Perangkat: hardware_not_connected'),
        findsOneWidget,
      );
      expect(find.text('hw_not_connected'), findsOneWidget);
    } finally {
      provider.dispose();
    }
  });
}
