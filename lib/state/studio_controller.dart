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
  bool _disposed = false;
  bool _isPenDown = false;
  double _rawPressure = 0.0;
  double _normalizedPressure = 0.0;
  String _tierLabel = 'Idle';
  String _deviceStatus = 'Waiting for Tablet / Stylus';
  bool _stylusDetected = false;
  List<double> _waveform = List<double>.filled(64, 0.0);

  DateTime _lastMoveTime = DateTime.fromMillisecondsSinceEpoch(0);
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

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> initialize({
    bool inMemoryDb = false,
    bool enableWaveformTimer = true,
  }) async {
    if (_initialized) return;
    try {
      await _db.open(inMemory: inMemoryDb);
      _settings = await _db.loadSettings();

      final custom = await _db.loadCustomSounds();
      _sounds
        ..clear()
        ..addAll(kBuiltInSounds)
        ..addAll(custom);
    } catch (e) {
      debugPrint('SettingsDb init failed, using defaults: $e');
    }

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
    _safeNotify();
  }

  void _refreshWaveform() {
    if (_disposed) return;

    // Fade out continuous sketch when pen stops moving for >90ms
    if (_isPenDown && selectedSound.isContinuous) {
      final sinceMove = DateTime.now().difference(_lastMoveTime).inMilliseconds;
      if (sinceMove > 90) {
        _audio.setSketch(
          slotId: selectedSound.slotId,
          active: false,
          gain: 0.0,
          pitchSemitones: _settings.pitch,
        );
      }
    }

    if (_audio.isNativeAvailable) {
      _waveform = _audio.readWaveform(64);
      _safeNotify();
    } else if (_isPenDown) {
      final amp = _normalizedPressure.clamp(0.05, 1.0);
      final phase = DateTime.now().millisecondsSinceEpoch / 60.0;
      _waveform = List<double>.generate(
        64,
        (i) => math.sin(phase + i * 0.35) * amp * 0.7,
      );
      _safeNotify();
    }
  }

  /// Handles Pen / Pointer Down from Flutter Listener.
  void handlePointerDown(PointerDownEvent event) {
    final p = _extractPressure(event.kind, event.pressure, event.pressureMax);
    _isPenDown = true;
    _lastMoveTime = DateTime.now();
    _updateDeviceStatus(event.kind);

    if (selectedSound.isContinuous) {
      final params = _mapper.map(p, _settings);
      _rawPressure = p;
      _normalizedPressure = params.normalizedPressure;
      _tierLabel = params.tierLabel;
      _audio.setSketch(
        slotId: selectedSound.slotId,
        active: true,
        gain: params.gain * 0.65,
        pitchSemitones: params.pitchSemitones,
      );
      _safeNotify();
    } else {
      _applyPressure(p, forceTrigger: true);
    }
  }

  /// Handles Pen / Pointer Movement from Flutter Listener.
  void handlePointerMove(PointerMoveEvent event) {
    if (!_isPenDown) return;
    final p = _extractPressure(event.kind, event.pressure, event.pressureMax);
    _updateDeviceStatus(event.kind);
    _lastMoveTime = DateTime.now();

    if (selectedSound.isContinuous) {
      final params = _mapper.map(p, _settings);
      _rawPressure = p;
      _normalizedPressure = params.normalizedPressure;
      _tierLabel = params.tierLabel;

      // Scale sketch texture by stroke speed + pen pressure
      final speedFactor = (event.delta.distance / 8.0).clamp(0.25, 1.35);
      _audio.setSketch(
        slotId: selectedSound.slotId,
        active: true,
        gain: (params.gain * speedFactor).clamp(0.05, 1.4),
        pitchSemitones: params.pitchSemitones + (speedFactor - 0.7) * 2.5,
      );
      _safeNotify();
      return;
    }

    final now = DateTime.now();
    final elapsedMs = now.difference(_lastMoveTrigger).inMilliseconds;
    final delta = (p - _lastTriggerPressure).abs();

    final shouldPulse = delta >= 0.16 || (elapsedMs >= 110 && p > 0.12);
    _applyPressure(p, forceTrigger: shouldPulse);
  }

  /// Handles Pen / Pointer Up from Flutter Listener.
  void handlePointerUp(PointerUpEvent event) => _endStroke();

  /// Handles Pointer Cancel when focus leaves the window.
  void handlePointerCancel(PointerCancelEvent event) => _endStroke();

  void _endStroke() {
    _isPenDown = false;
    _rawPressure = 0.0;
    _normalizedPressure = 0.0;
    _tierLabel = 'Pen Up';
    _audio.setSketch(
      slotId: selectedSound.slotId,
      active: false,
      gain: 0.0,
      pitchSemitones: _settings.pitch,
    );
    if (!_audio.isNativeAvailable) {
      _waveform = List<double>.filled(64, 0.0);
    }
    _safeNotify();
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
    _safeNotify();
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
    _audio.setSketch(
      slotId: selectedSound.slotId,
      active: false,
      gain: 0.0,
      pitchSemitones: _settings.pitch,
    );
    await updateSettings(_settings.copyWith(selectedSoundId: soundId));
  }

  Future<void> updateSettings(PressureSettings next) async {
    final deviceChanged = next.audioOutputDevice != _settings.audioOutputDevice;
    _settings = next;
    _audio.setMasterVolume(_settings.masterVolume);
    if (deviceChanged) {
      _audio.setOutputDevice(_settings.audioOutputDevice);
    }
    _safeNotify();
    try {
      await _db.saveSettings(_settings);
    } catch (e) {
      debugPrint('Failed saving settings: $e');
    }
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

    final nextSlot = (_sounds.map((s) => s.slotId).fold<int>(9, math.max) + 1)
        .clamp(10, 63);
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
    _safeNotify();
    return item;
  }

  Future<void> removeCustomSound(String id) async {
    _sounds.removeWhere((s) => s.id == id && s.isCustom);
    await _db.deleteCustomSound(id);
    if (_settings.selectedSoundId == id) {
      await selectSound(kBuiltInSounds.first.id);
    } else {
      _safeNotify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _waveformTimer?.cancel();
    _audio.shutdown();
    _db.close();
    super.dispose();
  }
}
