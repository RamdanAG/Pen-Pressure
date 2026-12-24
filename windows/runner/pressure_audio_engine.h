#ifndef PRESSURE_AUDIO_ENGINE_H_
#define PRESSURE_AUDIO_ENGINE_H_

#include <stdint.h>

#ifdef _WIN32
  #ifdef PRESSURE_AUDIO_EXPORTS
    #define PP_API __declspec(dllexport)
  #else
    #define PP_API __declspec(dllimport)
  #endif
#else
  #define PP_API
#endif

#ifdef __cplusplus
extern "C" {
#endif

// Initializes the native audio engine on the specified output device (-1 = default).
PP_API int32_t pp_audio_init(int32_t device_index);

// Shuts down the audio engine and releases all resources.
PP_API void pp_audio_shutdown(void);

// Loads a 16-bit/32-bit PCM WAV file from UTF-8 path into a sound slot (0..63).
// Returns 0 on success, negative on error.
PP_API int32_t pp_audio_load_wav(int32_t slot_id, const char* utf8_path);

// Loads raw mono float32 PCM samples (-1.0..1.0) into a sound slot (0..63).
PP_API int32_t pp_audio_load_pcm(int32_t slot_id, const float* samples,
                                 int32_t sample_count, int32_t sample_rate);

// Triggers a sound in slot_id with gain (0..2), pitch_semitones (-12..12),
// and variation_mode (0=normal, 1=soft/filtered, 2=bright/punchy).
PP_API void pp_audio_trigger(int32_t slot_id, float gain,
                             float pitch_semitones, int32_t variation_mode);

// Updates the continuous looping sketch/brush voice (active=1/0, gain, pitch).
PP_API void pp_audio_set_sketch(int32_t slot_id, int32_t active, float gain,
                                float pitch_semitones);

// Sets master volume (0.0..1.0).
PP_API void pp_audio_set_master_volume(float volume);

// Copies the latest mixed audio waveform samples into out_buffer.
// Returns the number of samples written.
PP_API int32_t pp_audio_get_waveform(float* out_buffer, int32_t max_samples);

// Returns the number of available Windows waveOut audio devices.
PP_API int32_t pp_audio_get_device_count(void);

// Writes the UTF-8 name of device_index into out_name (max_len bytes).
PP_API int32_t pp_audio_get_device_name(int32_t device_index, char* out_name,
                                        int32_t max_len);

// Switches active audio output device (-1 = default mapper).
PP_API int32_t pp_audio_set_device(int32_t device_index);

#ifdef __cplusplus
}
#endif

#endif  // PRESSURE_AUDIO_ENGINE_H_
