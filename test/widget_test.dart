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
import 'package:smart_nft_hidroponik/models/sensor_data.dart';
import 'package:smart_nft_hidroponik/providers/hydroponic_provider.dart';
import 'package:smart_nft_hidroponik/screens/settings_screen.dart';
import 'package:smart_nft_hidroponik/services/api_hydroponic_data_source.dart';
import 'package:smart_nft_hidroponik/services/mock_hydroponic_data_source.dart';
import 'package:smart_nft_hidroponik/services/storage_service.dart';
import 'package:smart_nft_hidroponik/widgets/demo_banner.dart';
import 'package:smart_nft_hidroponik/widgets/mini_flow_chart.dart';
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
            providers: [ChangeNotifierProvider.value(value: provider)],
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
        expect(find.text('SUMBER DATA'), findsOneWidget);
        expect(find.text('INTERVAL'), findsOneWidget);
        expect(find.text('Atur Wi-Fi Alat'), findsOneWidget);
        expect(find.text('Skenario Simulasi'), findsOneWidget);
        expect(find.text('Pengaturan Lanjutan'), findsOneWidget);
        expect(find.text('Reset Simulasi'), findsOneWidget);
      } finally {
        provider.dispose();
      }
    },
  );

  testWidgets('Pump button toggles pump status and flow rate in simulation', (
    WidgetTester tester,
  ) async {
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
          providers: [ChangeNotifierProvider.value(value: provider)],
          child: const SmartNftApp(),
        ),
      );

      await tester.pumpAndSettle();

      // Awal: Pompa ON
      expect(provider.pumpOn, true);
      expect(find.text('Pompa ON'), findsOneWidget);
      final buttonFinder = find.text('Matikan Pompa');
      expect(buttonFinder, findsOneWidget);

      // Tekan tombol Matikan Pompa
      await tester.ensureVisible(buttonFinder);
      await tester.tap(buttonFinder);
      await tester.pumpAndSettle();

      // Setelah dimatikan: Pompa OFF
      expect(provider.pumpOn, false);
      expect(provider.snapshot.flowLpm, 0.0);
      expect(find.text('Pompa OFF'), findsWidgets);
      expect(find.text('Nyalakan Pompa'), findsOneWidget);
    } finally {
      provider.dispose();
    }
  });

  testWidgets('Scenario changes update simulation snapshot accordingly', (
    WidgetTester tester,
  ) async {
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
      expect(provider.snapshot.waterLevelStatus, contains('RAW'));

      // Ubah ke skenario aliran tidak terdeteksi
      await provider.setScenario(SimulationScenario.noFlow);
      expect(provider.scenario, SimulationScenario.noFlow);
      expect(provider.snapshot.flowLpm, 0.0);
    } finally {
      provider.dispose();
    }
  });

  test(
    'ApiHydroponicDataSource handles empty telemetry (hasData: false)',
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
    },
  );

  test(
    'ApiHydroponicDataSource parses nullable telemetry and sends pump command',
    () async {
      final mockClient = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/api/telemetry/latest') {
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
                },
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

        if (request.method == 'POST' &&
            request.url.path == '/api/pump/command') {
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
    },
  );

  testWidgets('Backend mode saves URL and PumpControlCard renders ACK status', (
    WidgetTester tester,
  ) async {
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
          jsonEncode({
            'service': 'Smart NFT Hidroponik Local API',
            'status': 'ok',
          }),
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
              },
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
          providers: [ChangeNotifierProvider.value(value: provider)],
          child: const SmartNftApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Tombol kirim ON tersedia & PumpControlCard menampilkan mode backend
      expect(find.byType(PumpControlCard), findsOneWidget);
      final sendOnBtn = find.text('Nyalakan Pompa');
      expect(sendOnBtn, findsOneWidget);

      await tester.ensureVisible(sendOnBtn);
      await tester.tap(sendOnBtn);
      await tester.pumpAndSettle();

      expect(find.text('Menunggu respons alat...'), findsOneWidget);
      expect(
        provider.pumpOn,
        isFalse,
        reason: 'Pending command cannot claim a state change before ESP32 ACK.',
      );
      final pendingButton = tester.widget<ElevatedButton>(
        find.ancestor(
          of: find.text('Menunggu respons...'),
          matching: find.byType(ElevatedButton),
        ),
      );
      expect(
        pendingButton.onPressed,
        isNull,
        reason: 'Duplicate commands stay disabled while ACK is pending.',
      );

      // Simulasikan ESP32 merespons ack hardware_not_connected
      ackStage = 'hardware_not_connected';
      await provider.syncFromBackend();
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(PumpControlCard),
          matching: find.text('Relay belum terpasang'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(PumpControlCard),
          matching: find.text('Belum terpasang'),
        ),
        findsOneWidget,
      );
    } finally {
      provider.dispose();
    }
  });

  test(
    'RAW telemetry treats ADC zero as a valid reading and parses device health',
    () {
      final snapshot = HydroponicSnapshot.fromJson({
        'timestamp': '2026-12-07T10:00:00+07:00',
        'tdsRaw': 0,
        'tdsVoltage': 0.0,
        'waterSensorRaw': 0,
        'flowLpm': 0.0,
        'pumpOn': false,
        'isSimulated': false,
        'sensorValidity': {'tds': true, 'waterLevel': true, 'flow': true},
        'sensorStatuses': {
          'tds': 'normal',
          'waterLevel': 'normal',
          'flow': 'normal',
        },
      });
      expect(snapshot.tdsRaw, 0);
      expect(snapshot.tdsVoltage, 0.0);
      expect(snapshot.isSensorValid('tds'), isTrue);
      expect(snapshot.isSensorValid('waterLevel'), isTrue);

      final device = DeviceStatus.fromJson({
        'deviceId': 'esp32-nft-01',
        'isOnline': false,
        'lastSeen': '2026-12-07T09:59:40+07:00',
        'ageSeconds': 20,
        'offlineAfterSeconds': 15,
        'sensorStatuses': {'dht22': 'disconnected'},
        'notifications': [
          {
            'eventId': 41,
            'deviceId': 'esp32-nft-01',
            'sensorKey': 'dht22',
            'status': 'disconnected',
            'severity': 'warning',
            'message': 'DHT22 terputus',
            'createdAt': '2026-12-07T09:59:45+07:00',
            'isSimulated': false,
          },
        ],
      });
      expect(device.isOnline, isFalse);
      expect(device.offlineAfterSeconds, 15);
      expect(device.notifications.single.eventId, 41);
    },
  );

  test(
    'SoftAP provisioning sends network credentials directly to the ESP32 API',
    () async {
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        expect(request.url.origin, 'http://192.168.4.1');
        if (request.method == 'POST' && request.url.path == '/api/config') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['ssid'], 'Rumah-2G');
          expect(body['password'], 'contoh-password');
          expect(body['backendBaseUrl'], 'http://192.168.1.22:8000');
          return http.Response(
            jsonEncode({
              'status': 'connecting',
              'message': 'Konfigurasi tersimpan',
            }),
            202,
          );
        }
        if (request.method == 'GET' &&
            request.url.path == '/api/config/status') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'message': 'Wi-Fi berhasil terhubung.',
              'configured': true,
              'wifiConnected': true,
              'apActive': true,
              'apSsid': 'SmartNFT-Setup',
              'apIp': '192.168.4.1',
            }),
            200,
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/api/config/finish') {
          return http.Response(jsonEncode({'status': 'success'}), 200);
        }
        return http.Response('Not Found', 404);
      });
      final api = ApiHydroponicDataSource(client: client);

      final configured = await api.sendProvisioningConfig(
        ssid: 'Rumah-2G',
        password: 'contoh-password',
        backendBaseUrl: '192.168.1.22:8000/',
      );
      expect(configured.status, 'connecting');

      final status = await api.getProvisioningStatus();
      expect(status.status, 'success');
      expect(status.message, 'Wi-Fi berhasil terhubung.');
      expect(status.wifiConnected, isTrue);
      expect(status.apSsid, 'SmartNFT-Setup');

      final finished = await api.finishProvisioning();
      expect(finished.status, 'success');
      expect(requests.map((request) => request.url.path).toList(), [
        '/api/config',
        '/api/config/status',
        '/api/config/finish',
      ]);
    },
  );

  test(
    'SoftAP reports invalid Wi-Fi credentials clearly and allows retry',
    () async {
      var configAttempts = 0;
      final client = MockClient((request) async {
        if (request.method == 'POST' && request.url.path == '/api/config') {
          configAttempts++;
          return http.Response(
            jsonEncode({
              'status': 'connecting',
              'message': 'Konfigurasi tersimpan; perangkat mencoba Wi-Fi.',
            }),
            202,
          );
        }
        if (request.method == 'GET' &&
            request.url.path == '/api/config/status') {
          return http.Response(
            jsonEncode({
              'status': 'failed',
              'message': 'Wi-Fi gagal terhubung. Periksa SSID/password atau jangkauan, lalu kirim ulang.',
              'wifiConnected': false,
              'apActive': true,
              'apSsid': 'SmartNFT-Setup',
              'apIp': '192.168.4.1',
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });
      final api = ApiHydroponicDataSource(client: client);

      final firstAttempt = await api.sendProvisioningConfig(
        ssid: 'Rumah-2G',
        password: 'sandi-salah',
        backendBaseUrl: 'http://192.168.1.22:8000',
      );
      expect(firstAttempt.status, 'connecting');

      final failedStatus = await api.getProvisioningStatus();
      expect(failedStatus.status, 'failed');
      expect(failedStatus.message, contains('Periksa SSID/password'));
      expect(failedStatus.apActive, isTrue);

      final retry = await api.sendProvisioningConfig(
        ssid: 'Rumah-2G',
        password: 'sandi-benar',
        backendBaseUrl: 'http://192.168.1.22:8000',
      );
      expect(retry.status, 'connecting');
      expect(configAttempts, 2);
    },
  );

  test('Pump actual state follows backend ON/OFF acknowledgement', () async {
    SharedPreferences.setMockInitialValues({});
    final storageService = await StorageService.init();
    var actualPumpOn = false;
    var desiredPumpOn = false;
    var ackStatus = 'idle';
    String? commandId;
    var commandNumber = 0;

    Map<String, dynamic> pumpState() => {
      'hasCommand': commandId != null,
      'commandId': commandId,
      'deviceId': 'esp32-nft-01',
      'desiredPumpState': desiredPumpOn ? 'ON' : 'OFF',
      'desiredPumpOn': desiredPumpOn,
      'ackStatus': ackStatus,
      'actualPumpOn': actualPumpOn,
      'actualRelayState': actualPumpOn ? 'RELAY_ON' : 'RELAY_OFF',
      'hardwareConnected': true,
    };

    final client = MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/api/telemetry/latest') {
        final snapshot = {
          'timestamp': DateTime.now().toIso8601String(),
          'airTemperatureC': 29.0,
          'humidityPercent': 68.0,
          'waterTemperatureC': 26.0,
          'tdsPpm': null,
          'tdsRaw': 1800,
          'tdsVoltage': 1.45,
          'waterSensorRaw': 1600,
          'waterLevelStatus': 'RAW',
          'flowLpm': 0.0,
          'pumpOn': actualPumpOn,
          'systemStatus': actualPumpOn ? 'normal' : 'pumpOff',
          'isSimulated': false,
          'sensorValidity': {'dht22': true, 'ds18b20': true},
        };
        return http.Response(
          jsonEncode({
            'status': 'ok',
            'hasData': true,
            'count': 1,
            'latest': snapshot,
            'history': [snapshot],
            'pumpState': pumpState(),
            'deviceStatus': {
              'deviceId': 'esp32-nft-01',
              'isOnline': true,
              'offlineAfterSeconds': 15,
              'sensorStatuses': {},
              'notifications': [],
            },
          }),
          200,
        );
      }
      if (request.method == 'POST' && request.url.path == '/api/pump/command') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        desiredPumpOn = body['desiredPumpState'] == 'ON';
        commandNumber++;
        commandId = 'cmd-app-$commandNumber';
        ackStatus = 'pending';
        return http.Response(jsonEncode(pumpState()), 200);
      }
      return http.Response('{}', 404);
    });
    final api = ApiHydroponicDataSource(
      baseUrl: 'http://192.168.1.22:8000',
      client: client,
    );
    final provider = HydroponicProvider(
      dataSource: MockHydroponicDataSource(),
      storageService: storageService,
      apiDataSource: api,
    );

    Future<void> waitForBackgroundSync() async {
      while (provider.isSyncing) {
        await Future<void>.delayed(Duration.zero);
      }
      await Future<void>.delayed(Duration.zero);
    }

    try {
      await provider.setDataSourceMode(DataSourceMode.backendApi);
      expect(provider.pumpOn, isFalse);

      await provider.togglePump();
      expect(provider.isPumpAckPending, isTrue);
      expect(provider.pumpOn, isFalse);
      await waitForBackgroundSync();

      actualPumpOn = true;
      ackStatus = 'command_received';
      await provider.syncFromBackend();
      expect(provider.pumpOn, isTrue);

      await provider.togglePump();
      expect(provider.isPumpAckPending, isTrue);
      expect(provider.pumpOn, isTrue);
      await waitForBackgroundSync();

      actualPumpOn = false;
      ackStatus = 'command_received';
      await provider.syncFromBackend();
      expect(provider.pumpOn, isFalse);
    } finally {
      provider.dispose();
    }
  });

  test('Pump API key is sent only as the X-API-Key header', () async {
    final client = MockClient((request) async {
      expect(request.headers['X-API-Key'], 'local-control-key');
      expect(request.body, isNot(contains('local-control-key')));
      return http.Response(
        jsonEncode({
          'hasCommand': true,
          'commandId': 'cmd-key-test',
          'deviceId': 'esp32-nft-01',
          'desiredPumpState': 'OFF',
          'desiredPumpOn': false,
          'ackStatus': 'pending',
        }),
        200,
      );
    });
    final api = ApiHydroponicDataSource(
      baseUrl: 'http://192.168.1.10:8000',
      client: client,
    );
    api.updateApiControlKey('local-control-key');
    final result = await api.sendPumpCommand(pumpOn: false);
    expect(result.commandId, 'cmd-key-test');
  });

  test('API key clears cleanly on reset and HTTP 401 gives clear message', () async {
    SharedPreferences.setMockInitialValues({});
    final storageService = await StorageService.init();
    final client = MockClient((request) async {
      return http.Response('{"detail":"Token tidak valid"}', 401);
    });
    final api = ApiHydroponicDataSource(
      baseUrl: 'http://192.168.1.10:8000',
      client: client,
    );
    final provider = HydroponicProvider(
      dataSource: MockHydroponicDataSource(),
      apiDataSource: api,
      storageService: storageService,
    );

    provider.setApiControlKey('kunci-sementara');
    expect(provider.apiControlKey, 'kunci-sementara');

    provider.clearApiControlKey();
    expect(provider.apiControlKey, '');
    expect(provider.apiKeyResetCounter, 1);

    expect(
      () => api.sendPumpCommand(pumpOn: false),
      throwsA(
        predicate<ApiException>(
          (e) =>
              e.message.contains('HTTP 401') &&
              e.message.contains('Pengaturan Lanjutan'),
        ),
      ),
    );
    provider.dispose();
  });

  testWidgets(
    'simulation scenarios preserve telemetry and sensor health contracts',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final storageService = await StorageService.init();
      final dataSource = MockHydroponicDataSource();
      final provider = HydroponicProvider(
        dataSource: dataSource,
        storageService: storageService,
      );
      try {
        expect(SimulationScenario.values, hasLength(13));

        await provider.setScenario(SimulationScenario.normal);
        expect(provider.snapshot.sensorStatus('tds'), 'normal');
        expect(provider.snapshot.isSimulated, isTrue);

        await provider.setScenario(SimulationScenario.lowWater);
        expect(provider.snapshot.waterSensorRaw, lessThan(1000));
        expect(provider.snapshot.waterLevelStatus, contains('RAW'));

        await provider.setScenario(SimulationScenario.noFlow);
        expect(provider.pumpOn, isTrue);
        expect(provider.snapshot.flowLpm, 0.0);
        expect(
          provider.snapshot.sensorStatus('flow'),
          'suspected_disconnected',
        );
        expect(provider.snapshot.isSensorValid('flow'), isTrue);
        expect(provider.snapshot.systemStatus, SystemStatus.flowError);

        await provider.setScenario(SimulationScenario.flowPumpOff);
        expect(provider.pumpOn, isFalse);
        expect(provider.snapshot.flowLpm, 0.0);
        expect(provider.snapshot.systemStatus, SystemStatus.pumpOff);

        await provider.setScenario(SimulationScenario.esp32Offline);
        expect(provider.scenario, SimulationScenario.esp32Offline);
        expect(provider.snapshot.sensorStatus('dht22'), 'normal');

        await provider.setScenario(SimulationScenario.dht22Disconnected);
        expect(provider.snapshot.isSensorValid('dht22'), isFalse);
        expect(provider.snapshot.isSensorValid('ds18b20'), isTrue);
        await provider.setScenario(SimulationScenario.ds18b20Disconnected);
        expect(provider.snapshot.isSensorValid('ds18b20'), isFalse);
        await provider.setScenario(SimulationScenario.tdsDisconnected);
        expect(provider.snapshot.tdsRaw, isNull);
        expect(provider.snapshot.isSensorValid('tds'), isFalse);
        await provider.setScenario(SimulationScenario.waterLevelDisconnected);
        expect(provider.snapshot.isSensorValid('waterLevel'), isFalse);

        await provider.setScenario(SimulationScenario.tdsRawZero);
        expect(provider.snapshot.tdsRaw, 0);
        expect(provider.snapshot.isSensorValid('tds'), isTrue);
        await provider.setScenario(SimulationScenario.waterLevelRawZero);
        expect(provider.snapshot.waterSensorRaw, 0);
        expect(provider.snapshot.isSensorValid('waterLevel'), isTrue);

        final actualPumpBeforeAck = provider.pumpOn;
        await provider.setScenario(SimulationScenario.ackTimeout);
        expect(provider.isPumpAckPending, isTrue);
        expect(provider.canSendPumpCommand, isFalse);
        await tester.pump(const Duration(milliseconds: 9999));
        expect(provider.isPumpAckTimedOut, isFalse);
        await tester.pump(const Duration(milliseconds: 1));
        expect(provider.isPumpAckTimedOut, isTrue);
        expect(provider.pumpOn, actualPumpBeforeAck);

        await provider.setScenario(SimulationScenario.sensorRecovery);
        expect(provider.snapshot.sensorStatus('dht22'), 'recovering');
        final recovered = dataSource.getNextSnapshot(
          pumpOn: provider.pumpOn,
          scenario: SimulationScenario.sensorRecovery,
          tick: 3,
        );
        expect(recovered.sensorStatus('dht22'), 'normal');
        expect(recovered.sensorStatus('tds'), 'normal');
      } finally {
        provider.dispose();
      }
    },
  );

  test(
    'Wi-Fi scan, deferred SoftAP finish, and LAN discovery parse correctly',
    () async {
      final client = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.toString() == 'http://192.168.4.1/api/config/scan') {
          return http.Response(
            jsonEncode({
              'networks': [
                {'ssid': 'POCO M7 Pro 5G', 'rssi': -44, 'secured': true},
                {'ssid': 'Tetangga', 'rssi': -81, 'secured': true},
              ],
            }),
            200,
          );
        }
        if (request.method == 'POST' &&
            request.url.toString() == 'http://192.168.4.1/api/config/finish') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['allowDeferredConnect'], isTrue);
          return http.Response(
            jsonEncode({
              'status': 'connecting',
              'deferred': true,
              'message': 'SoftAP ditutup; ESP32 menunggu Hotspot aktif.',
            }),
            200,
          );
        }
        if (request.method == 'GET' &&
            request.url.toString() == 'http://10.136.131.10:8000/') {
          return http.Response(
            jsonEncode({
              'service': 'Smart NFT Hidroponik Local API',
              'status': 'ok',
              'docs': '/docs',
            }),
            200,
          );
        }
        if (request.method == 'GET' &&
            request.url.toString() == 'http://10.136.131.1:8000/') {
          return http.Response('not smart nft', 404);
        }
        return http.Response('not found', 404);
      });

      final api = ApiHydroponicDataSource(
        baseUrl: 'http://10.136.131.99:8000',
        client: client,
      );

      final networks = await api.scanProvisioningWifi();
      expect(networks, hasLength(2));
      expect(networks.first.ssid, 'POCO M7 Pro 5G');
      expect(networks.first.rssi, -44);

      final deferredReply = await api.finishProvisioning(
        allowDeferredConnect: true,
      );
      expect(deferredReply.status, 'connecting');
      expect(deferredReply.message, contains('Hotspot'));

      expect(
        ApiHydroponicDataSource.parseDiscoveryBeacon(
          jsonEncode({
            'service': 'smart-nft-backend',
            'ip': '10.136.131.10',
            'port': 8000,
            'url': 'http://10.136.131.10:8000',
          }),
        ),
        'http://10.136.131.10:8000',
      );
      expect(
        ApiHydroponicDataSource.parseDiscoveryBeacon('{"service":"other"}'),
        isNull,
      );

      final candidates = ApiHydroponicDataSource.buildSubnetCandidates(
        ['192.168.56.1', '10.136.131.12', '127.0.0.1'],
        maxSubnets: 1,
      );
      expect(candidates.first, 'http://10.136.131.1:8000');
      expect(candidates, contains('http://10.136.131.10:8000'));
      expect(candidates, isNot(contains('http://10.136.131.12:8000')));

      final storage = await StorageService.init();
      final provider = HydroponicProvider(
        dataSource: MockHydroponicDataSource(),
        storageService: storage,
        apiDataSource: api,
      );
      try {
        final discovered = await provider.discoverBackendUrl(
          skipUdp: true,
          overrideCandidateUrls: [
            'http://10.136.131.1:8000',
            'http://10.136.131.10:8000',
          ],
        );
        expect(discovered.success, isTrue);
        expect(provider.backendUrl, 'http://10.136.131.10:8000');
        expect(storage.loadBackendUrl(), 'http://10.136.131.10:8000');
      } finally {
        provider.dispose();
      }
    },
  );

  testWidgets(
    'SettingsScreen renders Cari Otomatis, device actions, and Pindai Wi-Fi',
    (tester) async {
      await initializeDateFormatting('id_ID');
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.init();
      final provider = HydroponicProvider(
        dataSource: MockHydroponicDataSource(),
        storageService: storage,
      );
      try {
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: provider,
            child: const MaterialApp(home: Scaffold(body: SettingsScreen())),
          ),
        );
        await tester.pumpAndSettle();

        // Buka section Atur Wi-Fi Alat
        final wifiTile = find.text('Atur Wi-Fi Alat');
        await tester.scrollUntilVisible(
          wifiTile,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(wifiTile);
        await tester.pumpAndSettle();
        expect(find.text('Pindai Wi-Fi'), findsOneWidget);
        expect(find.text('Kirim ke ESP32'), findsOneWidget);
        expect(find.text('Tutup Setup'), findsOneWidget);

        // Beralih ke mode Perangkat (Wi-Fi) untuk menampilkan SERVER & PERANGKAT
        await tester.scrollUntilVisible(
          find.text('Perangkat (Wi-Fi)'),
          -300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Perangkat (Wi-Fi)'));
        await tester.pumpAndSettle();

        expect(find.text('Cari Otomatis'), findsOneWidget);
        expect(find.text('Tes Koneksi'), findsOneWidget);
        expect(find.text('Update OTA'), findsOneWidget);
        expect(find.text('Atur Wi-Fi'), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        provider.dispose();
      }
    },
  );

  test(
    'Remote SoftAP trigger and OTA command parse metadata and ACK state',
    () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.init();
      var pollCount = 0;

      final client = MockClient((request) async {
        if (request.method == 'POST' &&
            request.url.path == '/api/device/command') {
          expect(request.headers['X-API-Key'], 'kontrol-rahasia');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final action = body['action'] as String;
          return http.Response(
            jsonEncode({
              'status': 'ok',
              'hasCommand': true,
              'commandId': 'dev-$action-1',
              'deviceId': 'esp32-nft-01',
              'action': action,
              'otaBaseUrl': body['otaBaseUrl'],
              'ackStatus': 'pending',
            }),
            200,
          );
        }
        if (request.method == 'GET' &&
            request.url.path == '/api/device/command/latest') {
          pollCount++;
          return http.Response(
            jsonEncode({
              'status': 'ok',
              'hasCommand': true,
              'commandId': 'dev-open_setup_ap-1',
              'deviceId': 'esp32-nft-01',
              'action': 'open_setup_ap',
              'ackStatus': pollCount == 1 ? 'executed' : 'up_to_date',
              'note': pollCount == 1
                  ? 'SoftAP SmartNFT-Setup aktif.'
                  : 'Firmware sudah versi terbaru (v1.0.0).',
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final status = DeviceStatus.fromJson({
        'deviceId': 'esp32-nft-01',
        'isOnline': true,
        'offlineAfterSeconds': 15,
        'firmwareVersion': '1.0.0',
        'wifiSsid': 'SRI-ALDI-ATAS',
        'localIp': '192.168.1.25',
        'sensorStatuses': {},
        'notifications': [],
      });
      expect(status.firmwareVersion, '1.0.0');
      expect(status.wifiSsid, 'SRI-ALDI-ATAS');
      expect(status.localIp, '192.168.1.25');

      final api = ApiHydroponicDataSource(
        baseUrl: 'http://192.168.1.9:8000',
        client: client,
      )..updateApiControlKey('kontrol-rahasia');
      final provider = HydroponicProvider(
        dataSource: MockHydroponicDataSource(),
        storageService: storage,
        apiDataSource: api,
      );
      try {
        final apRes = await provider.triggerRemoteSetupAp(
          pollDelay: Duration.zero,
          maxPollAttempts: 2,
        );
        expect(apRes.ackStatus, 'executed');
        expect(provider.pumpOn, isFalse);

        final otaRes = await provider.triggerRemoteOtaCheck(
          otaBaseUrl: 'https://example.github.io/smart-nft',
          pollDelay: Duration.zero,
          maxPollAttempts: 2,
        );
        expect(otaRes.ackStatus, 'up_to_date');
      } finally {
        provider.dispose();
      }
    },
  );

  testWidgets(
    'MiniFlowChart clips and autoscales high flow spikes cleanly',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: MiniFlowChart(
                flowHistory: const [0.0, 1.94, 12.61, 0.0],
                currentFlow: 0.0,
                onSeeMonitoring: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('16'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'HydroponicProvider syncs pump OFF if newer telemetry overrides stale ACK after reboot',
    () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.init();
      final ackTime = DateTime(2026, 12, 10, 13, 32, 48);
      final telemetryTime = DateTime(2026, 12, 10, 13, 39, 48);

      final client = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/api/telemetry/latest') {
          final snapshot = {
            'timestamp': telemetryTime.toIso8601String(),
            'airTemperatureC': 32.8,
            'humidityPercent': 71.0,
            'waterTemperatureC': 32.3,
            'tdsPpm': null,
            'tdsRaw': 0,
            'tdsVoltage': 0.142,
            'waterSensorRaw': 0,
            'waterLevelStatus': 'RAW belum dikalibrasi',
            'flowLpm': 0.0,
            'pumpOn': false,
            'systemStatus': 'pumpOff',
            'isSimulated': false,
            'sensorValidity': {'dht22': true, 'ds18b20': true, 'flow': true},
          };
          return http.Response(
            jsonEncode({
              'status': 'ok',
              'hasData': true,
              'count': 1,
              'latest': snapshot,
              'history': [snapshot],
              'pumpState': {
                'hasCommand': true,
                'commandId': 'cmd-stale-on',
                'deviceId': 'esp32-nft-01',
                'desiredPumpState': 'ON',
                'desiredPumpOn': true,
                'ackStatus': 'command_received',
                'actualPumpOn': true,
                'actualRelayState': 'RELAY_ON',
                'hardwareConnected': true,
                'ackAt': ackTime.toIso8601String(),
              },
              'deviceStatus': {
                'deviceId': 'esp32-nft-01',
                'isOnline': true,
                'offlineAfterSeconds': 15,
                'sensorStatuses': {},
                'notifications': [],
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final provider = HydroponicProvider(
        dataSource: MockHydroponicDataSource(),
        storageService: storage,
        apiDataSource: ApiHydroponicDataSource(
          baseUrl: 'http://192.168.0.4:8000',
          client: client,
        ),
      );
      try {
        await provider.setDataSourceMode(DataSourceMode.backendApi);
        await provider.syncFromBackend();
        expect(provider.pumpOn, isFalse);
      } finally {
        provider.dispose();
      }
    },
  );

  test(
    'HydroponicProvider syncs pump OFF from fresh telemetry after OFF command timeout',
    () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.init();
      var cmdAckStatus = 'command_received';
      var cmdDesired = 'ON';
      var cmdDesiredOn = true;
      bool? cmdActualPumpOn = true;
      DateTime? cmdCreatedAt = DateTime(2026, 12, 18, 15, 53, 52);
      DateTime? cmdAckAt = DateTime(2026, 12, 18, 15, 53, 54);
      var telemetryPumpOn = true;
      var telemetryTime = DateTime(2026, 12, 18, 15, 54, 2);

      final client = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/api/telemetry/latest') {
          final snapshot = {
            'timestamp': telemetryTime.toIso8601String(),
            'airTemperatureC': 30.7,
            'humidityPercent': 82.0,
            'waterTemperatureC': 30.2,
            'tdsPpm': null,
            'tdsRaw': 300,
            'tdsVoltage': 0.42,
            'waterSensorRaw': 4095,
            'waterLevelStatus': 'RAW belum dikalibrasi',
            'flowLpm': telemetryPumpOn ? 1.2 : 0.0,
            'pumpOn': telemetryPumpOn,
            'systemStatus': telemetryPumpOn ? 'normal' : 'pumpOff',
            'isSimulated': false,
            'sensorValidity': {'dht22': true, 'ds18b20': true, 'flow': true},
          };
          return http.Response(
            jsonEncode({
              'status': 'ok',
              'hasData': true,
              'count': 1,
              'latest': snapshot,
              'history': [snapshot],
              'pumpState': {
                'hasCommand': true,
                'commandId': 'cmd-off-timeout',
                'deviceId': 'esp32-nft-01',
                'desiredPumpState': cmdDesired,
                'desiredPumpOn': cmdDesiredOn,
                'ackStatus': cmdAckStatus,
                'actualPumpOn': cmdActualPumpOn,
                'actualRelayState': cmdActualPumpOn == null
                    ? null
                    : (cmdActualPumpOn ? 'RELAY_ON' : 'RELAY_OFF'),
                'hardwareConnected': cmdActualPumpOn == null ? null : true,
                'createdAt': cmdCreatedAt?.toIso8601String(),
                'ackAt': cmdAckAt?.toIso8601String(),
              },
              'deviceStatus': {
                'deviceId': 'esp32-nft-01',
                'isOnline': true,
                'offlineAfterSeconds': 15,
                'sensorStatuses': {},
                'notifications': [],
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final provider = HydroponicProvider(
        dataSource: MockHydroponicDataSource(),
        storageService: storage,
        apiDataSource: ApiHydroponicDataSource(
          baseUrl: 'http://192.168.1.9:8000',
          client: client,
        ),
      );
      try {
        await provider.setDataSourceMode(DataSourceMode.backendApi);
        await provider.syncFromBackend();
        expect(provider.pumpOn, isTrue);

        // Simulasikan perintah OFF mengalami timeout saat ESP32 reboot,
        // lalu ESP32 kembali mengirim telemetri pumpOff setelah perintah dibuat.
        cmdDesired = 'OFF';
        cmdDesiredOn = false;
        cmdAckStatus = 'timeout';
        cmdActualPumpOn = null;
        cmdCreatedAt = DateTime(2026, 12, 18, 15, 54, 27);
        cmdAckAt = DateTime(2026, 12, 18, 15, 54, 38);
        telemetryPumpOn = false;
        telemetryTime = DateTime(2026, 12, 18, 15, 55, 2);

        await provider.syncFromBackend();
        expect(provider.pumpOn, isFalse);
      } finally {
        provider.dispose();
      }
    },
  );

  testWidgets(
    'All tabs and simulation scenarios render cleanly on narrow phone width',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(720, 1600);
      tester.view.devicePixelRatio = 2.0; // 360x800 dp
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.init();
      final provider = HydroponicProvider(
        dataSource: MockHydroponicDataSource(),
        storageService: storage,
      );

      try {
        await tester.pumpWidget(
          MultiProvider(
            providers: [ChangeNotifierProvider.value(value: provider)],
            child: const SmartNftApp(),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        for (final sc in SimulationScenario.values) {
          await provider.setScenario(sc);
          await tester.pump(const Duration(milliseconds: 50));
          expect(
            tester.takeException(),
            isNull,
            reason: 'Dashboard error on scenario ${sc.id}',
          );
        }

        // Cek tab Monitoring dengan chip TDS & suhu
        await provider.setScenario(SimulationScenario.normal);
        await tester.tap(find.text('Monitoring'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('TDS').first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Cek tab Riwayat
        await tester.tap(find.text('Riwayat'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Cek tab Pengaturan & buka semua section collapsible
        await tester.tap(find.text('Pengaturan'));
        await tester.pumpAndSettle();
        for (final title in [
          'Atur Wi-Fi Alat',
          'Skenario Simulasi',
          'Pengaturan Lanjutan',
        ]) {
          final tile = find.text(title);
          await tester.scrollUntilVisible(
            tile,
            250,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(tile);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'Error expanding $title');
        }
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        provider.dispose();
      }
    },
  );
}
