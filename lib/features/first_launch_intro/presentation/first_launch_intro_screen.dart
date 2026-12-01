import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lottie/lottie.dart';
import 'package:speedygo_driver_app/app/router/driver_bootstrap_controller.dart';
import 'package:speedygo_driver_app/core/constants/app_strings.dart';
import 'package:speedygo_driver_app/core/constants/driver_assets.dart';
import 'package:speedygo_driver_app/core/design_system/driver_tokens.dart';
import 'package:speedygo_driver_app/core/locale/locale_controller.dart';
import 'package:speedygo_driver_app/features/first_launch_intro/application/first_launch_intro_controller.dart';

class FirstLaunchIntroScreen extends ConsumerStatefulWidget {
  const FirstLaunchIntroScreen({super.key, this.initialPage = 0});

  final int initialPage;

  @override
  ConsumerState<FirstLaunchIntroScreen> createState() =>
      _FirstLaunchIntroScreenState();
}

class _FirstLaunchIntroScreenState extends ConsumerState<FirstLaunchIntroScreen>
    with TickerProviderStateMixin {
  static const _pageCount = 3;
  static const _paper = Color(0xFFFCFDF9);
  static const _ink = Color(0xFF142540);
  static const _posterFrame = 120 / 300;

  late final PageController _pageController;
  late final AnimationController _lottie0;
  late final AnimationController _lottie1;
  late final AnimationController _lottie2;
  var _page = 0;
  var _completing = false;
  String? _error;

  List<AnimationController> get _lotties => [_lottie0, _lottie1, _lottie2];

  @override
  void initState() {
    super.initState();
    _page = widget.initialPage.clamp(0, _pageCount - 1);
    _pageController = PageController(initialPage: _page);
    _lottie0 = AnimationController(vsync: this);
    _lottie1 = AnimationController(vsync: this);
    _lottie2 = AnimationController(vsync: this);
  }

  @override
  void dispose() {
    for (final c in _lotties) {
      c.dispose();
    }
    _pageController.dispose();
    super.dispose();
  }

  void _sync(int index, {required bool reduceMotion}) {
    for (var i = 0; i < _lotties.length; i++) {
      final c = _lotties[i];
      if (i != index) {
        c.stop();
        continue;
      }
      if (c.duration == null) continue;
      if (reduceMotion) {
        c.value = _posterFrame.clamp(0.0, 1.0);
        c.stop();
      } else if (!c.isAnimating) {
        c.repeat();
      }
    }
  }

  Future<void> _goTo(int page) async {
    if (_completing || page < 0 || page >= _pageCount) return;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    setState(() => _page = page);
    if (reduceMotion) {
      _pageController.jumpToPage(page);
    } else {
      await _pageController.animateToPage(
        page,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
    _sync(page, reduceMotion: reduceMotion);
  }

  Future<void> _onPrimary() async {
    if (_completing) return;
    if (_page < _pageCount - 1) {
      await _goTo(_page + 1);
      return;
    }
    await _finishIntro();
  }

  Future<void> _onSkip() async {
    if (_completing || _page >= _pageCount - 1) return;
    await _finishIntro();
  }

  Future<void> _finishIntro() async {
    if (_completing) return;
    setState(() {
      _completing = true;
      _error = null;
    });
    try {
      await ref.read(firstLaunchIntroCompletedProvider.notifier).complete();
      if (!mounted) return;
      final target = await ref
          .read(driverNavSnapshotProvider.notifier)
          .resolveAfterSession();
      if (!mounted) return;
      context.go(target);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _completing = false;
        _error = AppStrings.unexpectedError;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(localeControllerProvider);
    final textScale = MediaQuery.textScalerOf(context)
        .clamp(minScaleFactor: 1.0, maxScaleFactor: 1.3);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final forwardIcon = isRtl ? Icons.arrow_back : Icons.arrow_forward;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _sync(_page, reduceMotion: reduceMotion);
    });

    final pages = [
      (
        DriverAssets.firstLaunchIntro1,
        AppStrings.firstLaunchIntroPage1Title,
        AppStrings.firstLaunchIntroPage1Body,
        AppStrings.firstLaunchIntroPage1Alt,
      ),
      (
        DriverAssets.firstLaunchIntro2,
        AppStrings.firstLaunchIntroPage2Title,
        AppStrings.firstLaunchIntroPage2Body,
        AppStrings.firstLaunchIntroPage2Alt,
      ),
      (
        DriverAssets.firstLaunchIntro3,
        AppStrings.firstLaunchIntroPage3Title,
        AppStrings.firstLaunchIntroPage3Body,
        AppStrings.firstLaunchIntroPage3Alt,
      ),
    ];

    return PopScope(
      canPop: _page == 0 && !_completing,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _completing) return;
        if (_page > 0) {
          _goTo(_page - 1);
        }
      },
      child: Scaffold(
        key: const Key('first_launch_intro_screen'),
        backgroundColor: _paper,
        body: MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScale),
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    DriverTokens.edgeMargin,
                    8,
                    DriverTokens.edgeMargin,
                    0,
                  ),
                  child: Row(
                    children: [
                      Image.asset(
                        DriverAssets.logo,
                        key: const Key('first_launch_intro_logo'),
                        width: 44,
                        height: 44,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.high,
                        semanticLabel: AppStrings.appName,
                      ),
                      const Spacer(),
                      if (_page < _pageCount - 1)
                        TextButton(
                          key: const Key('first_launch_intro_skip'),
                          onPressed: _completing ? null : _onSkip,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(
                              DriverTokens.touchTarget,
                              DriverTokens.touchTarget,
                            ),
                            foregroundColor: const Color(0xFF0A4096),
                          ),
                          child: Text(AppStrings.firstLaunchIntroSkip),
                        )
                      else
                        const SizedBox(
                          width: DriverTokens.touchTarget,
                          height: DriverTokens.touchTarget,
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: PageView.builder(
                    key: const Key('first_launch_intro_pager'),
                    controller: _pageController,
                    itemCount: _pageCount,
                    onPageChanged: (index) {
                      if (_completing) return;
                      setState(() => _page = index);
                      _sync(index, reduceMotion: reduceMotion);
                    },
                    itemBuilder: (context, index) {
                      final page = pages[index];
                      final lottie = _lotties[index];
                      return Padding(
                        key: Key('first_launch_intro_page_$index'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: DriverTokens.edgeMargin,
                        ),
                        child: Column(
                          children: [
                            Expanded(
                              flex: 11,
                              child: Semantics(
                                label: page.$4,
                                image: true,
                                child: Lottie.asset(
                                  page.$1,
                                  key: Key(
                                    'first_launch_intro_illustration_$index',
                                  ),
                                  controller: lottie,
                                  fit: BoxFit.contain,
                                  onLoaded: (composition) {
                                    lottie.duration = composition.duration;
                                    if (!mounted) return;
                                    if (index == _page) {
                                      _sync(
                                        index,
                                        reduceMotion: reduceMotion,
                                      );
                                    } else {
                                      lottie
                                        ..value = 0
                                        ..stop();
                                    }
                                  },
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              page.$2,
                              key: Key('first_launch_intro_title_$index'),
                              textAlign: TextAlign.start,
                              style: const TextStyle(
                                color: _ink,
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              page.$3,
                              key: Key('first_launch_intro_body_$index'),
                              textAlign: TextAlign.start,
                              style: const TextStyle(
                                color: DriverTokens.textSecondary,
                                fontSize: 15,
                                fontWeight: FontWeight.w400,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    DriverTokens.edgeMargin,
                    8,
                    DriverTokens.edgeMargin,
                    16,
                  ),
                  child: Column(
                    children: [
                      Semantics(
                        label: AppStrings.firstLaunchIntroPageSemantics(
                          _page + 1,
                          _pageCount,
                        ),
                        child: _PageIndicator(
                          key: const Key('first_launch_intro_indicator'),
                          page: _page,
                          count: _pageCount,
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (_error != null) ...[
                        Text(
                          _error!,
                          key: const Key('first_launch_intro_error'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: DriverTokens.danger,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      SizedBox(
                        width: double.infinity,
                        height: DriverTokens.actionHeight,
                        child: FilledButton(
                          key: const Key('first_launch_intro_primary'),
                          onPressed: _completing ? null : _onPrimary,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0A4096),
                            foregroundColor: DriverTokens.onPrimary,
                            disabledBackgroundColor: const Color(0xFF0A4096)
                                .withValues(alpha: 0.55),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                          ),
                          child: _completing
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: DriverTokens.onPrimary,
                                  ),
                                )
                              : Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        _page == _pageCount - 1
                                            ? AppStrings.firstLaunchIntroStart
                                            : AppStrings.firstLaunchIntroNext,
                                        textAlign: TextAlign.start,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 16,
                                        ),
                                      ),
                                    ),
                                    Icon(forwardIcon, size: 20),
                                  ],
                                ),
                        ),
                      ),
                      if (kDebugMode)
                        TextButton(
                          key: const Key('first_launch_intro_qa_reset'),
                          onPressed: () async {
                            await ref
                                .read(
                                  firstLaunchIntroCompletedProvider.notifier,
                                )
                                .resetForTests();
                            if (mounted) {
                              setState(() {
                                _completing = false;
                                _page = 0;
                              });
                              _pageController.jumpToPage(0);
                            }
                          },
                          child: const Text('QA reset onboarding'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PageIndicator extends StatelessWidget {
  const _PageIndicator({super.key, required this.page, required this.count});

  final int page;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            key: Key('first_launch_intro_dot_$i'),
            duration: const Duration(milliseconds: 220),
            margin: const EdgeInsets.symmetric(horizontal: 4),
            width: i == page ? 22 : 8,
            height: 8,
            decoration: BoxDecoration(
              color: i == page
                  ? const Color(0xFF0A4096)
                  : const Color(0xFFB8C7E8),
              borderRadius: BorderRadius.circular(8),
            ),
          ),
      ],
    );
  }
}

