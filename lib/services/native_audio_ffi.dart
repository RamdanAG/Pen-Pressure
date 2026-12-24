import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

/// Represents an audio output device on Windows.
class AudioDeviceInfo {
  const AudioDeviceInfo({required this.index, required this.name});

  final int index;
  final String name;
}

/// Abstract audio engine interface for native FFI and testability.
abstract class AudioEngine {
  bool get isNativeAvailable;

  Future<bool> init({int deviceIndex = -1});
  void shutdown();

  Future<bool> loadAssetSound(int slotId, String assetPath);
  Future<bool> loadFileSound(int slotId, String filePath);

  void trigger({
    required int slotId,
    required double gain,
    required double pitchSemitones,
    required int variationMode,
  });

  void setSketch({
    required int slotId,
    required bool active,
    required double gain,
    required double pitchSemitones,
  });

  void setMasterVolume(double volume);
  List<double> readWaveform(int maxSamples);
  List<AudioDeviceInfo> getOutputDevices();
  bool setOutputDevice(int deviceIndex);
}

// Native C FFI typedefs matching windows/runner/pressure_audio_engine.h
typedef _InitNative = Int32 Function(Int32 deviceIndex);
typedef _InitDart = int Function(int deviceIndex);

typedef _ShutdownNative = Void Function();
typedef _ShutdownDart = void Function();

typedef _LoadWavNative = Int32 Function(Int32 slotId, Pointer<Utf8> utf8Path);
typedef _LoadWavDart = int Function(int slotId, Pointer<Utf8> utf8Path);

typedef _LoadPcmNative = Int32 Function(
  Int32 slotId,
  Pointer<Float> samples,
  Int32 sampleCount,
  Int32 sampleRate,
);
typedef _LoadPcmDart = int Function(
  int slotId,
  Pointer<Float> samples,
  int sampleCount,
  int sampleRate,
);

typedef _TriggerNative = Void Function(
  Int32 slotId,
  Float gain,
  Float pitchSemitones,
  Int32 variationMode,
);
typedef _TriggerDart = void Function(
  int slotId,
  double gain,
  double pitchSemitones,
  int variationMode,
);

typedef _SetSketchNative = Void Function(
  Int32 slotId,
  Int32 active,
  Float gain,
  Float pitchSemitones,
);
typedef _SetSketchDart = void Function(
  int slotId,
  int active,
  double gain,
  double pitchSemitones,
);

typedef _SetVolNative = Void Function(Float volume);
typedef _SetVolDart = void Function(double volume);

typedef _GetWaveNative = Int32 Function(Pointer<Float> outBuf, Int32 maxSamples);
typedef _GetWaveDart = int Function(Pointer<Float> outBuf, int maxSamples);

typedef _GetDevCountNative = Int32 Function();
typedef _GetDevCountDart = int Function();

typedef _GetDevNameNative = Int32 Function(
  Int32 deviceIndex,
  Pointer<Utf8> outName,
  Int32 maxLen,
);
typedef _GetDevNameDart = int Function(
  int deviceIndex,
  Pointer<Utf8> outName,
  int maxLen,
);

typedef _SetDevNative = Int32 Function(Int32 deviceIndex);
typedef _SetDevDart = int Function(int deviceIndex);

/// Dart FFI wrapper around `pressure_audio.dll`.
class NativeAudioEngine implements AudioEngine {
  DynamicLibrary? _lib;
  bool _initialized = false;

  late final _InitDart _ppInit;
  late final _ShutdownDart _ppShutdown;
  late final _LoadWavDart _ppLoadWav;
  late final _LoadPcmDart _ppLoadPcm;
  late final _TriggerDart _ppTrigger;
  late final _SetSketchDart _ppSetSketch;
  late final _SetVolDart _ppSetVol;
  late final _GetWaveDart _ppGetWave;
  late final _GetDevCountDart _ppGetDevCount;
  late final _GetDevNameDart _ppGetDevName;
  late final _SetDevDart _ppSetDev;

  Pointer<Float>? _waveScratch;
  static const int _waveScratchCap = 256;

  @override
  bool get isNativeAvailable => _lib != null && _initialized;

  @override
  Future<bool> init({int deviceIndex = -1}) async {
    if (!Platform.isWindows) return false;
    try {
      _lib ??= DynamicLibrary.open('pressure_audio.dll');
      final lib = _lib!;
      _ppInit = lib.lookupFunction<_InitNative, _InitDart>('pp_audio_init');
      _ppShutdown =
          lib.lookupFunction<_ShutdownNative, _ShutdownDart>('pp_audio_shutdown');
      _ppLoadWav =
          lib.lookupFunction<_LoadWavNative, _LoadWavDart>('pp_audio_load_wav');
      _ppLoadPcm =
          lib.lookupFunction<_LoadPcmNative, _LoadPcmDart>('pp_audio_load_pcm');
      _ppTrigger =
          lib.lookupFunction<_TriggerNative, _TriggerDart>('pp_audio_trigger');
      _ppSetSketch = lib.lookupFunction<_SetSketchNative, _SetSketchDart>(
          'pp_audio_set_sketch');
      _ppSetVol = lib.lookupFunction<_SetVolNative, _SetVolDart>(
          'pp_audio_set_master_volume');
      _ppGetWave = lib.lookupFunction<_GetWaveNative, _GetWaveDart>(
          'pp_audio_get_waveform');
      _ppGetDevCount = lib.lookupFunction<_GetDevCountNative, _GetDevCountDart>(
          'pp_audio_get_device_count');
      _ppGetDevName = lib.lookupFunction<_GetDevNameNative, _GetDevNameDart>(
          'pp_audio_get_device_name');
      _ppSetDev = lib.lookupFunction<_SetDevNative, _SetDevDart>(
          'pp_audio_set_device');

      _waveScratch ??= calloc<Float>(_waveScratchCap);
      final rc = _ppInit(deviceIndex);
      _initialized = rc == 0;
      return _initialized;
    } catch (e) {
      debugPrint('NativeAudioEngine unavailable: $e');
      _lib = null;
      _initialized = false;
      return false;
    }
  }

  @override
  void shutdown() {
    if (_initialized) {
      _ppShutdown();
      _initialized = false;
    }
    if (_waveScratch != null) {
      calloc.free(_waveScratch!);
      _waveScratch = null;
    }
  }

  @override
  Future<bool> loadAssetSound(int slotId, String assetPath) async {
    if (!isNativeAvailable) return false;
    try {
      final data = await rootBundle.load(assetPath);
      final parsed = parseWavPcm(data.buffer.asUint8List());
      if (parsed == null) return false;
      final (samples, sampleRate) = parsed;
      final ptr = calloc<Float>(samples.length);
      try {
        ptr.asTypedList(samples.length).setAll(0, samples);
        return _ppLoadPcm(slotId, ptr, samples.length, sampleRate) == 0;
      } finally {
        calloc.free(ptr);
      }
    } catch (e) {
      debugPrint('Failed loading asset sound $assetPath: $e');
      return false;
    }
  }

  @override
  Future<bool> loadFileSound(int slotId, String filePath) async {
    if (!isNativeAvailable) return false;
    if (filePath.toLowerCase().endsWith('.wav')) {
      final ptr = filePath.toNativeUtf8();
      try {
        return _ppLoadWav(slotId, ptr) == 0;
      } finally {
        calloc.free(ptr);
      }
    }
    return false;
  }

  @override
  void trigger({
    required int slotId,
    required double gain,
    required double pitchSemitones,
    required int variationMode,
  }) {
    if (!isNativeAvailable) return;
    _ppTrigger(slotId, gain, pitchSemitones, variationMode);
  }

  @override
  void setSketch({
    required int slotId,
    required bool active,
    required double gain,
    required double pitchSemitones,
  }) {
    if (!isNativeAvailable) return;
    _ppSetSketch(slotId, active ? 1 : 0, gain, pitchSemitones);
  }

  @override
  void setMasterVolume(double volume) {
    if (!isNativeAvailable) return;
    _ppSetVol(volume);
  }

  @override
  List<double> readWaveform(int maxSamples) {
    if (!isNativeAvailable || _waveScratch == null) {
      return List<double>.filled(maxSamples, 0.0);
    }
    final count = maxSamples.clamp(1, _waveScratchCap);
    final got = _ppGetWave(_waveScratch!, count);
    if (got <= 0) return List<double>.filled(count, 0.0);
    final view = _waveScratch!.asTypedList(got);
    return List<double>.from(view);
  }

  @override
  List<AudioDeviceInfo> getOutputDevices() {
    final devices = <AudioDeviceInfo>[
      const AudioDeviceInfo(index: -1, name: 'System Default'),
    ];
    if (!isNativeAvailable) return devices;
    final count = _ppGetDevCount();
    final nameBuf = calloc<Uint8>(256);
    try {
      for (var i = 0; i < count; i++) {
        final len = _ppGetDevName(i, nameBuf.cast<Utf8>(), 256);
        if (len > 0) {
          final name = nameBuf.cast<Utf8>().toDartString();
          devices.add(AudioDeviceInfo(index: i, name: name));
        }
      }
    } finally {
      calloc.free(nameBuf);
    }
    return devices;
  }

  @override
  bool setOutputDevice(int deviceIndex) {
    if (!isNativeAvailable) return false;
    return _ppSetDev(deviceIndex) == 0;
  }
}

/// Parses 16-bit PCM WAV bytes into mono Float32List and sample rate.
(Float32List, int)? parseWavPcm(Uint8List bytes) {
  if (bytes.length < 44) return null;
  final bd = ByteData.sublistView(bytes);
  if (String.fromCharCodes(bytes.sublist(0, 4)) != 'RIFF' ||
      String.fromCharCodes(bytes.sublist(8, 12)) != 'WAVE') {
    return null;
  }

  int offset = 12;
  int channels = 1;
  int sampleRate = 44100;
  int bitsPerSample = 16;

  while (offset + 8 <= bytes.length) {
    final chunkId = String.fromCharCodes(bytes.sublist(offset, offset + 4));
    final chunkSize = bd.getUint32(offset + 4, Endian.little);
    final dataStart = offset + 8;

    if (chunkId == 'fmt ' && chunkSize >= 16 && dataStart + 16 <= bytes.length) {
      channels = bd.getUint16(dataStart + 2, Endian.little);
      sampleRate = bd.getUint32(dataStart + 4, Endian.little);
      bitsPerSample = bd.getUint16(dataStart + 14, Endian.little);
    } else if (chunkId == 'data' &&
        bitsPerSample == 16 &&
        channels >= 1 &&
        dataStart + chunkSize <= bytes.length) {
      final frameCount = chunkSize ~/ (2 * channels);
      final out = Float32List(frameCount);
      for (var i = 0; i < frameCount; i++) {
        double sum = 0.0;
        for (var c = 0; c < channels; c++) {
          final sample = bd.getInt16(
            dataStart + (i * channels + c) * 2,
            Endian.little,
          );
          sum += sample / 32768.0;
        }
        out[i] = sum / channels;
      }
      return (out, sampleRate);
    }
    offset = dataStart + chunkSize + (chunkSize.isOdd ? 1 : 0);
  }
  return null;
}
