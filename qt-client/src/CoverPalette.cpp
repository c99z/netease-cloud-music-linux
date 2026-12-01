#include "CoverPalette.h"

#include <QNetworkDiskCache>
#include <QNetworkProxy>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QStandardPaths>

#include <algorithm>
#include <array>
#include <cmath>
#include <vector>

namespace {

struct HueBucket {
    double weightSum = 0.0;
    double rSum = 0.0;
    double gSum = 0.0;
    double bSum = 0.0;
    double hueDeg = 0.0;
};

double hueDistanceDeg(double a, double b)
{
    double d = std::fabs(a - b);
    return std::min(d, 360.0 - d);
}

QColor clampAmbientColor(const QColor &raw, double minSat, double maxSat, double minLight, double maxLight)
{
    float h = 0.0f, s = 0.0f, l = 0.0f, a = 1.0f;
    raw.getHslF(&h, &s, &l, &a);
    if (h < 0.0f)
        h = 0.62f; // Cool indigo fallback for pure achromatic pixels
    s = float(std::clamp(double(s), minSat, maxSat));
    l = float(std::clamp(double(l), minLight, maxLight));
    return QColor::fromHslF(h, s, l, 1.0f);
}

QColor shiftHueColor(const QColor &seed, double hueDeltaDeg, double sat, double light)
{
    float h = 0.0f, s = 0.0f, l = 0.0f, a = 1.0f;
    seed.getHslF(&h, &s, &l, &a);
    if (h < 0.0f)
        h = 0.62f;
    double nh = std::fmod(double(h) * 360.0 + hueDeltaDeg + 720.0, 360.0) / 360.0;
    return QColor::fromHslF(float(nh), float(std::clamp(sat, 0.15, 0.92)),
                            float(std::clamp(light, 0.12, 0.72)), 1.0f);
}

} // namespace

CoverPalette::CoverPalette(QObject *parent)
    : QObject(parent)
{
    resetToDefault();
}

CoverPalette::~CoverPalette()
{
    if (m_reply)
        m_reply->abort();
}

void CoverPalette::resetToDefault()
{
    // Twilight indigo & warm amber default palette when no cover is loaded yet.
    m_base = QColor(14, 16, 30);
    m_colors[0] = QColor(58, 108, 224);
    m_colors[1] = QColor(214, 108, 72);
    m_colors[2] = QColor(138, 70, 194);
    m_colors[3] = QColor(232, 168, 96);
    m_colors[4] = QColor(42, 160, 204);
    m_ready = false;
}

QUrl CoverPalette::thumbnailUrl(const QUrl &url)
{
    const QString text = url.toString();
    static const QRegularExpression neteaseHost(QStringLiteral("^https?://p\\d+\\.music\\.126\\.net/"));
    if (!neteaseHost.match(text).hasMatch())
        return url;
    static const QRegularExpression paramRe(QStringLiteral("([?&])param=\\d+y\\d+"));
    if (paramRe.match(text).hasMatch()) {
        QString resized = text;
        resized.replace(paramRe, QStringLiteral("\\1param=80y80"));
        return QUrl(resized);
    }
    const QString sep = text.contains(QLatin1Char('?')) ? QStringLiteral("&") : QStringLiteral("?");
    return QUrl(text + sep + QStringLiteral("param=80y80"));
}

void CoverPalette::setSource(const QUrl &source)
{
    if (m_source == source)
        return;
    m_source = source;
    emit sourceChanged();

    if (m_reply) {
        m_reply->disconnect(this);
        m_reply->abort();
        m_reply->deleteLater();
        m_reply = nullptr;
    }

    if (!m_source.isValid() || m_source.isEmpty()) {
        resetToDefault();
        emit paletteChanged();
        return;
    }

    if (m_source.isLocalFile() || m_source.scheme() == QLatin1String("qrc")) {
        const QString path = m_source.isLocalFile()
            ? m_source.toLocalFile()
            : QStringLiteral(":") + m_source.path();
        QImage img(path);
        if (!img.isNull())
            extractFromImage(img);
        return;
    }

    if (!m_network) {
        m_network = new QNetworkAccessManager(this);
        auto *cache = new QNetworkDiskCache(m_network);
        cache->setCacheDirectory(QStandardPaths::writableLocation(QStandardPaths::CacheLocation)
                                 + QStringLiteral("/images"));
        cache->setMaximumCacheSize(512LL * 1024 * 1024);
        m_network->setCache(cache);
        m_network->setProxy(QNetworkProxy::NoProxy);
    }

    QNetworkRequest req(thumbnailUrl(m_source));
    req.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::PreferCache);
    m_reply = m_network->get(req);
    connect(m_reply, &QNetworkReply::finished, this, [this, reply = m_reply]() {
        if (!reply)
            return;
        reply->deleteLater();
        if (reply != m_reply)
            return;
        m_reply = nullptr;
        if (reply->error() != QNetworkReply::NoError)
            return;
        QImage img;
        if (img.loadFromData(reply->readAll()))
            extractFromImage(img);
    });
}

void CoverPalette::extractFromImage(const QImage &image)
{
    const QImage small = image.scaled(36, 36, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)
                              .convertToFormat(QImage::Format_RGB32);

    constexpr int kBuckets = 18; // 20-degree hue sectors
    std::array<HueBucket, kBuckets> buckets{};
    double avgR = 0.0, avgG = 0.0, avgB = 0.0;
    int totalPixels = 0;

    for (int y = 0; y < small.height(); ++y) {
        const auto *line = reinterpret_cast<const QRgb *>(small.constScanLine(y));
        for (int x = 0; x < small.width(); ++x) {
            const QColor c(line[x]);
            avgR += c.red();
            avgG += c.green();
            avgB += c.blue();
            ++totalPixels;

            float h = 0.0f, s = 0.0f, l = 0.0f, a = 1.0f;
            c.getHslF(&h, &s, &l, &a);
            if (h < 0.0f || s < 0.08f || l < 0.07f || l > 0.94f)
                continue;

            // Favor vivid, mid-luminance tones so fluid clouds stay rich and luminous.
            const double midL = 1.0 - std::fabs(double(l) - 0.50) * 1.45;
            const double w = (0.25 + double(s) * double(s) * 2.2) * std::max(0.15, midL);
            const int idx = std::clamp(int(std::floor(double(h) * kBuckets)) % kBuckets, 0, kBuckets - 1);
            buckets[idx].weightSum += w;
            buckets[idx].rSum += c.red() * w;
            buckets[idx].gSum += c.green() * w;
            buckets[idx].bSum += c.blue() * w;
        }
    }

    struct Candidate {
        double weight;
        QColor color;
        double hueDeg;
    };
    std::vector<Candidate> candidates;
    candidates.reserve(kBuckets);
    for (int i = 0; i < kBuckets; ++i) {
        if (buckets[i].weightSum <= 0.01)
            continue;
        const QColor mean(
            int(std::round(buckets[i].rSum / buckets[i].weightSum)),
            int(std::round(buckets[i].gSum / buckets[i].weightSum)),
            int(std::round(buckets[i].bSum / buckets[i].weightSum)));
        float h = 0.0f, s = 0.0f, l = 0.0f;
        mean.getHslF(&h, &s, &l);
        candidates.push_back({buckets[i].weightSum, mean, h < 0.0f ? 220.0 : double(h) * 360.0});
    }

    std::sort(candidates.begin(), candidates.end(),
              [](const Candidate &a, const Candidate &b) { return a.weight > b.weight; });

    // Pick up to 5 well-separated vibrant colors from the cover.
    std::vector<Candidate> picked;
    for (double minGap : {38.0, 20.0, 0.0}) {
        for (const auto &cand : candidates) {
            if (picked.size() >= 5)
                break;
            bool tooClose = false;
            for (const auto &p : picked) {
                if (hueDistanceDeg(p.hueDeg, cand.hueDeg) < minGap) {
                    tooClose = true;
                    break;
                }
            }
            if (!tooClose)
                picked.push_back(cand);
        }
        if (picked.size() >= 5)
            break;
    }

    // Build deep velvety base from overall average or primary color.
    const QColor avgColor = totalPixels > 0
        ? QColor(int(avgR / totalPixels), int(avgG / totalPixels), int(avgB / totalPixels))
        : QColor(24, 28, 46);

    if (picked.empty()) {
        // Monochrome / grayscale cover: craft a refined warm-slate / misty-blue moody palette.
        const QColor seed = clampAmbientColor(avgColor, 0.24, 0.42, 0.42, 0.56);
        m_base = clampAmbientColor(avgColor, 0.14, 0.30, 0.07, 0.12);
        m_colors[0] = seed;
        m_colors[1] = shiftHueColor(seed, 34.0, 0.45, 0.50);
        m_colors[2] = shiftHueColor(seed, -36.0, 0.42, 0.46);
        m_colors[3] = shiftHueColor(seed, 165.0, 0.36, 0.56);
        m_colors[4] = shiftHueColor(seed, -80.0, 0.38, 0.52);
    } else {
        const QColor primary = picked[0].color;
        m_base = clampAmbientColor(primary, 0.26, 0.52, 0.07, 0.13);

        // Harmoniously synthesize remaining slots if the cover is monochromatic/two-tone
        // so the flowing light always has rich multi-layer depth.
        const double fallbackShifts[5] = {0.0, 42.0, -48.0, 145.0, -110.0};
        const double lightTargets[5] = {0.54, 0.56, 0.48, 0.62, 0.52};
        for (int i = 0; i < 5; ++i) {
            if (i < int(picked.size())) {
                m_colors[i] = clampAmbientColor(picked[i].color, 0.46, 0.88, 0.40, 0.64);
            } else {
                const QColor anchor = picked[i % picked.size()].color;
                m_colors[i] = shiftHueColor(anchor, fallbackShifts[i], 0.64, lightTargets[i]);
            }
        }
    }

    m_ready = true;
    emit paletteChanged();
}
