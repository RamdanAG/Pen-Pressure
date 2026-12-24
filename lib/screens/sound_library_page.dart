import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/sound_item.dart';
import '../state/studio_controller.dart';

class SoundLibraryPage extends StatefulWidget {
  const SoundLibraryPage({super.key});

  @override
  State<SoundLibraryPage> createState() => _SoundLibraryPageState();
}

class _SoundLibraryPageState extends State<SoundLibraryPage> {
  SoundCategory? _selectedCategory;

  Future<void> _importSound(BuildContext context) async {
    final controller = context.read<StudioController>();
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['wav', 'ogg'],
    );
    final path = picked?.path;
    if (path == null) return;

    final imported = await controller.importAudioFile(path);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          imported != null
              ? 'Imported "${imported.name}"'
              : 'Could not import audio file',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<StudioController>();
    final theme = Theme.of(context);
    final selectedId = controller.settings.selectedSoundId;

    final filtered = _selectedCategory == null
        ? controller.sounds
        : controller.sounds
            .where((s) => s.category == _selectedCategory)
            .toList();

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Sound Library',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: () => _importSound(context),
                icon: const Icon(Icons.upload_file_rounded),
                label: const Text('Import WAV / OGG'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: const Text('All'),
                    selected: _selectedCategory == null,
                    onSelected: (_) => setState(() => _selectedCategory = null),
                  ),
                ),
                ...SoundCategory.values.map((cat) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(cat.label),
                      selected: _selectedCategory == cat,
                      onSelected: (_) => setState(() {
                        _selectedCategory =
                            _selectedCategory == cat ? null : cat;
                      }),
                    ),
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView.separated(
              itemCount: filtered.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final item = filtered[index];
                final isSelected = item.id == selectedId;

                return Card(
                  color: isSelected
                      ? theme.colorScheme.primaryContainer.withValues(alpha: 0.35)
                      : null,
                  child: ListTile(
                    onTap: () => controller.selectSound(item.id),
                    leading: Icon(
                      isSelected
                          ? Icons.check_circle_rounded
                          : Icons.music_note_rounded,
                      color: isSelected ? theme.colorScheme.primary : null,
                    ),
                    title: Text(
                      item.name,
                      style: TextStyle(
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    subtitle: Text(
                      item.isCustom
                          ? '${item.category.label} • Imported'
                          : item.category.label,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Preview',
                          icon: const Icon(Icons.play_arrow_rounded),
                          onPressed: () => controller.previewSound(item),
                        ),
                        if (item.isCustom)
                          IconButton(
                            tooltip: 'Remove',
                            icon: const Icon(Icons.delete_outline_rounded),
                            onPressed: () =>
                                controller.removeCustomSound(item.id),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
