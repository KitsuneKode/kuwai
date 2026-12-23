#include <api/audio/audio_processing.h>
#include <cstdint>
#include <memory>
#include <algorithm>
#include <cstring>

extern "C" {
struct VadInst;
VadInst* WebRtcVad_Create();
void WebRtcVad_Free(VadInst*);
int WebRtcVad_Init(VadInst*);
int WebRtcVad_set_mode(VadInst*, int);
int WebRtcVad_Process(VadInst*, int, const int16_t*, size_t);
}

struct Audio {
    rtc::scoped_refptr<webrtc::AudioProcessing> apm = webrtc::AudioProcessingBuilder().Create();
    webrtc::StreamConfig mono{16000, 1};
    VadInst* vad = WebRtcVad_Create();
    VadInst* near = WebRtcVad_Create();
    int16_t reference[4480]{}, recent[640]{};
    int startup = 0;
    bool independent(const int16_t* mic, const int16_t* render) {
        std::memmove(reference, reference + 160, 4320 * sizeof(int16_t));
        std::copy_n(render, 160, reference + 4320);
        std::memmove(recent, recent + 160, 480 * sizeof(int16_t));
        std::copy_n(mic, 160, recent + 480);
        if (!startup && std::any_of(render, render + 160, [](int v){ return v != 0; })) startup = 1;
        if (!startup || startup > 125) return false;
        ++startup;
        if (WebRtcVad_Process(near, 16000, mic, 160) != 1) return false;
        double energy = 0;
        for (int i = 0; i < 640; i += 5) energy += int(recent[i]) * recent[i];
        if (energy < 128 * 290 * 290) return false;
        for (int offset = 0; offset <= 3840; ++offset) {
            double dot = 0, ref = 0;
            for (int i = 0; i < 640; i += 5) {
                int sample = reference[offset+i];
                ref += sample * sample;
                dot += sample * recent[i];
            }
            if (ref > 0 && dot * dot > 0.49 * ref * energy) return false;
        }
        return true;
    }
    ~Audio() { if (vad) WebRtcVad_Free(vad); if (near) WebRtcVad_Free(near); }
};

extern "C" Audio* kuu_open() {
    auto a = std::make_unique<Audio>();
    if (!a->near || WebRtcVad_Init(a->near) || WebRtcVad_set_mode(a->near, 2)) return nullptr;
    if (!a->apm || !a->vad || WebRtcVad_Init(a->vad) || WebRtcVad_set_mode(a->vad, 2))
        return nullptr;
    webrtc::AudioProcessing::Config config;
    config.echo_canceller.enabled = true;
    config.high_pass_filter.enabled = true;
    config.noise_suppression.enabled = true;
    a->apm->ApplyConfig(config);
    return a.release();
}

extern "C" int kuu_process(Audio* a, const int16_t* mic, const int16_t* render, int16_t* clean) {
    int16_t scratch[160];
    if (a->apm->ProcessReverseStream(render, a->mono, a->mono, scratch)
        || a->apm->set_stream_delay_ms(40)
        || a->apm->ProcessStream(mic, a->mono, a->mono, clean))
        return -1;
    if (a->independent(mic, render)) {
        std::copy_n(mic, 160, clean);
        return 1;
    }
    int64_t energy = 0;
    for (int i = 0; i < 160; i++) energy += int(clean[i]) * clean[i];
    int voice = WebRtcVad_Process(a->vad, 16000, clean, 160);
    return voice < 0 ? -1 : (voice && energy > 160 * 100 * 100);
}

extern "C" void kuu_close(Audio* a) { delete a; }
