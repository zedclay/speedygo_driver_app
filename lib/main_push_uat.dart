import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speedygo_driver_app/app/app.dart';
import 'package:speedygo_driver_app/core/locale/locale_controller.dart';
import 'package:speedygo_driver_app/core/storage/session_store.dart';
import 'package:speedygo_driver_app/features/auth/application/auth_infrastructure.dart';
import 'package:speedygo_driver_app/features/auth/data/models.dart';
import 'package:speedygo_driver_app/features/notifications/application/driver_push_controller.dart';
import 'package:speedygo_driver_app/features/notifications/data/push_messaging_gateway.dart';

/// Local UAT entrypoint for Android Push (session via dart-define-from-file).
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const accessToken = String.fromEnvironment('C12_ACCESS_TOKEN');
  const refreshToken = String.fromEnvironment('C12_REFRESH_TOKEN');
  if (accessToken.isEmpty || refreshToken.isEmpty) {
    throw StateError('C12_ACCESS_TOKEN/C12_REFRESH_TOKEN required');
  }
  final push = await FirebasePushMessagingGateway.bootstrap();
  final session = MemorySessionStore();
  await session.write(
    TokenPair(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresIn: 3600,
      tokenType: 'Bearer',
    ),
  );
  final container = ProviderContainer(
    overrides: [
      pushMessagingGatewayProvider.overrideWithValue(push),
      sessionStoreProvider.overrideWithValue(session),
      splashMinDurationProvider.overrideWithValue(Duration.zero),
    ],
  );
  await container.read(localeControllerProvider.notifier).restore();
  runApp(
    UncontrolledProviderScope(container: container, child: const SpeedyGoApp()),
  );
}
