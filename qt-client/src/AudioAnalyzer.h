#pragma once

#include <QAudioBuffer>
#include <QAudioBufferOutput>
#include <QObject>
#include <QTimer>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

#include <array>
#include <vector>

class QMediaPlayer;

// Real-time audio spectrum, energy, and beat/onset analyzer attached to QMediaPlayer
// via Qt 6.8+ QAudioBufferOutput. Zero external DSP dependencies (embedded radix-2 FFT).
// Idle when `active` is false so browsing pages incur zero CPU cost.
class AudioAnalyzer final : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Supplied by Library")

    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(qreal energy READ energy NOTIFY updated)
    Q_PROPERTY(qreal bass READ bass NOTIFY updated)
    Q_PROPERTY(qreal mid READ mid NOTIFY updated)
    Q_PROPERTY(qreal high READ high NOTIFY updated)
    Q_PROPERTY(qreal beatPulse READ beatPulse NOTIFY updated)
    Q_PROPERTY(int beatCount READ beatCount NOTIFY beatDetected)
    Q_PROPERTY(qreal spectralCentroid READ spectralCentroid NOTIFY updated)
    Q_PROPERTY(qreal tempoEnergy READ tempoEnergy NOTIFY updated)
    Q_PROPERTY(qreal bpm READ bpm NOTIFY updated)
    Q_PROPERTY(QVariantList bands READ bands NOTIFY updated)

public:
    explicit AudioAnalyzer(QObject *parent = nullptr);
    ~AudioAnalyzer() override = default;

    void attach(QMediaPlayer *player);
    void reset();

    bool active() const { return m_active; }
    void setActive(bool active);

    qreal energy() const { return m_energy; }
    qreal bass() const { return m_bass; }
    qreal mid() const { return m_mid; }
    qreal high() const { return m_high; }
    qreal beatPulse() const { return m_beatPulse; }
    int beatCount() const { return m_beatCount; }
    qreal spectralCentroid() const { return m_spectralCentroid; }
    qreal tempoEnergy() const { return m_tempoEnergy; }
    qreal bpm() const { return m_bpm; }
    QVariantList bands() const { return m_bands; }

signals:
    void activeChanged();
    void updated();
    void beatDetected();

private:
    static constexpr int kFftSize = 512;
    static constexpr int kHalfFft = kFftSize / 2;
    static constexpr int kFluxHistory = 43;
    static constexpr int kBandCount = 16;

    void onAudioBuffer(const QAudioBuffer &buffer);
    void processFrame(int sampleRate);
    void tick();

    QAudioBufferOutput m_bufferOutput;
    QTimer m_tick;
    bool m_active = false;
    bool m_hasAudio = false;
    qint64 m_lastBufferMs = 0;

    // PCM ring accumulation for 512-pt FFT frames
    std::array<float, kFftSize> m_window{};
    std::array<float, kFftSize> m_pcm{};
    int m_pcmFill = 0;

    // Spectral flux & adaptive beat detection history
    std::array<float, kHalfFft> m_prevMag{};
    std::array<float, kFluxHistory> m_fluxHistory{};
    int m_fluxIndex = 0;
    int m_fluxFilled = 0;
    qint64 m_lastBeatMs = 0;
    std::vector<qreal> m_beatIntervals;

    // Adaptive gain normalization (smooth slow peak)
    float m_agcOverall = 0.08f;
    float m_agcBass = 0.08f;
    float m_agcMid = 0.06f;
    float m_agcHigh = 0.04f;

    // Raw targets from FFT (updated per audio buffer)
    qreal m_targetEnergy = 0.0;
    qreal m_targetBass = 0.0;
    qreal m_targetMid = 0.0;
    qreal m_targetHigh = 0.0;
    qreal m_targetCentroid = 0.35;
    std::array<qreal, kBandCount> m_targetBands{};

    // Smoothed QML-facing values (updated at 60Hz)
    qreal m_energy = 0.0;
    qreal m_bass = 0.0;
    qreal m_mid = 0.0;
    qreal m_high = 0.0;
    qreal m_beatPulse = 0.0;
    int m_beatCount = 0;
    qreal m_spectralCentroid = 0.35;
    qreal m_tempoEnergy = 0.25;
    qreal m_bpm = 96.0;
    QVariantList m_bands;
};
