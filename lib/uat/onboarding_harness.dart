import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speedygo_driver_app/core/constants/app_strings.dart';
import 'package:speedygo_driver_app/core/locale/locale_controller.dart';
import 'package:speedygo_driver_app/features/first_launch_intro/application/first_launch_intro_controller.dart';
import 'package:speedygo_driver_app/features/first_launch_intro/application/first_launch_intro_store.dart';
import 'package:speedygo_driver_app/features/first_launch_intro/presentation/first_launch_intro_screen.dart';

/// Debug/UAT-only: first-launch intro only.
/// flutter run -t lib/uat/onboarding_harness.dart -d emulator-5554 \
///   --dart-define=UAT_LOCALE=fr --dart-define=UAT_PAGE=0
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const localeCode = String.fromEnvironment('UAT_LOCALE', defaultValue: 'fr');
  const pageRaw = int.fromEnvironment('UAT_PAGE', defaultValue: 0);
  final code = localeCode == 'ar' ? 'ar' : 'fr';
  final page = pageRaw.clamp(0, 2);
  AppStrings.bind(code);

  final store = MemoryFirstLaunchIntroStore(completed: false);

  runApp(
    ProviderScope(
      overrides: [
        firstLaunchIntroStoreProvider.overrideWithValue(store),
      ],
      child: _Harness(localeCode: code, initialPage: page),
    ),
  );
}

class _Harness extends ConsumerStatefulWidget {
  const _Harness({required this.localeCode, required this.initialPage});
  final String localeCode;
  final int initialPage;

  @override
  ConsumerState<_Harness> createState() => _HarnessState();
}

class _HarnessState extends ConsumerState<_Harness> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await ref
          .read(localeControllerProvider.notifier)
          .setLocale(widget.localeCode);
      await ref.read(firstLaunchIntroCompletedProvider.notifier).restore();
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      locale: Locale(widget.localeCode),
      home: FirstLaunchIntroScreen(initialPage: widget.initialPage),
    );
  }
}
