#include "BitrateMeter.h"

#include <QCoreApplication>
#include <QFile>
#include <QPointer>
#include <QThreadPool>
#include <algorithm>
#include <cstring>

namespace {
using State = BitrateMeter::State;
using Frame = BitrateMeter::Frame;

constexpr qint64 rerunStep = 256 * 1024;   // index again once this much more has downloaded
constexpr qint64 windowUs = 500000;         // half of the averaging window

qint64 id3Size(const uchar *data, qint64 limit)
{
    if (limit < 10 || std::memcmp(data, "ID3", 3) != 0)
        return 0;
    const qint64 size = (qint64(data[6] & 127) << 21) | ((data[7] & 127) << 14) | ((data[8] & 127) << 7) | (data[9] & 127);
    return 10 + size + ((data[5] & 0x10) ? 10 : 0);
}

// ---- MP3 ----

struct Mp3Header
{
    int length = 0;
    int samples = 0;
    int sampleRate = 0;
};

bool mp3Header(const uchar *p, Mp3Header &h)
{
    if (p[0] != 0xff || (p[1] & 0xe0) != 0xe0)
        return false;
    const int version = (p[1] >> 3) & 3;       // 0: 2.5, 2: 2, 3: 1
    const int layer = (p[1] >> 1) & 3;         // 1: III, 2: II, 3: I
    const int rateIndex = p[2] >> 4;
    const int frequencyIndex = (p[2] >> 2) & 3;
    if (version == 1 || layer == 0 || rateIndex == 0 || rateIndex == 15 || frequencyIndex == 3 || (p[3] & 3) == 2)
        return false;
    static const int rates[5][15] = {
        {0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448},   // V1 L1
        {0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384},      // V1 L2
        {0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320},       // V1 L3
        {0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256},      // V2 L1
        {0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160},           // V2 L2/L3
    };
    static const int frequencies[3] = {44100, 48000, 32000};
    const bool mpeg1 = version == 3;
    const int table = mpeg1 ? 3 - layer : (layer == 3 ? 3 : 4);
    const int bitrate = rates[table][rateIndex] * 1000;
    h.sampleRate = frequencies[frequencyIndex] >> (mpeg1 ? 0 : version == 2 ? 1 : 2);
    const int padding = (p[2] >> 1) & 1;
    if (layer == 3) {
        h.length = (12 * bitrate / h.sampleRate + padding) * 4;
        h.samples = 384;
    } else {
        const int factor = layer == 1 && !mpeg1 ? 72 : 144;
        h.length = factor * bitrate / h.sampleRate + padding;
        h.samples = layer == 1 && !mpeg1 ? 576 : 1152;
    }
    return h.length > 4;
}

void parseMp3(const uchar *data, qint64 limit, bool complete, State &s, std::vector<Frame> &out)
{
    if (s.stage == 0) {
        if (limit < 10 && !complete)
            return;
        s.offset = id3Size(data, limit);
        s.stage = 2;
    }
    while (s.offset + 4 <= limit) {
        Mp3Header h;
        if (!mp3Header(data + s.offset, h)) {
            s.synced = false;
            ++s.offset;
            continue;
        }
        const qint64 next = s.offset + h.length;
        if (next > limit)
            break;   // the frame is not fully downloaded yet
        Mp3Header following;
        // Away from a known frame, a lone sync pattern must be confirmed by the next header.
        if (!s.synced && next + 4 <= limit && !mp3Header(data + next, following)) {
            ++s.offset;
            continue;
        }
        if (!s.synced && next + 4 > limit && !complete)
            break;
        s.timeUs += h.samples * 1e6 / h.sampleRate;
        out.push_back({qint64(s.timeUs), h.length});
        s.offset = next;
        s.synced = true;
    }
    if (complete)
        s.done = true;
}

// ---- FLAC ----

uchar crc8(const uchar *p, int length)
{
    uchar crc = 0;
    for (int i = 0; i < length; ++i) {
        crc ^= p[i];
        for (int bit = 0; bit < 8; ++bit)
            crc = crc & 0x80 ? uchar((crc << 1) ^ 0x07) : uchar(crc << 1);
    }
    return crc;
}

struct FlacHeader
{
    int samples = 0;
    bool variable = false;
    qint64 number = 0;
};

// Validates a frame header (including its CRC-8) at p; avail bytes may be read.
bool flacHeader(const uchar *p, qint64 avail, FlacHeader &h)
{
    if (avail < 6 || p[0] != 0xff || (p[1] & 0xfe) != 0xf8)
        return false;
    const int blockCode = p[2] >> 4;
    const int rateCode = p[2] & 15;
    if (blockCode == 0 || rateCode == 15 || (p[3] >> 4) >= 11 || ((p[3] >> 1) & 7) == 3 || (p[3] & 1))
        return false;
    int i = 4;
    const uchar lead = p[i];
    int extra = 0;
    qint64 number;
    if (!(lead & 0x80)) {
        number = lead;
    } else if ((lead & 0xe0) == 0xc0) {
        extra = 1; number = lead & 0x1f;
    } else if ((lead & 0xf0) == 0xe0) {
        extra = 2; number = lead & 0x0f;
    } else if ((lead & 0xf8) == 0xf0) {
        extra = 3; number = lead & 0x07;
    } else if ((lead & 0xfc) == 0xf8) {
        extra = 4; number = lead & 0x03;
    } else if ((lead & 0xfe) == 0xfc) {
        extra = 5; number = lead & 0x01;
    } else if (lead == 0xfe) {
        extra = 6; number = 0;
    } else {
        return false;
    }
    ++i;
    const int blockBytes = blockCode == 6 ? 1 : blockCode == 7 ? 2 : 0;
    const int rateBytes = rateCode == 12 ? 1 : rateCode == 13 || rateCode == 14 ? 2 : 0;
    if (avail < i + extra + blockBytes + rateBytes + 1)
        return false;
    for (int k = 0; k < extra; ++k, ++i) {
        if ((p[i] & 0xc0) != 0x80)
            return false;
        number = (number << 6) | (p[i] & 0x3f);
    }
    if (blockCode == 1)
        h.samples = 192;
    else if (blockCode <= 5)
        h.samples = 576 << (blockCode - 2);
    else if (blockCode == 6)
        h.samples = p[i] + 1;
    else if (blockCode == 7)
        h.samples = ((p[i] << 8) | p[i + 1]) + 1;
    else
        h.samples = 256 << (blockCode - 8);
    i += blockBytes + rateBytes;
    if (crc8(p, i) != p[i])
        return false;
    h.variable = p[1] & 1;
    h.number = number;
    return true;
}

void parseFlac(const uchar *data, qint64 limit, bool complete, State &s, std::vector<Frame> &out)
{
    if (s.stage == 0) {
        if (limit < 14 && !complete)
            return;
        const qint64 start = id3Size(data, limit);
        if (start + 4 > limit) {
            if (complete)
                s.failed = true;
            return;
        }
        if (std::memcmp(data + start, "fLaC", 4) != 0) {
            s.failed = true;
            return;
        }
        s.offset = start + 4;
        s.stage = 1;
    }
    while (s.stage == 1) {
        if (s.offset + 4 > limit)
            return;
        const uchar *block = data + s.offset;
        const qint64 length = (qint64(block[1]) << 16) | (block[2] << 8) | block[3];
        if (s.offset + 4 + length > limit)
            return;
        if ((block[0] & 0x7f) == 0 && length >= 18)   // STREAMINFO
            s.sampleRate = (block[14] << 12) | (block[15] << 4) | (block[16] >> 4);
        s.offset += 4 + length;
        if (block[0] & 0x80) {
            if (s.sampleRate <= 0) {
                s.failed = true;
                return;
            }
            s.stage = 2;
            s.scanFrom = s.offset;
        }
    }

    auto emitFrame = [&](qint64 end) {
        s.samples += s.pendingSamples;
        out.push_back({s.samples * 1000000 / s.sampleRate, end - s.offset});
    };
    auto findHeader = [&](qint64 from, bool chained, FlacHeader &h) -> qint64 {
        for (qint64 at = from; at + 16 <= limit || (complete && at + 6 <= limit); ++at) {
            const void *hit = std::memchr(data + at, 0xff, size_t(limit - at));
            if (!hit)
                return -1;
            at = static_cast<const uchar *>(hit) - data;
            if (!flacHeader(data + at, limit - at, h))
                continue;
            // A following frame must continue the numbering of the pending one.
            if (chained && (h.variable != s.variable
                            || h.number != (s.variable ? s.samples + s.pendingSamples : s.number + 1)))
                continue;
            return at;
        }
        return -1;
    };

    while (!s.done) {
        FlacHeader h;
        if (!s.pending) {
            const qint64 at = findHeader(s.scanFrom, false, h);
            if (at < 0) {
                s.scanFrom = qMax(s.scanFrom, limit - 16);
                s.done = complete;
                return;
            }
            s.offset = at;
            s.pending = true;
            s.pendingSamples = h.samples;
            s.variable = h.variable;
            s.number = h.number;
            if (h.variable)
                s.samples = h.number;
            s.scanFrom = at + 2;
        }
        const qint64 next = findHeader(s.scanFrom, true, h);
        if (next < 0) {
            if (complete) {
                emitFrame(limit);   // the last frame runs to the end of the file
                s.done = true;
            } else {
                s.scanFrom = qMax(s.scanFrom, limit - 16);
            }
            return;
        }
        emitFrame(next);
        s.offset = next;
        s.pendingSamples = h.samples;
        s.number = h.number;
        s.scanFrom = next + 2;
    }
}
}

BitrateMeter::BitrateMeter(QObject *parent)
    : QObject(parent)
{
}

void BitrateMeter::reset(const QString &path, const QString &extension)
{
    ++m_generation;
    m_running = false;
    m_path = path;
    const auto type = extension.toLower();
    m_format = path.isEmpty() ? Format::None
               : type == ".mp3" ? Format::Mp3
               : type == ".flac" ? Format::Flac
                                 : Format::None;
    m_state = {};
    m_state.format = m_format;
    m_available = m_parsedUpTo = 0;
    m_complete = false;
    m_times.assign(1, 0);
    m_bytes.assign(1, 0);
}

void BitrateMeter::extend(qint64 available, bool complete)
{
    if (m_format == Format::None || m_state.failed || m_state.done)
        return;
    m_available = qMax(m_available, available);
    m_complete = m_complete || complete;
    if (!m_running && (m_complete || m_available - m_parsedUpTo >= rerunStep))
        run();
}

void BitrateMeter::run()
{
    m_running = true;
    m_parsedUpTo = m_available;
    QPointer<BitrateMeter> self(this);
    QThreadPool::globalInstance()->start([self, path = m_path, state = m_state, limit = m_available,
                                          complete = m_complete, generation = m_generation]() mutable {
        std::vector<Frame> frames;
        QFile file(path);
        if (file.open(QIODevice::ReadOnly) && limit > 0 && file.size() >= limit) {
            if (const uchar *data = file.map(0, limit)) {
                if (state.format == Format::Mp3)
                    parseMp3(data, limit, complete, state, frames);
                else
                    parseFlac(data, limit, complete, state, frames);
                file.unmap(const_cast<uchar *>(data));
            }
        }
        if (complete)
            state.done = true;   // nothing more will arrive; never rerun on a truncated file
        // Post through the application object: the meter may be gone by the time this runs.
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, state, frames = std::move(frames), generation] {
            if (!self || generation != self->m_generation)
                return;
            self->m_running = false;
            self->m_state = state;
            for (const auto &frame : frames) {
                self->m_times.push_back(frame.endUs);
                self->m_bytes.push_back(self->m_bytes.back() + frame.bytes);
            }
            if (!self->m_state.done && !self->m_state.failed
                && (self->m_available > self->m_parsedUpTo || self->m_complete))
                self->extend(self->m_available, self->m_complete);
        }, Qt::QueuedConnection);
    });
}

int BitrateMeter::bitrateAt(qint64 positionMs) const
{
    if (m_times.size() < 2)
        return 0;
    const qint64 at = positionMs * 1000;
    // Whole frames inside [at - window, at + window], clipped to what is indexed.
    const auto first = std::lower_bound(m_times.cbegin(), m_times.cend(), at - windowUs);
    auto last = std::upper_bound(m_times.cbegin(), m_times.cend(), at + windowUs);
    if (first == m_times.cend() || last == m_times.cbegin())
        return 0;
    --last;
    if (last <= first || at > m_times.back())
        return 0;
    const qint64 span = *last - *first;
    if (span < windowUs / 2)
        return 0;
    const auto i = first - m_times.cbegin();
    const auto j = last - m_times.cbegin();
    return int((m_bytes[j] - m_bytes[i]) * 8 * 1000000 / span);
}
