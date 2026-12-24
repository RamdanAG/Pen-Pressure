import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/sound_item.dart';
import '../state/studio_controller.dart';
import '../widgets/pressure_visualizer.dart';

class MainStudioPage extends StatelessWidget {
  const MainStudioPage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<StudioController>();
    final settings = controller.settings;
    final theme = Theme.of(context);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: controller.handlePointerDown,
      onPointerMove: controller.handlePointerMove,
      onPointerUp: controller.handlePointerUp,
      onPointerCancel: controller.handlePointerCancel,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _DeviceStatusBanner(controller: controller),
            const SizedBox(height: 16),
            PressureVisualizerCard(
              pressure: controller.normalizedPressure,
              isPenDown: controller.isPenDown,
              tierLabel: controller.tierLabel,
              waveform: controller.waveform,
            ),
            const SizedBox(height: 16),
            _InteractiveTouchPad(controller: controller),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _SelectedSoundCard(controller: controller),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 2,
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Sound Controls',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _SliderRow(
                            label: 'Master Volume',
                            valueLabel:
                                '${(settings.masterVolume * 100).round()}%',
                            value: settings.masterVolume,
                            min: 0.0,
                            max: 1.0,
                            onChanged: (v) => controller.updateSettings(
                              settings.copyWith(masterVolume: v),
                            ),
                          ),
                          _SliderRow(
                            label: 'Sound Sensitivity',
                            valueLabel:
                                '${(settings.soundSensitivity * 100).round()}%',
                            value: settings.soundSensitivity,
                            min: 0.0,
                            max: 1.0,
                            onChanged: (v) => controller.updateSettings(
                              settings.copyWith(soundSensitivity: v),
                            ),
                          ),
                          _SliderRow(
                            label: 'Pitch',
                            valueLabel:
                                '${settings.pitch >= 0 ? '+' : ''}${settings.pitch.toStringAsFixed(1)} st',
                            value: settings.pitch,
                            min: -12.0,
                            max: 12.0,
                            onChanged: (v) => controller.updateSettings(
                              settings.copyWith(pitch: v),
                            ),
                          ),
                          _SliderRow(
                            label: 'Sound Variation',
                            valueLabel:
                                '${(settings.soundVariation * 100).round()}%',
                            value: settings.soundVariation,
                            min: 0.0,
                            max: 1.0,
                            onChanged: (v) => controller.updateSettings(
                              settings.copyWith(soundVariation: v),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Pressure Response',
                            style: theme.textTheme.labelLarge,
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: PressureResponseMode.values.map((mode) {
                              final selected = settings.responseMode == mode;
                              return ChoiceChip(
                                label: Text(mode.label),
                                selected: selected,
                                onSelected: (_) => controller.updateSettings(
                                  settings.copyWith(responseMode: mode),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DeviceStatusBanner extends StatelessWidget {
  const _DeviceStatusBanner({required this.controller});

  final StudioController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tabletOk = controller.stylusDetected;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          Icon(
            tabletOk ? Icons.draw_rounded : Icons.touch_app_rounded,
            color: tabletOk ? Colors.tealAccent : theme.colorScheme.primary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  controller.deviceStatus,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  controller.isNativeAudioActive
                      ? 'Native C++ Audio Engine Active'
                      : 'Audio Engine Standby (Build Windows runner to enable native DLL)',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InteractiveTouchPad extends StatelessWidget {
  const _InteractiveTouchPad({required this.controller});

  final StudioController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final down = controller.isPenDown;
    final p = controller.normalizedPressure;

    return Container(
      height: 150,
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          colors: [
            theme.colorScheme.surfaceContainerLow,
            down
                ? theme.colorScheme.primary.withValues(alpha: 0.12 + p * 0.28)
                : theme.colorScheme.surfaceContainer,
          ],
        ),
        border: Border.all(
          color: down
              ? theme.colorScheme.primary
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
          width: down ? 2.0 : 1.0,
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.graphic_eq_rounded,
              size: 36,
              color: down
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 8),
            Text(
              'Every Touch Creates a Sound',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Press or drag your drawing tablet pen anywhere on this pad',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectedSoundCard extends StatelessWidget {
  const _SelectedSoundCard({required this.controller});

  final StudioController controller;

  @override
  Widget build(BuildContext context) {
    final sound = controller.selectedSound;
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Selected Sound',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              sound.name,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              sound.category.label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => controller.previewSound(sound),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Preview Sound'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label),
            Text(
              valueLabel,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
