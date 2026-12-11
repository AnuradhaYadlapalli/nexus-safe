import 'package:flutter/material.dart';

import 'app.dart';
import 'services/api_client.dart';
import 'services/assistance_service.dart';
import 'services/location_service.dart';
import 'services/monitoring_service.dart';
import 'services/settings_store.dart';
import 'services/voice_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final settings = SettingsStore();
  final baseUrl = await settings.loadBaseUrl();
  final api = ApiClient(baseUrl: baseUrl);

  runApp(
    NexusSafeApp(
      api: api,
      location: LocationService(),
      monitoring: MonitoringService(api),
      assistance: AssistanceService(),
      voice: VoiceAssistanceService(),
      settings: settings,
    ),
  );
}
