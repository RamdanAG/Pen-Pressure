#include "pressure_audio_engine.h"

#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <mmsystem.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <mutex>
#include <thread>
#include <vector>

#pragma comment(lib, "winmm.lib")

namespace {

constexpr int32_t kSampleRate = 44100;
constexpr int32_t kBlockFrames = 512;
constexpr int32_t kNumBuffers = 4;
constexpr int32_t kMaxSlots = 64;
constexpr int32_t kMaxVoices = 16;
constexpr int32_t kWaveformSize = 256;  // Must be power of 2

struct SoundBuffer {
  std::vector<float> samples;
  int32_t sample_rate = kSampleRate;
  bool loaded = false;
};

struct Voice {
  bool active = false;
  int32_t slot_id = 0;
  double cursor = 0.0;
  double step = 1.0;
  float gain = 1.0f;
  int32_t variation = 0;
  float lp_state = 0.0f;
};

struct SketchVoice {
  bool active = false;
  int32_t slot_id = 0;
  double cursor = 0.0;
  double step = 1.0;
  float current_gain = 0.0f;
  float target_gain = 0.0f;
};

struct AudioState {
  std::mutex mutex;
  HWAVEOUT wave_out = nullptr;
  HANDLE wave_event = nullptr;
  std::thread audio_thread;
  std::atomic<bool> running{false};
  std::atomic<float> master_volume{0.8f};
  int32_t current_device = -1;

  SoundBuffer slots[kMaxSlots];
  Voice voices[kMaxVoices];
  SketchVoice sketch;

  std::vector<WAVEHDR> headers;
  std::vector<std::vector<int16_t>> buffers;

  float waveform[kWaveformSize] = {0.0f};
  std::atomic<uint32_t> waveform_write_idx{0};
};

AudioState g_state;

void RenderAudioBlock(int16_t* out_pcm, int32_t frames) {
  std::lock_guard<std::mutex> lock(g_state.mutex);
  const float master = std::clamp(g_state.master_volume.load(), 0.0f, 1.5f);

  for (int32_t i = 0; i < frames; ++i) {
    float mix = 0.0f;

    // 1. Continuous sketch / pencil voice with smooth gain ramping
    SketchVoice& sk = g_state.sketch;
    const float target = sk.active ? sk.target_gain : 0.0f;
    sk.current_gain += 0.008f * (target - sk.current_gain);
    if (sk.current_gain > 0.0005f) {
      const SoundBuffer& buf = g_state.slots[sk.slot_id];
      if (buf.loaded && !buf.samples.empty()) {
        const size_t n = buf.samples.size();
        const size_t idx0 = static_cast<size_t>(sk.cursor) % n;
        const size_t idx1 = (idx0 + 1) % n;
        const double frac = sk.cursor - std::floor(sk.cursor);
        const float sample = static_cast<float>(
            buf.samples[idx0] * (1.0 - frac) + buf.samples[idx1] * frac);
        mix += sample * sk.current_gain;
        sk.cursor += sk.step;
        if (sk.cursor >= static_cast<double>(n)) {
          sk.cursor = std::fmod(sk.cursor, static_cast<double>(n));
        }
      }
    }

    // 2. Polyphonic one-shot voices
    for (int32_t v = 0; v < kMaxVoices; ++v) {
      Voice& voice = g_state.voices[v];
      if (!voice.active) continue;

      const SoundBuffer& buf = g_state.slots[voice.slot_id];
      if (!buf.loaded || buf.samples.empty()) {
        voice.active = false;
        continue;
      }

      const size_t idx0 = static_cast<size_t>(voice.cursor);
      if (idx0 >= buf.samples.size()) {
        voice.active = false;
        continue;
      }

      const size_t idx1 = std::min(idx0 + 1, buf.samples.size() - 1);
      const double frac = voice.cursor - static_cast<double>(idx0);
      float sample = static_cast<float>(
          buf.samples[idx0] * (1.0 - frac) + buf.samples[idx1] * frac);

      if (voice.variation == 1) {
        voice.lp_state += 0.18f * (sample - voice.lp_state);
        sample = voice.lp_state;
      } else if (voice.variation == 2) {
        sample = std::tanh(sample * 1.35f);
      }

      mix += sample * voice.gain;
      voice.cursor += voice.step;
    }

    mix *= master;
    mix = std::tanh(mix);

    const uint32_t widx =
        g_state.waveform_write_idx.fetch_add(1) & (kWaveformSize - 1);
    g_state.waveform[widx] = mix;

    const float clamped = std::clamp(mix, -1.0f, 1.0f);
    out_pcm[i] = static_cast<int16_t>(clamped * 32767.0f);
  }
}

void AudioThreadMain() {
  while (g_state.running.load()) {
    for (int32_t b = 0; b < kNumBuffers; ++b) {
      if (!g_state.running.load() || !g_state.wave_out) break;
      WAVEHDR& hdr = g_state.headers[b];
      if ((hdr.dwFlags & WHDR_DONE) || !(hdr.dwFlags & WHDR_INQUEUE)) {
        RenderAudioBlock(g_state.buffers[b].data(), kBlockFrames);
        waveOutWrite(g_state.wave_out, &hdr, sizeof(WAVEHDR));
      }
    }
    if (g_state.wave_event) {
      WaitForSingleObject(g_state.wave_event, 15);
    } else {
      Sleep(5);
    }
  }
}

bool OpenWaveOut(int32_t device_index) {
  WAVEFORMATEX wfx{};
  wfx.wFormatTag = WAVE_FORMAT_PCM;
  wfx.nChannels = 1;
  wfx.nSamplesPerSec = kSampleRate;
  wfx.wBitsPerSample = 16;
  wfx.nBlockAlign = (wfx.nChannels * wfx.wBitsPerSample) / 8;
  wfx.nAvgBytesPerSec = wfx.nSamplesPerSec * wfx.nBlockAlign;

  g_state.wave_event = CreateEvent(nullptr, FALSE, FALSE, nullptr);
  UINT dev_id =
      device_index < 0 ? WAVE_MAPPER : static_cast<UINT>(device_index);

  MMRESULT res = waveOutOpen(
      &g_state.wave_out, dev_id, &wfx,
      reinterpret_cast<DWORD_PTR>(g_state.wave_event), 0, CALLBACK_EVENT);
  if (res != MMSYSERR_NOERROR) {
    if (g_state.wave_event) {
      CloseHandle(g_state.wave_event);
      g_state.wave_event = nullptr;
    }
    return false;
  }

  g_state.headers.assign(kNumBuffers, WAVEHDR{});
  g_state.buffers.assign(kNumBuffers, std::vector<int16_t>(kBlockFrames, 0));

  for (int32_t b = 0; b < kNumBuffers; ++b) {
    WAVEHDR& hdr = g_state.headers[b];
    hdr.lpData = reinterpret_cast<LPSTR>(g_state.buffers[b].data());
    hdr.dwBufferLength = static_cast<DWORD>(kBlockFrames * sizeof(int16_t));
    waveOutPrepareHeader(g_state.wave_out, &hdr, sizeof(WAVEHDR));
    hdr.dwFlags |= WHDR_DONE;
  }

  g_state.current_device = device_index;
  g_state.running.store(true);
  g_state.audio_thread = std::thread(AudioThreadMain);
  return true;
}

void CloseWaveOut() {
  g_state.running.store(false);
  if (g_state.wave_event) {
    SetEvent(g_state.wave_event);
  }
  if (g_state.audio_thread.joinable()) {
    g_state.audio_thread.join();
  }
  if (g_state.wave_out) {
    waveOutReset(g_state.wave_out);
    for (auto& hdr : g_state.headers) {
      if (hdr.dwFlags & WHDR_PREPARED) {
        waveOutUnprepareHeader(g_state.wave_out, &hdr, sizeof(WAVEHDR));
      }
    }
    waveOutClose(g_state.wave_out);
    g_state.wave_out = nullptr;
  }
  if (g_state.wave_event) {
    CloseHandle(g_state.wave_event);
    g_state.wave_event = nullptr;
  }
  g_state.headers.clear();
  g_state.buffers.clear();
}

}  // namespace

extern "C" {

PP_API int32_t pp_audio_init(int32_t device_index) {
  if (g_state.running.load()) return 0;
  return OpenWaveOut(device_index) ? 0 : -1;
}

PP_API void pp_audio_shutdown(void) { CloseWaveOut(); }

PP_API int32_t pp_audio_load_pcm(int32_t slot_id, const float* samples,
                                 int32_t sample_count, int32_t sample_rate) {
  if (slot_id < 0 || slot_id >= kMaxSlots || !samples || sample_count <= 0) {
    return -1;
  }
  std::lock_guard<std::mutex> lock(g_state.mutex);
  SoundBuffer& buf = g_state.slots[slot_id];
  buf.samples.assign(samples, samples + sample_count);
  buf.sample_rate = sample_rate > 0 ? sample_rate : kSampleRate;
  buf.loaded = true;
  return 0;
}

PP_API int32_t pp_audio_load_wav(int32_t slot_id, const char* utf8_path) {
  if (slot_id < 0 || slot_id >= kMaxSlots || !utf8_path) return -1;

  int wlen = MultiByteToWideChar(CP_UTF8, 0, utf8_path, -1, nullptr, 0);
  if (wlen <= 0) return -2;
  std::wstring wpath(wlen, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8_path, -1, wpath.data(), wlen);

  FILE* f = nullptr;
  if (_wfopen_s(&f, wpath.c_str(), L"rb") != 0 || !f) return -3;

  uint8_t header[12];
  if (fread(header, 1, 12, f) != 12 || std::memcmp(header, "RIFF", 4) != 0 ||
      std::memcmp(header + 8, "WAVE", 4) != 0) {
    fclose(f);
    return -4;
  }

  uint16_t audio_format = 1;
  uint16_t channels = 1;
  uint32_t sample_rate = kSampleRate;
  uint16_t bits_per_sample = 16;
  std::vector<float> pcm_out;

  while (!feof(f)) {
    uint8_t chunk_hdr[8];
    if (fread(chunk_hdr, 1, 8, f) != 8) break;
    uint32_t chunk_size = *reinterpret_cast<uint32_t*>(chunk_hdr + 4);
    const long pad = (chunk_size & 1) ? 1 : 0;

    if (std::memcmp(chunk_hdr, "fmt ", 4) == 0 && chunk_size >= 16) {
      std::vector<uint8_t> fmt(chunk_size);
      if (fread(fmt.data(), 1, chunk_size, f) != chunk_size) break;
      if (pad) fseek(f, pad, SEEK_CUR);
      audio_format = *reinterpret_cast<uint16_t*>(fmt.data());
      channels = *reinterpret_cast<uint16_t*>(fmt.data() + 2);
      sample_rate = *reinterpret_cast<uint32_t*>(fmt.data() + 4);
      bits_per_sample = *reinterpret_cast<uint16_t*>(fmt.data() + 14);
    } else if (std::memcmp(chunk_hdr, "data", 4) == 0 && chunk_size > 0) {
      std::vector<uint8_t> raw(chunk_size);
      if (fread(raw.data(), 1, chunk_size, f) != chunk_size) break;
      if (channels >= 1) {
        const uint32_t bytes_per_sample = bits_per_sample / 8;
        if (bytes_per_sample > 0) {
          const size_t total_frames = chunk_size / (bytes_per_sample * channels);
          pcm_out.resize(total_frames);
          for (size_t i = 0; i < total_frames; ++i) {
            float sum = 0.0f;
            for (uint16_t c = 0; c < channels; ++c) {
              const size_t off = (i * channels + c) * bytes_per_sample;
              if (audio_format == 1 && bits_per_sample == 16) {
                const int16_t s = *reinterpret_cast<const int16_t*>(raw.data() + off);
                sum += static_cast<float>(s) / 32768.0f;
              } else if (audio_format == 1 && bits_per_sample == 24) {
                int32_t s = (raw[off]) | (raw[off + 1] << 8) |
                            (static_cast<int8_t>(raw[off + 2]) << 16);
                sum += static_cast<float>(s) / 8388608.0f;
              } else if (audio_format == 3 && bits_per_sample == 32) {
                sum += *reinterpret_cast<const float*>(raw.data() + off);
              }
            }
            pcm_out[i] = sum / static_cast<float>(channels);
          }
        }
      }
      break;
    } else {
      fseek(f, static_cast<long>(chunk_size) + pad, SEEK_CUR);
    }
  }
  fclose(f);

  if (pcm_out.empty()) return -5;
  return pp_audio_load_pcm(slot_id, pcm_out.data(),
                           static_cast<int32_t>(pcm_out.size()),
                           static_cast<int32_t>(sample_rate));
}

PP_API void pp_audio_trigger(int32_t slot_id, float gain,
                             float pitch_semitones, int32_t variation_mode) {
  if (slot_id < 0 || slot_id >= kMaxSlots) return;
  std::lock_guard<std::mutex> lock(g_state.mutex);
  if (!g_state.slots[slot_id].loaded) return;

  int32_t target = 0;
  double max_cursor = -1.0;
  for (int32_t v = 0; v < kMaxVoices; ++v) {
    if (!g_state.voices[v].active) {
      target = v;
      break;
    }
    if (g_state.voices[v].cursor > max_cursor) {
      max_cursor = g_state.voices[v].cursor;
      target = v;
    }
  }

  const double sr_ratio =
      static_cast<double>(g_state.slots[slot_id].sample_rate) /
      static_cast<double>(kSampleRate);
  const double pitch_ratio = std::pow(2.0, pitch_semitones / 12.0);

  Voice& voice = g_state.voices[target];
  voice.active = true;
  voice.slot_id = slot_id;
  voice.cursor = 0.0;
  voice.step = sr_ratio * pitch_ratio;
  voice.gain = std::clamp(gain, 0.0f, 2.0f);
  voice.variation = variation_mode;
  voice.lp_state = 0.0f;
}

PP_API void pp_audio_set_sketch(int32_t slot_id, int32_t active, float gain,
                                float pitch_semitones) {
  if (slot_id < 0 || slot_id >= kMaxSlots) return;
  std::lock_guard<std::mutex> lock(g_state.mutex);
  if (!g_state.slots[slot_id].loaded) {
    g_state.sketch.active = false;
    return;
  }
  const double sr_ratio =
      static_cast<double>(g_state.slots[slot_id].sample_rate) /
      static_cast<double>(kSampleRate);
  const double pitch_ratio = std::pow(2.0, pitch_semitones / 12.0);

  g_state.sketch.slot_id = slot_id;
  g_state.sketch.active = (active != 0);
  g_state.sketch.target_gain = std::clamp(gain, 0.0f, 2.0f);
  g_state.sketch.step = sr_ratio * pitch_ratio;
}

PP_API void pp_audio_set_master_volume(float volume) {
  g_state.master_volume.store(std::clamp(volume, 0.0f, 1.5f));
}

PP_API int32_t pp_audio_get_waveform(float* out_buffer, int32_t max_samples) {
  if (!out_buffer || max_samples <= 0) return 0;
  const int32_t count = std::min(max_samples, kWaveformSize);
  const uint32_t head = g_state.waveform_write_idx.load();
  for (int32_t i = 0; i < count; ++i) {
    const uint32_t idx =
        (head - static_cast<uint32_t>(count - i)) & (kWaveformSize - 1);
    out_buffer[i] = g_state.waveform[idx];
  }
  return count;
}

PP_API int32_t pp_audio_get_device_count(void) {
  return static_cast<int32_t>(waveOutGetNumDevs());
}

PP_API int32_t pp_audio_get_device_name(int32_t device_index, char* out_name,
                                        int32_t max_len) {
  if (!out_name || max_len <= 0) return -1;
  WAVEOUTCAPSW caps{};
  if (waveOutGetDevCapsW(static_cast<UINT>(device_index), &caps,
                         sizeof(caps)) != MMSYSERR_NOERROR) {
    return -1;
  }
  int written = WideCharToMultiByte(CP_UTF8, 0, caps.szPname, -1, out_name,
                                    max_len, nullptr, nullptr);
  return written > 0 ? written : -1;
}

PP_API int32_t pp_audio_set_device(int32_t device_index) {
  CloseWaveOut();
  return OpenWaveOut(device_index) ? 0 : -1;
}

}  // extern "C"
