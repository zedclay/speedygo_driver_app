import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:speedygo_driver_app/core/constants/app_strings.dart';
import 'package:speedygo_driver_app/core/constants/driver_assets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('driver onboarding Lottie JSON assets are present', () async {
    for (final asset in [
      DriverAssets.firstLaunchIntro1,
      DriverAssets.firstLaunchIntro2,
      DriverAssets.firstLaunchIntro3,
    ]) {
      final raw = await rootBundle.loadString(asset);
      expect(raw.contains('"layers"'), isTrue, reason: asset);
      expect(raw.contains('http'), isFalse, reason: 'no remote refs in $asset');
      expect(raw.length, greaterThan(1000), reason: asset);
    }
  });

  testWidgets('driver FR copy matches package (no earnings promise)', (tester) async {
    AppStrings.bind('fr');
    expect(AppStrings.firstLaunchIntroPage3Title.toLowerCase().contains('gains'), isFalse);
    expect(AppStrings.firstLaunchIntroPage3Body.toLowerCase().contains('revenu'), isFalse);
    expect(AppStrings.firstLaunchIntroNext, 'Continuer');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Lottie.asset(
            DriverAssets.firstLaunchIntro1,
            animate: false,
          ),
        ),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(find.byType(Lottie), findsOneWidget);
  });
}
