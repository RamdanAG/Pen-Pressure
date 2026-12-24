import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/studio_controller.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<StudioController>();
    final settings = controller.settings;
    final theme = Theme.of(context);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Settings',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Device & Audio Output',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.tablet_rounded),
                    title: const Text('Drawing Tablet / Pointer Input'),
                    subtitle: Text(controller.deviceStatus),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    initialValue: controller.devices.any(
                      (d) => d.index == settings.audioOutputDevice,
                    )
                        ? settings.audioOutputDevice
                        : -1,
                    decoration: const InputDecoration(
                      labelText: 'Audio Output Device',
                      border: OutlineInputBorder(),
                    ),
                    items: controller.devices
                        .map(
                          (d) => DropdownMenuItem<int>(
                            value: d.index,
                            child: Text(d.name),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        controller.updateSettings(
                          settings.copyWith(audioOutputDevice: val),
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Default Volume'),
                      Text('${(settings.masterVolume * 100).round()}%'),
                    ],
                  ),
                  Slider(
                    value: settings.masterVolume,
                    min: 0.0,
                    max: 1.0,
                    onChanged: (v) => controller.updateSettings(
                      settings.copyWith(masterVolume: v),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Pressure Calibration',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: controller.resetCalibration,
                        child: const Text('Reset'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Minimum Pressure'),
                      Text('${(settings.minPressure * 100).round()}%'),
                    ],
                  ),
                  Slider(
                    value: settings.minPressure,
                    min: 0.0,
                    max: 0.5,
                    onChanged: (v) => controller.updateSettings(
                      settings.copyWith(minPressure: v),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Maximum Pressure'),
                      Text('${(settings.maxPressure * 100).round()}%'),
                    ],
                  ),
                  Slider(
                    value: settings.maxPressure,
                    min: 0.5,
                    max: 1.0,
                    onChanged: (v) => controller.updateSettings(
                      settings.copyWith(maxPressure: v),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: SwitchListTile(
              title: const Text('Dark Mode'),
              subtitle: const Text('Minimalist dark studio appearance'),
              value: settings.darkMode,
              onChanged: (v) => controller.updateSettings(
                settings.copyWith(darkMode: v),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
