#pragma once

#include <QObject>
#include <QString>
#include <vector>

// Measures the bitrate actually being played. A pool thread indexes the cached audio file's
// frames (MP3 and FLAC: byte size and duration of each frame) through its own read-only
// mapping, so the player's reads are never touched. bitrateAt() then sums the frames around
// the play position. Indexing follows a file that is still downloading: extend() is called
// as contiguous bytes arrive and only that prefix is read.
class BitrateMeter final : public QObject
{
    Q_OBJECT
public:
    explicit BitrateMeter(QObject *parent = nullptr);

    // Starts over for another file; an empty path or an unsupported extension disables it.
    void reset(const QString &path = {}, const QString &extension = {});
    // The first `available` bytes are written; `complete` means the file will not grow.
    void extend(qint64 available, bool complete);
    // Bits per second over about one second around `positionMs`, or 0 if not indexed yet.
    int bitrateAt(qint64 positionMs) const;
    bool active() const { return m_format != Format::None; }

    enum class Format { None, Mp3, Flac };
    // Parser progress, carried between incremental runs.
    struct State
    {
        Format format = Format::None;
        int stage = 0;            // 0: before the stream header, 1: FLAC metadata, 2: frames
        qint64 offset = 0;        // MP3: next frame; FLAC: start of the pending frame
        qint64 scanFrom = 0;      // FLAC: where the search for the next frame resumes
        int sampleRate = 0;
        qint64 samples = 0;       // samples before `offset` (FLAC)
        double timeUs = 0;        // time at `offset` (MP3)
        bool synced = false;      // MP3: the previous frame was valid
        bool pending = false;     // FLAC: a frame header was read at `offset`
        int pendingSamples = 0;
        bool variable = false;
        qint64 number = -1;       // FLAC frame or sample number of the pending frame
        bool failed = false;
        bool done = false;
    };
    struct Frame
    {
        qint64 endUs;
        qint64 bytes;
    };

private:
    void run();

    QString m_path;
    Format m_format = Format::None;
    State m_state;
    int m_generation = 0;
    bool m_running = false;
    qint64 m_available = 0;     // bytes the file has now
    qint64 m_parsedUpTo = 0;    // `m_available` at the last run
    bool m_complete = false;
    std::vector<qint64> m_times{0};   // frame boundaries, microseconds
    std::vector<qint64> m_bytes{0};   // bytes before each boundary
};
