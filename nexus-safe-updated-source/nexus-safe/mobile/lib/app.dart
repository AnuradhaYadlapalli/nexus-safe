import 'package:flutter/material.dart';

import 'screens/home_screen.dart';
import 'services/api_client.dart';
import 'services/assistance_service.dart';
import 'services/location_service.dart';
import 'services/monitoring_service.dart';
import 'services/settings_store.dart';
import 'services/voice_service.dart';
import 'theme.dart';
import 'widgets/common.dart';

class NexusSafeApp extends StatelessWidget {
  const NexusSafeApp({
    super.key,
    required this.api,
    required this.location,
    required this.monitoring,
    required this.assistance,
    required this.voice,
    required this.settings,
  });

  final ApiClient api;
  final LocationService location;
  final MonitoringService monitoring;
  final AssistanceService assistance;
  final VoiceAssistanceService voice;
  final SettingsStore settings;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      api: api,
      location: location,
      monitoring: monitoring,
      assistance: assistance,
      voice: voice,
      settings: settings,
      child: MaterialApp(
        title: 'Nexus Safe',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: const HomeScreen(),
      ),
    );
  }
}
