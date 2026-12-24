import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/sound_item.dart';
import '../services/native_audio_ffi.dart';
import '../services/pressure_mapper.dart';
import '../services/settings_db.dart';

/// Central application state for PressurePlay.
class StudioController extends ChangeNotifier {
  StudioController({
    AudioEngine? audioEngine,
    SettingsDb? settingsDb,
    PressureMapper? mapper,
  })  : _audio = audioEngine ?? NativeAudioEngine(),
        _db = settingsDb ?? SettingsDb(),
        _mapper = mapper ?? const PressureMapper();

  final AudioEngine _audio;
  final SettingsDb _db;
  final PressureMapper _mapper;

  PressureSettings _settings = const PressureSettings();
  final List<SoundItem> _sounds = List<SoundItem>.from(kBuiltInSounds);
  List<AudioDeviceInfo> _devices = const [
    AudioDeviceInfo(index: -1, name: 'System Default'),
  ];

  bool _initialized = false;
  bool _isPenDown = false;
  double _rawPressure = 0.0;
  double _normalizedPressure = 0.0;
  String _tierLabel = 'Idle';
  String _deviceStatus = 'Waiting for Tablet / Stylus';
  bool _stylusDetected = false;
  List<double> _waveform = List<double>.filled(64, 0.0);

  DateTime _lastMoveTrigger = DateTime.fromMillisecondsSinceEpoch(0);
  double _lastTriggerPressure = 0.0;
  Timer? _waveformTimer;

  PressureSettings get settings => _settings;
  List<SoundItem> get sounds => List.unmodifiable(_sounds);
  List<AudioDeviceInfo> get devices => List.unmodifiable(_devices);
  bool get initialized => _initialized;
  bool get isNativeAudioActive => _audio.isNativeAvailable;
  bool get isPenDown => _isPenDown;
  double get rawPressure => _rawPressure;
  double get normalizedPressure => _normalizedPressure;
  String get tierLabel => _tierLabel;
  String get deviceStatus => _deviceStatus;
  bool get stylusDetected => _stylusDetected;
  List<double> get waveform => _waveform;

  SoundItem get selectedSound => _sounds.firstWhere(
        (s) => s.id == _settings.selectedSoundId,
        orElse: () => _sounds.first,
      );

  Future<void> initialize({
    bool inMemoryDb = false,
    bool enableWaveformTimer = true,
  }) async {
    if (_initialized) return;
    await _db.open(inMemory: inMemoryDb);
    _settings = await _db.loadSettings();

    final custom = await _db.loadCustomSounds();
    _sounds
      ..clear()
      ..addAll(kBuiltInSounds)
      ..addAll(custom);

    await _audio.init(deviceIndex: _settings.audioOutputDevice);
    _audio.setMasterVolume(_settings.masterVolume);
    _devices = _audio.getOutputDevices();

    for (final s in _sounds) {
      if (s.isCustom) {
        await _audio.loadFileSound(s.slotId, s.path);
      } else {
        await _audio.loadAssetSound(s.slotId, s.path);
      }
    }

    if (enableWaveformTimer) {
      _waveformTimer = Timer.periodic(
        const Duration(milliseconds: 33),
        (_) => _refreshWaveform(),
      );
    }

    _initialized = true;
    notifyListeners();
  }

  void _refreshWaveform() {
    if (_audio.isNativeAvailable) {
      _waveform = _audio.readWaveform(64);
      notifyListeners();
    } else if (_isPenDown) {
      // Visual-only fallback waveform when native DLL is not loaded.
      final amp = _normalizedPressure.clamp(0.05, 1.0);
      final phase = DateTime.now().millisecondsSinceEpoch / 60.0;
      _waveform = List<double>.generate(
        64,
        (i) => math.sin(phase + i * 0.35) * amp * 0.7,
      );
      notifyListeners();
    }
  }

  /// Handles Pen / Pointer Down from Flutter Listener.
  void handlePointerDown(PointerDownEvent event) {
    final p = _extractPressure(event.kind, event.pressure, event.pressureMax);
    _isPenDown = true;
    _updateDeviceStatus(event.kind);
    _applyPressure(p, forceTrigger: true);
  }

  /// Handles Pen / Pointer Movement from Flutter Listener.
  void handlePointerMove(PointerMoveEvent event) {
    if (!_isPenDown) return;
    final p = _extractPressure(event.kind, event.pressure, event.pressureMax);
    _updateDeviceStatus(event.kind);

    final now = DateTime.now();
    final elapsedMs = now.difference(_lastMoveTrigger).inMilliseconds;
    final delta = (p - _lastTriggerPressure).abs();

    // Trigger new sound pulse when pressure changes significantly or at steady rate.
    final shouldPulse = delta >= 0.14 || (elapsedMs >= 95 && p > 0.08);
    _applyPressure(p, forceTrigger: shouldPulse);
  }

  /// Handles Pen / Pointer Up from Flutter Listener.
  void handlePointerUp(PointerUpEvent event) {
    _isPenDown = false;
    _rawPressure = 0.0;
    _normalizedPressure = 0.0;
    _tierLabel = 'Pen Up';
    if (!_audio.isNativeAvailable) {
      _waveform = List<double>.filled(64, 0.0);
    }
    notifyListeners();
  }

  double _extractPressure(
    PointerDeviceKind kind,
    double pressure,
    double pressureMax,
  ) {
    if (kind == PointerDeviceKind.stylus ||
        kind == PointerDeviceKind.invertedStylus) {
      final maxP = pressureMax > 0 ? pressureMax : 1.0;
      return (pressure / maxP).clamp(0.0, 1.0);
    }
    // Mouse/touch fallback for testing without a tablet attached.
    return pressure > 0 ? pressure.clamp(0.0, 1.0) : 0.65;
  }

  void _updateDeviceStatus(PointerDeviceKind kind) {
    if (kind == PointerDeviceKind.stylus ||
        kind == PointerDeviceKind.invertedStylus) {
      _stylusDetected = true;
      _deviceStatus = 'Drawing Tablet Connected (Stylus)';
    } else if (!_stylusDetected) {
      _deviceStatus = 'Mouse / Touch Input Mode';
    }
  }

  void _applyPressure(double raw, {required bool forceTrigger}) {
    _rawPressure = raw;
    final params = _mapper.map(raw, _settings);
    _normalizedPressure = params.normalizedPressure;
    _tierLabel = params.tierLabel;

    if (forceTrigger) {
      _lastMoveTrigger = DateTime.now();
      _lastTriggerPressure = raw;
      _audio.trigger(
        slotId: selectedSound.slotId,
        gain: params.gain,
        pitchSemitones: params.pitchSemitones,
        variationMode: params.variationMode,
      );
    }
    notifyListeners();
  }

  /// Plays a sample of any sound in the library.
  void previewSound(SoundItem sound, {double pressure = 0.65}) {
    final params = _mapper.map(pressure, _settings);
    _audio.trigger(
      slotId: sound.slotId,
      gain: params.gain,
      pitchSemitones: params.pitchSemitones,
      variationMode: params.variationMode,
    );
  }

  Future<void> selectSound(String soundId) async {
    await updateSettings(_settings.copyWith(selectedSoundId: soundId));
  }

  Future<void> updateSettings(PressureSettings next) async {
    final deviceChanged = next.audioOutputDevice != _settings.audioOutputDevice;
    _settings = next;
    _audio.setMasterVolume(_settings.masterVolume);
    if (deviceChanged) {
      _audio.setOutputDevice(_settings.audioOutputDevice);
    }
    notifyListeners();
    await _db.saveSettings(_settings);
  }

  Future<void> resetCalibration() async {
    await updateSettings(
      _settings.copyWith(
        minPressure: 0.05,
        maxPressure: 1.0,
        soundSensitivity: 0.70,
      ),
    );
  }

  /// Imports a local WAV or OGG audio file into the Sound Library.
  Future<SoundItem?> importAudioFile(String sourcePath) async {
    final file = File(sourcePath);
    if (!await file.exists()) return null;

    final ext = p.extension(sourcePath).toLowerCase();
    if (ext != '.wav' && ext != '.ogg') return null;

    final supportDir = await getApplicationSupportDirectory();
    final importDir = Directory(p.join(supportDir.path, 'imported_sounds'));
    if (!await importDir.exists()) {
      await importDir.create(recursive: true);
    }

    final fileName = p.basename(sourcePath);
    final destPath = p.join(
      importDir.path,
      '${DateTime.now().millisecondsSinceEpoch}_$fileName',
    );
    await file.copy(destPath);

    final nextSlot = (_sounds.map((s) => s.slotId).fold<int>(8, math.max) + 1)
        .clamp(9, 63);
    final item = SoundItem(
      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
      name: p.basenameWithoutExtension(sourcePath),
      category: SoundCategory.custom,
      path: destPath,
      slotId: nextSlot,
      isCustom: true,
    );

    await _audio.loadFileSound(item.slotId, item.path);
    await _db.insertCustomSound(item);
    _sounds.add(item);
    await selectSound(item.id);
    notifyListeners();
    return item;
  }

  Future<void> removeCustomSound(String id) async {
    _sounds.removeWhere((s) => s.id == id && s.isCustom);
    await _db.deleteCustomSound(id);
    if (_settings.selectedSoundId == id) {
      await selectSound(kBuiltInSounds.first.id);
    } else {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _waveformTimer?.cancel();
    _audio.shutdown();
    _db.close();
    super.dispose();
  }
}
