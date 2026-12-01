#include "AudioAnalyzer.h"

#include <QAudioFormat>
#include <QDateTime>
#include <QMediaPlayer>

#include <algorithm>
#include <cmath>
#include <complex>
#include <numeric>

namespace {
constexpr float kPi = 3.14159265358979323846f;

// In-place iterative radix-2 Cooley-Tukey FFT (N must be power of two).
void fftRadix2(std::complex<float> *data, int n)
{
    int j = 0;
    for (int i = 1; i < n; ++i) {
        int bit = n >> 1;
        while (j & bit) {
            j ^= bit;
            bit >>= 1;
        }
        j ^= bit;
        if (i < j)
            std::swap(data[i], data[j]);
    }
    for (int len = 2; len <= n; len <<= 1) {
        const float angle = -2.0f * kPi / float(len);
        const std::complex<float> wlen(std::cos(angle), std::sin(angle));
        for (int i = 0; i < n; i += len) {
            std::complex<float> w(1.0f, 0.0f);
            const int half = len >> 1;
            for (int k = 0; k < half; ++k) {
                const auto u = data[i + k];
                const auto v = data[i + k + half] * w;
                data[i + k] = u + v;
                data[i + k + half] = u - v;
                w *= wlen;
            }
        }
    }
}

float readSampleNormalized(const QAudioBuffer &buffer, const char *raw, int sampleIndex,
                           QAudioFormat::SampleFormat fmt)
{
    switch (fmt) {
    case QAudioFormat::Float:
        return reinterpret_cast<const float *>(raw)[sampleIndex];
    case QAudioFormat::Int16:
        return float(reinterpret_cast<const qint16 *>(raw)[sampleIndex]) / 32768.0f;
    case QAudioFormat::Int32:
        return float(reinterpret_cast<const qint32 *>(raw)[sampleIndex]) / 2147483648.0f;
    case QAudioFormat::UInt8:
        return (float(reinterpret_cast<const quint8 *>(raw)[sampleIndex]) - 128.0f) / 128.0f;
    default:
        Q_UNUSED(buffer)
        return 0.0f;
    }
}
} // namespace

AudioAnalyzer::AudioAnalyzer(QObject *parent)
    : QObject(parent)
{
    for (int i = 0; i < kFftSize; ++i)
        m_window[i] = 0.5f * (1.0f - std::cos(2.0f * kPi * float(i) / float(kFftSize - 1)));

    m_bands.reserve(kBandCount);
    for (int i = 0; i < kBandCount; ++i)
        m_bands.append(0.0);

    connect(&m_bufferOutput, &QAudioBufferOutput::audioBufferReceived,
            this, &AudioAnalyzer::onAudioBuffer);

    m_tick.setInterval(16); // ~60 Hz UI-friendly update cadence
    m_tick.setTimerType(Qt::PreciseTimer);
    connect(&m_tick, &QTimer::timeout, this, &AudioAnalyzer::tick);
}

void AudioAnalyzer::attach(QMediaPlayer *player)
{
    if (!player)
        return;
    player->setAudioBufferOutput(&m_bufferOutput);
}

void AudioAnalyzer::setActive(bool active)
{
    if (m_active == active)
        return;
    m_active = active;
    if (m_active) {
        m_tick.start();
    } else {
        m_tick.stop();
        reset();
    }
    emit activeChanged();
}

void AudioAnalyzer::reset()
{
    m_pcmFill = 0;
    m_prevMag.fill(0.0f);
    m_fluxHistory.fill(0.0f);
    m_fluxIndex = 0;
    m_fluxFilled = 0;
    m_beatIntervals.clear();
    m_hasAudio = false;
    m_agcOverall = 0.08f;
    m_agcBass = 0.08f;
    m_agcMid = 0.06f;
    m_agcHigh = 0.04f;
    m_targetEnergy = 0.0;
    m_targetBass = 0.0;
    m_targetMid = 0.0;
    m_targetHigh = 0.0;
    m_targetCentroid = 0.35;
    m_targetBands.fill(0.0);
    m_energy = 0.0;
    m_bass = 0.0;
    m_mid = 0.0;
    m_high = 0.0;
    m_beatPulse = 0.0;
    m_spectralCentroid = 0.35;
    m_tempoEnergy = 0.25;
    m_bpm = 96.0;
    for (int i = 0; i < kBandCount; ++i)
        m_bands[i] = 0.0;
    emit updated();
}

void AudioAnalyzer::onAudioBuffer(const QAudioBuffer &buffer)
{
    if (!m_active || !buffer.isValid())
        return;

    const QAudioFormat fmt = buffer.format();
    const int channels = std::max(1, fmt.channelCount());
    const int frameCount = buffer.frameCount();
    const int sampleRate = fmt.sampleRate() > 0 ? fmt.sampleRate() : 44100;
    if (frameCount <= 0)
        return;

    const char *raw = buffer.constData<char>();
    const auto sampleFmt = fmt.sampleFormat();

    // Downsample step if buffer is huge (>2048 frames) to keep DSP ultra-light
    const int stride = frameCount > 4096 ? 2 : 1;
    const int effectiveRate = sampleRate / stride;

    for (int f = 0; f < frameCount; f += stride) {
        float mono = 0.0f;
        const int base = f * channels;
        for (int c = 0; c < channels; ++c)
            mono += readSampleNormalized(buffer, raw, base + c, sampleFmt);
        mono /= float(channels);

        m_pcm[m_pcmFill++] = mono;
        if (m_pcmFill >= kFftSize) {
            processFrame(effectiveRate);
            // 50% overlap for crisp transient/beat sensitivity
            std::copy(m_pcm.begin() + kHalfFft, m_pcm.end(), m_pcm.begin());
            m_pcmFill = kHalfFft;
        }
    }

    m_hasAudio = true;
    m_lastBufferMs = QDateTime::currentMSecsSinceEpoch();
}

void AudioAnalyzer::processFrame(int sampleRate)
{
    std::array<std::complex<float>, kFftSize> fft{};
    float sumSq = 0.0f;
    for (int i = 0; i < kFftSize; ++i) {
        const float s = m_pcm[i];
        sumSq += s * s;
        fft[i] = std::complex<float>(s * m_window[i], 0.0f);
    }
    const float rms = std::sqrt(sumSq / float(kFftSize));

    fftRadix2(fft.data(), kFftSize);

    const float binHz = float(sampleRate) / float(kFftSize);
    float bassSum = 0.0f;
    int bassCount = 0;
    float midSum = 0.0f;
    int midCount = 0;
    float highSum = 0.0f;
    int highCount = 0;

    float flux = 0.0f;
    float centroidNum = 0.0f;
    float centroidDen = 0.0f;

    std::array<float, kHalfFft> mag{};
    for (int i = 1; i < kHalfFft; ++i) {
        const float m = std::abs(fft[i]) / float(kHalfFft);
        mag[i] = m;
        const float hz = float(i) * binHz;

        // Emphasize low/low-mid spectral flux for musical drum/bass beats
        const float diff = m - m_prevMag[i];
        if (diff > 0.0f && hz <= 4200.0f) {
            const float weight = (hz <= 240.0f) ? 2.4f : (hz <= 1200.0f ? 1.1f : 0.6f);
            flux += diff * weight;
        }
        m_prevMag[i] = m;

        if (hz >= 25.0f && hz < 180.0f) {
            bassSum += m;
            ++bassCount;
        } else if (hz >= 180.0f && hz < 2200.0f) {
            midSum += m;
            ++midCount;
        } else if (hz >= 2200.0f && hz < 11000.0f) {
            highSum += m;
            ++highCount;
        }

        centroidNum += hz * m;
        centroidDen += m;
    }

    const float rawBass = bassCount > 0 ? (bassSum / float(bassCount)) : 0.0f;
    const float rawMid = midCount > 0 ? (midSum / float(midCount)) : 0.0f;
    const float rawHigh = highCount > 0 ? (highSum / float(highCount)) : 0.0f;

    // Gentle AGC so quiet acoustic tracks and loud masters both stay lively
    auto adaptPeak = [](float &peak, float value, float floorVal) {
        if (value > peak)
            peak = peak * 0.85f + value * 0.15f;
        else
            peak = std::max(floorVal, peak * 0.996f);
        return std::clamp(value / std::max(floorVal, peak), 0.0f, 1.0f);
    };

    const float normEnergy = adaptPeak(m_agcOverall, rms, 0.025f);
    const float normBass = adaptPeak(m_agcBass, rawBass, 0.020f);
    const float normMid = adaptPeak(m_agcMid, rawMid, 0.012f);
    const float normHigh = adaptPeak(m_agcHigh, rawHigh, 0.006f);

    // Silence gate
    const bool silent = rms < 0.0025f;
    m_targetEnergy = silent ? 0.0 : qreal(normEnergy);
    m_targetBass = silent ? 0.0 : qreal(normBass);
    m_targetMid = silent ? 0.0 : qreal(normMid);
    m_targetHigh = silent ? 0.0 : qreal(normHigh);

    if (centroidDen > 1e-5f && !silent) {
        const float hz = centroidNum / centroidDen;
        m_targetCentroid = std::clamp(qreal((hz - 350.0f) / 3600.0f), 0.0, 1.0);
    }

    // 16 logarithmic frequency bands for visualizers
    const float minHz = 45.0f;
    const float maxHz = std::min(12000.0f, float(sampleRate) * 0.45f);
    const float ratio = std::pow(maxHz / minHz, 1.0f / float(kBandCount));
    for (int b = 0; b < kBandCount; ++b) {
        const float f0 = minHz * std::pow(ratio, float(b));
        const float f1 = f0 * ratio;
        const int i0 = std::clamp(int(std::floor(f0 / binHz)), 1, kHalfFft - 1);
        const int i1 = std::clamp(int(std::ceil(f1 / binHz)), i0 + 1, kHalfFft);
        float bandMax = 0.0f;
        for (int i = i0; i < i1; ++i)
            bandMax = std::max(bandMax, mag[i]);
        const float scaled = std::clamp(std::sqrt(bandMax / std::max(0.015f, m_agcMid * 1.4f)), 0.0f, 1.0f);
        m_targetBands[b] = silent ? 0.0 : qreal(scaled);
    }

    // Adaptive spectral-flux beat/onset detection
    m_fluxHistory[m_fluxIndex] = flux;
    m_fluxIndex = (m_fluxIndex + 1) % kFluxHistory;
    m_fluxFilled = std::min(kFluxHistory, m_fluxFilled + 1);

    if (m_fluxFilled >= 12 && !silent) {
        float mean = 0.0f;
        for (int i = 0; i < m_fluxFilled; ++i)
            mean += m_fluxHistory[i];
        mean /= float(m_fluxFilled);

        float var = 0.0f;
        for (int i = 0; i < m_fluxFilled; ++i) {
            const float d = m_fluxHistory[i] - mean;
            var += d * d;
        }
        const float stdev = std::sqrt(var / float(m_fluxFilled));
        const float threshold = mean + std::max(0.025f, stdev * 1.38f);

        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        // Minimum 240ms between beats (~250 BPM upper ceiling) to avoid double-triggers
        if (flux > threshold && (now - m_lastBeatMs) >= 240 && (normBass > 0.22f || normEnergy > 0.28f)) {
            const qint64 dt = now - m_lastBeatMs;
            m_lastBeatMs = now;

            const qreal strength = std::clamp(qreal((flux - mean) / std::max(0.03f, stdev * 2.4f)), 0.45, 1.0);
            m_beatPulse = std::max(m_beatPulse, strength);
            ++m_beatCount;

            // Update rolling BPM estimate when interval is within musical range (300ms..1100ms)
            if (dt >= 300 && dt <= 1100) {
                m_beatIntervals.push_back(qreal(dt));
                if (m_beatIntervals.size() > 14)
                    m_beatIntervals.erase(m_beatIntervals.begin());
                if (m_beatIntervals.size() >= 4) {
                    auto sorted = m_beatIntervals;
                    std::sort(sorted.begin(), sorted.end());
                    const qreal medianMs = sorted[sorted.size() / 2];
                    const qreal estBpm = std::clamp(60000.0 / medianMs, 58.0, 185.0);
                    m_bpm = m_bpm * 0.80 + estBpm * 0.20;
                }
            }
            emit beatDetected();
        }
    }
}

void AudioAnalyzer::tick()
{
    if (!m_active)
        return;

    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    // If paused or audio stalled >220ms, smoothly decay targets toward zero
    if (!m_hasAudio || (now - m_lastBufferMs) > 220) {
        m_targetEnergy *= 0.84;
        m_targetBass *= 0.84;
        m_targetMid *= 0.84;
        m_targetHigh *= 0.84;
        for (auto &b : m_targetBands)
            b *= 0.84;
    }

    // Fast attack, smooth organic release
    auto follow = [](qreal cur, qreal tgt, qreal attack, qreal release) {
        const qreal k = tgt > cur ? attack : release;
        return cur + (tgt - cur) * k;
    };

    m_energy = follow(m_energy, m_targetEnergy, 0.36, 0.12);
    m_bass = follow(m_bass, m_targetBass, 0.48, 0.16);
    m_mid = follow(m_mid, m_targetMid, 0.34, 0.13);
    m_high = follow(m_high, m_targetHigh, 0.40, 0.18);
    m_spectralCentroid = follow(m_spectralCentroid, m_targetCentroid, 0.08, 0.08);
    m_beatPulse *= 0.86; // ~100ms half-life punchy decay
    if (m_beatPulse < 0.005)
        m_beatPulse = 0.0;

    // Slow macro mood indicator (~4 second time constant) combining loudness + bass punch
    const qreal macroSample = std::clamp(m_energy * 0.62 + m_bass * 0.26 + m_beatPulse * 0.32, 0.0, 1.0);
    m_tempoEnergy = m_tempoEnergy + (macroSample - m_tempoEnergy) * 0.014;

    for (int i = 0; i < kBandCount; ++i) {
        const qreal prev = m_bands[i].toDouble();
        m_bands[i] = follow(prev, m_targetBands[i], 0.45, 0.18);
    }

    emit updated();
}
