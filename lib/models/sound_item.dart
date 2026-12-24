/// Categories of built-in and custom satisfying sounds.
enum SoundCategory {
  sketch('Sketch Pencil'),
  bubblePop('Bubble Pop'),
  waterDrop('Water Drop'),
  slimeSquishy('Slime / Squishy'),
  softClick('Soft Click'),
  mechanicalButton('Mechanical Button'),
  crunch('Crunch'),
  jelly('Jelly'),
  deepPop('Deep Pop'),
  softTap('Soft Tap'),
  custom('Custom');

  const SoundCategory(this.label);
  final String label;
}

/// How pen pressure modulates the triggered sound.
enum PressureResponseMode {
  all('All (Dynamic)'),
  volume('Volume'),
  pitch('Pitch'),
  variation('Sound Variation');

  const PressureResponseMode(this.label);
  final String label;
}

/// Represents a sound preset or imported audio file in the Sound Library.
class SoundItem {
  const SoundItem({
    required this.id,
    required this.name,
    required this.category,
    required this.path,
    required this.slotId,
    this.isCustom = false,
    this.isContinuous = false,
  });

  final String id;
  final String name;
  final SoundCategory category;
  final String path;
  final int slotId;
  final bool isCustom;
  final bool isContinuous;

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'category': category.name,
        'file_path': path,
        'slot_id': slotId,
      };

  factory SoundItem.fromMap(Map<String, Object?> map) {
    final catName = map['category'] as String? ?? 'custom';
    final category = SoundCategory.values.firstWhere(
      (c) => c.name == catName,
      orElse: () => SoundCategory.custom,
    );
    return SoundItem(
      id: map['id'] as String,
      name: map['name'] as String,
      category: category,
      path: map['file_path'] as String,
      slotId: map['slot_id'] as int? ?? 9,
      isCustom: true,
    );
  }
}

/// Built-in sound library matching the PRD categories.
const List<SoundItem> kBuiltInSounds = [
  SoundItem(
    id: 'sketch_pencil',
    name: 'Sketch Pencil',
    category: SoundCategory.sketch,
    path: 'assets/sounds/sketch_pencil.wav',
    slotId: 9,
    isContinuous: true,
  ),
  SoundItem(
    id: 'bubble_pop',
    name: 'Bubble Pop',
    category: SoundCategory.bubblePop,
    path: 'assets/sounds/bubble_pop.wav',
    slotId: 0,
  ),
  SoundItem(
    id: 'water_drop',
    name: 'Water Drop',
    category: SoundCategory.waterDrop,
    path: 'assets/sounds/water_drop.wav',
    slotId: 1,
  ),
  SoundItem(
    id: 'slime_squishy',
    name: 'Slime / Squishy',
    category: SoundCategory.slimeSquishy,
    path: 'assets/sounds/slime_squishy.wav',
    slotId: 2,
  ),
  SoundItem(
    id: 'soft_click',
    name: 'Soft Click',
    category: SoundCategory.softClick,
    path: 'assets/sounds/soft_click.wav',
    slotId: 3,
  ),
  SoundItem(
    id: 'mechanical_button',
    name: 'Mechanical Button',
    category: SoundCategory.mechanicalButton,
    path: 'assets/sounds/mechanical_button.wav',
    slotId: 4,
  ),
  SoundItem(
    id: 'crunch',
    name: 'Crunch',
    category: SoundCategory.crunch,
    path: 'assets/sounds/crunch.wav',
    slotId: 5,
  ),
  SoundItem(
    id: 'jelly',
    name: 'Jelly',
    category: SoundCategory.jelly,
    path: 'assets/sounds/jelly.wav',
    slotId: 6,
  ),
  SoundItem(
    id: 'deep_pop',
    name: 'Deep Pop',
    category: SoundCategory.deepPop,
    path: 'assets/sounds/deep_pop.wav',
    slotId: 7,
  ),
  SoundItem(
    id: 'soft_tap',
    name: 'Soft Tap',
    category: SoundCategory.softTap,
    path: 'assets/sounds/soft_tap.wav',
    slotId: 8,
  ),
];

/// Persistent user configuration stored in SQLite.
class PressureSettings {
  const PressureSettings({
    this.selectedSoundId = 'sketch_pencil',
    this.masterVolume = 0.85,
    this.soundSensitivity = 0.70,
    this.minPressure = 0.05,
    this.maxPressure = 1.0,
    this.pitch = 0.0,
    this.soundVariation = 0.5,
    this.audioOutputDevice = -1,
    this.responseMode = PressureResponseMode.all,
    this.darkMode = true,
  });

  final String selectedSoundId;
  final double masterVolume;
  final double soundSensitivity;
  final double minPressure;
  final double maxPressure;
  final double pitch; // -12.0 to +12.0 semitones
  final double soundVariation; // 0.0 to 1.0
  final int audioOutputDevice;
  final PressureResponseMode responseMode;
  final bool darkMode;

  PressureSettings copyWith({
    String? selectedSoundId,
    double? masterVolume,
    double? soundSensitivity,
    double? minPressure,
    double? maxPressure,
    double? pitch,
    double? soundVariation,
    int? audioOutputDevice,
    PressureResponseMode? responseMode,
    bool? darkMode,
  }) {
    return PressureSettings(
      selectedSoundId: selectedSoundId ?? this.selectedSoundId,
      masterVolume: masterVolume ?? this.masterVolume,
      soundSensitivity: soundSensitivity ?? this.soundSensitivity,
      minPressure: minPressure ?? this.minPressure,
      maxPressure: maxPressure ?? this.maxPressure,
      pitch: pitch ?? this.pitch,
      soundVariation: soundVariation ?? this.soundVariation,
      audioOutputDevice: audioOutputDevice ?? this.audioOutputDevice,
      responseMode: responseMode ?? this.responseMode,
      darkMode: darkMode ?? this.darkMode,
    );
  }
}
