import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/sound_item.dart';

/// Local SQLite persistence for user settings and imported sounds.
class SettingsDb {
  SettingsDb({DatabaseFactory? factory})
      : _factory = factory ?? databaseFactoryFfi;

  final DatabaseFactory _factory;
  Database? _db;

  static void ensureInitialized() {
    sqfliteFfiInit();
  }

  Future<void> open({bool inMemory = false}) async {
    if (_db != null) return;
    final String dbPath;
    if (inMemory) {
      dbPath = inMemoryDatabasePath;
    } else {
      final dir = await getApplicationSupportDirectory();
      dbPath = p.join(dir.path, 'pressure_play.db');
    }

    _db = await _factory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE settings (
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE custom_sounds (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              category TEXT NOT NULL,
              file_path TEXT NOT NULL,
              slot_id INTEGER NOT NULL
            )
          ''');
        },
      ),
    );
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  Future<PressureSettings> loadSettings() async {
    final db = _db;
    if (db == null) return const PressureSettings();

    final rows = await db.query('settings');
    final map = <String, String>{
      for (final r in rows) r['key'] as String: r['value'] as String,
    };

    final modeName = map['response_mode'];
    final mode = PressureResponseMode.values.firstWhere(
      (m) => m.name == modeName,
      orElse: () => PressureResponseMode.all,
    );

    return PressureSettings(
      selectedSoundId: map['selected_sound_id'] ?? 'sketch_pencil',
      masterVolume: double.tryParse(map['master_volume'] ?? '') ?? 0.85,
      soundSensitivity: double.tryParse(map['sound_sensitivity'] ?? '') ?? 0.70,
      minPressure: double.tryParse(map['min_pressure'] ?? '') ?? 0.05,
      maxPressure: double.tryParse(map['max_pressure'] ?? '') ?? 1.0,
      pitch: double.tryParse(map['pitch'] ?? '') ?? 0.0,
      soundVariation: double.tryParse(map['sound_variation'] ?? '') ?? 0.5,
      audioOutputDevice:
          int.tryParse(map['audio_output_device'] ?? '') ?? -1,
      responseMode: mode,
      darkMode: (map['dark_mode'] ?? 'true') == 'true',
    );
  }

  Future<void> saveSettings(PressureSettings settings) async {
    final db = _db;
    if (db == null) return;

    final entries = <String, String>{
      'selected_sound_id': settings.selectedSoundId,
      'master_volume': settings.masterVolume.toString(),
      'sound_sensitivity': settings.soundSensitivity.toString(),
      'min_pressure': settings.minPressure.toString(),
      'max_pressure': settings.maxPressure.toString(),
      'pitch': settings.pitch.toString(),
      'sound_variation': settings.soundVariation.toString(),
      'audio_output_device': settings.audioOutputDevice.toString(),
      'response_mode': settings.responseMode.name,
      'dark_mode': settings.darkMode.toString(),
    };

    final batch = db.batch();
    for (final entry in entries.entries) {
      batch.insert(
        'settings',
        {'key': entry.key, 'value': entry.value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<SoundItem>> loadCustomSounds() async {
    final db = _db;
    if (db == null) return const [];
    final rows = await db.query('custom_sounds', orderBy: 'slot_id ASC');
    return rows.map(SoundItem.fromMap).toList();
  }

  Future<void> insertCustomSound(SoundItem sound) async {
    final db = _db;
    if (db == null) return;
    await db.insert(
      'custom_sounds',
      sound.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteCustomSound(String id) async {
    final db = _db;
    if (db == null) return;
    await db.delete('custom_sounds', where: 'id = ?', whereArgs: [id]);
  }
}
