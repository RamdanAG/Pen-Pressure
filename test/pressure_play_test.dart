import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:pressure_play/main.dart';
import 'package:pressure_play/models/sound_item.dart';
import 'package:pressure_play/services/native_audio_ffi.dart';
import 'package:pressure_play/services/pressure_mapper.dart';
import 'package:pressure_play/services/settings_db.dart';
import 'package:pressure_play/state/studio_controller.dart';

class _FakeAudioEngine implements AudioEngine {
  int triggerCount = 0;
  int sketchCallCount = 0;
  bool lastSketchActive = false;
  int? lastSlotId;
  double? lastGain;
  double? lastPitch;
  int? lastVariation;
  double masterVolume = 0.8;

  @override
  bool get isNativeAvailable => true;

  @override
  List<AudioDeviceInfo> getOutputDevices() => const [
        AudioDeviceInfo(index: -1, name: 'System Default'),
        AudioDeviceInfo(index: 0, name: 'Speakers (Test)'),
      ];

  @override
  Future<bool> init({int deviceIndex = -1}) async => true;

  @override
  Future<bool> loadAssetSound(int slotId, String assetPath) async => true;

  @override
  Future<bool> loadFileSound(int slotId, String filePath) async => true;

  @override
  List<double> readWaveform(int maxSamples) =>
      List<double>.filled(maxSamples, 0.2);

  @override
  void setMasterVolume(double volume) {
    masterVolume = volume;
  }

  @override
  bool setOutputDevice(int deviceIndex) => true;

  @override
  void shutdown() {}

  @override
  void trigger({
    required int slotId,
    required double gain,
    required double pitchSemitones,
    required int variationMode,
  }) {
    triggerCount++;
    lastSlotId = slotId;
    lastGain = gain;
    lastPitch = pitchSemitones;
    lastVariation = variationMode;
  }

  @override
  void setSketch({
    required int slotId,
    required bool active,
    required double gain,
    required double pitchSemitones,
  }) {
    sketchCallCount++;
    lastSketchActive = active;
    lastSlotId = slotId;
    lastGain = gain;
    lastPitch = pitchSemitones;
  }
}

void main() {
  setUpAll(() {
    SettingsDb.ensureInitialized();
  });

  group('PressureMapper', () {
    const mapper = PressureMapper();

    test('normalizes pressure within calibration bounds', () {
      const settings = PressureSettings(
        minPressure: 0.1,
        maxPressure: 0.9,
        soundSensitivity: 0.5,
      );
      expect(mapper.normalize(0.05, settings), 0.0);
      expect(mapper.normalize(0.95, settings), 1.0);
      expect(mapper.normalize(0.5, settings), greaterThan(0.3));
    });

    test('maps pressure tiers and audio parameters', () {
      const settings = PressureSettings(
        responseMode: PressureResponseMode.all,
        pitch: 2.0,
      );
      final low = mapper.map(0.10, settings);
      final high = mapper.map(0.95, settings);

      expect(low.tierLabel, 'Soft Touch');
      expect(high.tierLabel, 'Max Pressure');
      expect(high.gain, greaterThan(low.gain));
      expect(high.pitchSemitones, greaterThan(low.pitchSemitones));
      expect(low.variationMode, 1);
      expect(high.variationMode, 2);
    });
  });

  group('WAV Asset Parser', () {
    test('parses generated bubble_pop.wav into float32 PCM', () {
      final bytes = File('assets/sounds/bubble_pop.wav').readAsBytesSync();
      final parsed = parseWavPcm(bytes);
      expect(parsed, isNotNull);
      final (samples, sampleRate) = parsed!;
      expect(sampleRate, 44100);
      expect(samples.length, greaterThan(1000));
    });
  });

  group('SettingsDb', () {
    test('saves and loads settings in SQLite', () async {
      final db = SettingsDb();
      await db.open(inMemory: true);

      const saved = PressureSettings(
        selectedSoundId: 'water_drop',
        masterVolume: 0.55,
        soundSensitivity: 0.80,
        pitch: -3.5,
        darkMode: false,
      );
      await db.saveSettings(saved);
      final loaded = await db.loadSettings();

      expect(loaded.selectedSoundId, 'water_drop');
      expect(loaded.masterVolume, closeTo(0.55, 0.001));
      expect(loaded.soundSensitivity, closeTo(0.80, 0.001));
      expect(loaded.pitch, closeTo(-3.5, 0.001));
      expect(loaded.darkMode, isFalse);

      await db.close();
    });
  });

  group('PressurePlayApp Widget Tests', () {
    testWidgets('renders Studio, Library, Settings and handles stylus pressure',
        (tester) async {
      final fakeAudio = _FakeAudioEngine();
      final db = SettingsDb();
      final controller = StudioController(
        audioEngine: fakeAudio,
        settingsDb: db,
      );
      await tester.runAsync(() => controller.initialize(
            inMemoryDb: true,
            enableWaveformTimer: false,
          ));

      await tester.pumpWidget(
        ChangeNotifierProvider<StudioController>.value(
          value: controller,
          child: const PressurePlayApp(),
        ),
      );
      await tester.pump();

      expect(find.text('Every Touch Creates a Sound'), findsOneWidget);
      expect(find.text('Sketch Pencil'), findsNWidgets(2));
      expect(find.text('Pen Up'), findsOneWidget);

      // Simulate stylus pen down with 80% pressure (continuous Sketch Pencil)
      controller.handlePointerDown(
        const PointerDownEvent(
          kind: PointerDeviceKind.stylus,
          pressure: 0.8,
          pressureMax: 1.0,
        ),
      );
      await tester.pump();

      expect(fakeAudio.sketchCallCount, 1);
      expect(fakeAudio.lastSketchActive, isTrue);
      expect(find.text('Pen Down'), findsOneWidget);

      // Navigate to Sound Library
      await tester.tap(find.text('Library'));
      await tester.pump();
      expect(find.text('Water Drop'), findsAtLeastNWidgets(1));

      // Preview Water Drop
      await tester.tap(find.byTooltip('Preview').at(2));
      await tester.pump();
      expect(fakeAudio.triggerCount, 1);

      // Navigate to Settings
      await tester.tap(find.text('Settings'));
      await tester.pump();
      expect(find.text('Pressure Calibration'), findsOneWidget);

      await tester.runAsync(() => db.close());
      controller.dispose();
    });
  });
}
