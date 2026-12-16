import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:speedygo_driver_app/core/constants/app_strings.dart';
import 'package:speedygo_driver_app/core/design_system/driver_tokens.dart';
import 'package:speedygo_driver_app/features/onboarding/application/onboarding_controller.dart';
import 'package:speedygo_driver_app/features/onboarding/application/onboarding_flow.dart';
import 'package:speedygo_driver_app/features/onboarding/presentation/onboarding_scaffold.dart';
import 'package:speedygo_driver_app/features/profile/data/driver_profile_api.dart';

/// Step 4 — vehicle form. Types: MOTORCYCLE | SCOOTER | CAR (no bicycle).
class OnboardingVehicleScreen extends ConsumerStatefulWidget {
  const OnboardingVehicleScreen({super.key, this.popOnSave = false});

  /// When opened from Profile → Vehicle, return instead of advancing.
  final bool popOnSave;

  @override
  ConsumerState<OnboardingVehicleScreen> createState() =>
      _OnboardingVehicleScreenState();
}

class _OnboardingVehicleScreenState extends ConsumerState<OnboardingVehicleScreen>
    with OnboardingLoader {
  final _formKey = GlobalKey<FormState>();
  final _plate = TextEditingController();
  final _model = TextEditingController();
  final _color = TextEditingController();
  final _plateFocus = FocusNode();
  final _modelFocus = FocusNode();
  final _colorFocus = FocusNode();
  String _type = driverVehicleTypes.first;
  bool _prefilled = false;
  String? _plateError;

  @override
  void initState() {
    super.initState();
    // Drop document-upload success carried from the previous step.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(onboardingControllerProvider.notifier).clearMessages();
    });
  }

  @override
  void dispose() {
    _plate.dispose();
    _model.dispose();
    _color.dispose();
    _plateFocus.dispose();
    _modelFocus.dispose();
    _colorFocus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final plate = _plate.text.trim();
    final model = _model.text.trim();
    if (plate.isEmpty || model.isEmpty) {
      setState(() => _plateError = AppStrings.fullNameInvalid);
      return;
    }
    setState(() => _plateError = null);
    final ok = await ref.read(onboardingControllerProvider.notifier).saveVehicle(
      type: _type,
      plateNumber: plate,
      model: model,
      color: _color.text.trim(),
    );
    if (!ok || !mounted) return;
    if (widget.popOnSave) {
      Navigator.of(context).maybePop();
      return;
    }
    final me = ref.read(onboardingControllerProvider).me;
    context.go(
      me == null ? onboardingRouteFor(null) : nextIncompleteStepRoute(me),
    );
  }

  IconData _iconFor(String type) {
    switch (type) {
      case 'MOTORCYCLE':
        return Icons.two_wheeler;
      case 'SCOOTER':
        return Icons.electric_scooter;
      case 'CAR':
        return Icons.directions_car;
      default:
        return Icons.local_shipping_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(onboardingControllerProvider).me;
    final vehicle = me?.activeVehicle;
    if (!_prefilled && vehicle != null) {
      _plate.text = vehicle.plateNumber;
      _model.text = vehicle.model;
      _color.text = vehicle.color ?? '';
      if (driverVehicleTypes.contains(vehicle.type)) _type = vehicle.type;
      _prefilled = true;
    }
    final locked = me != null && !me.isOnboardingEditable;
    final theme = Theme.of(context);

    return OnboardingScaffold(
      step: widget.popOnSave ? null : 4,
      title: widget.popOnSave
          ? AppStrings.vehicleTitle
          : AppStrings.vehicleFormTitle,
      subtitle: widget.popOnSave ? null : AppStrings.vehicleFormSubtitle,
      showSuccessBanner: false,
      actionLabel: locked ? null : AppStrings.vehicleSave,
      actionKey: const Key('vehicle_save_button'),
      onAction: _save,
      children: [
        if (locked) ...[
          Text(AppStrings.vehicleLockedNote),
          const SizedBox(height: DriverTokens.spaceMd),
        ],
        Text(
          AppStrings.vehicleType,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: DriverTokens.navy,
          ),
        ),
        const SizedBox(height: DriverTokens.spaceSm),
        LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 360;
            return Wrap(
              spacing: DriverTokens.spaceSm,
              runSpacing: DriverTokens.spaceSm,
              children: [
                for (final type in driverVehicleTypes)
                  SizedBox(
                    width: narrow
                        ? constraints.maxWidth
                        : (constraints.maxWidth - DriverTokens.spaceSm * 2) / 3,
                    child: _VehicleTypeCard(
                      key: Key('vehicle_type_$type'),
                      label: AppStrings.vehicleTypeLabel(type),
                      icon: _iconFor(type),
                      selected: _type == type,
                      enabled: !locked,
                      onTap: () => setState(() => _type = type),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: DriverTokens.spaceXl),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const Key('vehicle_plate'),
                controller: _plate,
                focusNode: _plateFocus,
                enabled: !locked,
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.characters,
                // Preserve leading zeros — do not strip or parse as number.
                inputFormatters: [
                  FilteringTextInputFormatter.deny(RegExp(r'[\n\r]')),
                ],
                onFieldSubmitted: (_) => _modelFocus.requestFocus(),
                decoration: InputDecoration(
                  labelText: AppStrings.vehiclePlate,
                  helperText: AppStrings.vehiclePlateHint,
                  errorText: _plateError,
                ),
              ),
              const SizedBox(height: DriverTokens.spaceMd),
              TextFormField(
                key: const Key('vehicle_model'),
                controller: _model,
                focusNode: _modelFocus,
                enabled: !locked,
                textInputAction: TextInputAction.next,
                onFieldSubmitted: (_) => _colorFocus.requestFocus(),
                decoration: InputDecoration(
                  labelText: AppStrings.vehicleModel,
                ),
              ),
              const SizedBox(height: DriverTokens.spaceMd),
              TextFormField(
                key: const Key('vehicle_color'),
                controller: _color,
                focusNode: _colorFocus,
                enabled: !locked,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) {
                  if (!locked) _save();
                },
                decoration: InputDecoration(
                  labelText: AppStrings.vehicleColor,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _VehicleTypeCard extends StatelessWidget {
  const _VehicleTypeCard({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: selected
          ? DriverTokens.primaryContainer
          : DriverTokens.surfaceContainerLow,
      borderRadius: BorderRadius.circular(DriverTokens.radiusMd),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(DriverTokens.radiusMd),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(
            horizontal: DriverTokens.spaceSm,
            vertical: DriverTokens.spaceMd,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DriverTokens.radiusMd),
            border: Border.all(
              color: selected ? DriverTokens.primary : DriverTokens.outlineVariant,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 28,
                color: selected ? DriverTokens.primary : DriverTokens.navy,
              ),
              const SizedBox(height: DriverTokens.spaceXs),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: DriverTokens.navy,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
