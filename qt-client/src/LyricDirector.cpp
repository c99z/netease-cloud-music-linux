#include "LyricDirector.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSettings>
#include <QStandardPaths>
#include <QUrl>

#include <algorithm>

namespace {
constexpr const char *kDefaultBaseUrl = "https://chatapi.xiaoyu.ai/v1";
constexpr const char *kDefaultDirectorModel = "gemini-3.1-flash-lite";
constexpr const char *kDefaultImageModel = "gemini-3.1-flash-lite-image";
constexpr int kConfigSchemaVersion = 2;

QString normalizedBaseUrl(const QString &raw)
{
    QString url = raw.trimmed();
    while (url.endsWith(u'/'))
        url.chop(1);
    return url;
}

QString formatTimestamp(qint64 ms)
{
    const qint64 totalSec = qMax<qint64>(0, ms / 1000);
    return QStringLiteral("%1:%2")
        .arg(totalSec / 60, 2, 10, QLatin1Char('0'))
        .arg(totalSec % 60, 2, 10, QLatin1Char('0'));
}
} // namespace

LyricDirector::LyricDirector(QObject *parent)
    : QObject(parent)
{
    QSettings settings;
    settings.beginGroup(QStringLiteral("lyricDirector"));
    const int savedVersion = settings.value(QStringLiteral("schemaVersion"), 1).toInt();

    m_enabled = settings.value(QStringLiteral("enabled"), true).toBool();
    m_aiImagesEnabled = settings.value(QStringLiteral("aiImagesEnabled"), true).toBool();

    const QString envBase = qEnvironmentVariable("OPENAI_API_BASE_URL");
    const QString fallbackBase = envBase.isEmpty() ? QString::fromLatin1(kDefaultBaseUrl) : envBase;
    m_baseUrl = normalizedBaseUrl(settings.value(QStringLiteral("baseUrl"), fallbackBase).toString());
    m_customApiKey = settings.value(QStringLiteral("apiKey")).toString().trimmed();

    if (savedVersion < kConfigSchemaVersion) {
        // Smoothly migrate v1 defaults to the benchmarked fast Gemini 3.1 Flash Lite pipeline
        m_directorModel = QString::fromLatin1(kDefaultDirectorModel);
        m_imageModel = QString::fromLatin1(kDefaultImageModel);
        settings.setValue(QStringLiteral("directorModel"), m_directorModel);
        settings.setValue(QStringLiteral("imageModel"), m_imageModel);
        settings.setValue(QStringLiteral("schemaVersion"), kConfigSchemaVersion);
    } else {
        m_directorModel = settings.value(QStringLiteral("directorModel"),
                                         QString::fromLatin1(kDefaultDirectorModel)).toString().trimmed();
        m_imageModel = settings.value(QStringLiteral("imageModel"),
                                      QString::fromLatin1(kDefaultImageModel)).toString().trimmed();
    }
    settings.endGroup();

    if (m_baseUrl.isEmpty())
        m_baseUrl = normalizedBaseUrl(fallbackBase);
    if (m_directorModel.isEmpty())
        m_directorModel = QString::fromLatin1(kDefaultDirectorModel);
    if (m_imageModel.isEmpty())
        m_imageModel = QString::fromLatin1(kDefaultImageModel);
}

LyricDirector::~LyricDirector()
{
    abortInflight();
}

QString LyricDirector::effectiveApiKey() const
{
    if (!m_customApiKey.isEmpty())
        return m_customApiKey;
    const QString envOpenAi = qEnvironmentVariable("OPENAI_API_KEY").trimmed();
    if (!envOpenAi.isEmpty())
        return envOpenAi;
    return qEnvironmentVariable("XIAOYUAI_API_KEY").trimmed();
}

bool LyricDirector::isGeminiImageModel(const QString &model)
{
    return model.startsWith(QStringLiteral("gemini-"), Qt::CaseInsensitive);
}

QString LyricDirector::fallbackImageModelFor(const QString &primary)
{
    if (primary.compare(QStringLiteral("gemini-3.1-flash-lite-image"), Qt::CaseInsensitive) == 0)
        return QStringLiteral("gpt-image-2.5-flare");
    if (primary.startsWith(QStringLiteral("gemini-"), Qt::CaseInsensitive))
        return QStringLiteral("gpt-image-2");
    return QStringLiteral("gemini-3.1-flash-lite-image");
}

void LyricDirector::setEnabled(bool on)
{
    if (m_enabled == on)
        return;
    m_enabled = on;
    QSettings settings;
    settings.setValue(QStringLiteral("lyricDirector/enabled"), m_enabled);
    emit configChanged();

    if (!m_enabled) {
        abortInflight();
        setStatus(QStringLiteral("idle"), QStringLiteral("AI 导演已关闭"));
    } else if (!m_currentSongId.isEmpty() && !m_currentLyrics.isEmpty()) {
        directTrack(m_currentTrack, m_currentLyrics, m_currentPosMs, false);
    }
}

void LyricDirector::setAiImagesEnabled(bool on)
{
    if (m_aiImagesEnabled == on)
        return;
    m_aiImagesEnabled = on;
    QSettings settings;
    settings.setValue(QStringLiteral("lyricDirector/aiImagesEnabled"), m_aiImagesEnabled);
    emit configChanged();

    if (!m_aiImagesEnabled) {
        abortImageReplies();
        m_pendingImages.clear();
        if (m_status == QStringLiteral("generating"))
            setStatus(QStringLiteral("ready"), QStringLiteral("AI 分镜就绪 · %1").arg(m_genre));
    } else if (m_enabled && !m_plan.isEmpty() && !m_currentSongId.isEmpty()) {
        startImageGeneration(m_currentSongId, m_revision);
    }
}

void LyricDirector::setBaseUrl(const QString &url)
{
    const QString clean = normalizedBaseUrl(url);
    if (clean.isEmpty() || clean == m_baseUrl)
        return;
    m_baseUrl = clean;
    QSettings settings;
    settings.setValue(QStringLiteral("lyricDirector/baseUrl"), m_baseUrl);
    emit configChanged();
}

void LyricDirector::setDirectorModel(const QString &model)
{
    const QString clean = model.trimmed();
    if (clean.isEmpty() || clean == m_directorModel)
        return;
    m_directorModel = clean;
    QSettings settings;
    settings.setValue(QStringLiteral("lyricDirector/directorModel"), m_directorModel);
    emit configChanged();
}

void LyricDirector::setImageModel(const QString &model)
{
    const QString clean = model.trimmed();
    if (clean.isEmpty() || clean == m_imageModel)
        return;
    m_imageModel = clean;
    QSettings settings;
    settings.setValue(QStringLiteral("lyricDirector/imageModel"), m_imageModel);
    emit configChanged();
}

void LyricDirector::setCustomApiKey(const QString &key)
{
    m_customApiKey = key.trimmed();
    QSettings settings;
    settings.setValue(QStringLiteral("lyricDirector/apiKey"), m_customApiKey);
    emit configChanged();
}

QString LyricDirector::cacheDir() const
{
    const QString base = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    const QString dirPath = base + QStringLiteral("/director");
    QDir().mkpath(dirPath);
    return dirPath;
}

QString LyricDirector::planCachePath(const QString &songId) const
{
    QString safeId = songId;
    safeId.replace(u'/', u'_');
    return cacheDir() + QStringLiteral("/plan_v2_%1.json").arg(safeId);
}

QString LyricDirector::sceneImagePath(const QString &songId, int sceneIndex) const
{
    QString safeId = songId;
    safeId.replace(u'/', u'_');
    return cacheDir() + QStringLiteral("/scene_v2_%1_%2.png").arg(safeId).arg(sceneIndex);
}

void LyricDirector::setStatus(const QString &status, const QString &text)
{
    if (m_status == status && m_statusText == text)
        return;
    m_status = status;
    m_statusText = text;
    emit stateChanged();
}

void LyricDirector::abortImageReplies()
{
    const auto replies = m_activeImageReplies;
    m_activeImageReplies.clear();
    for (QNetworkReply *r : replies) {
        if (r) {
            r->abort();
            r->deleteLater();
        }
    }
}

void LyricDirector::abortInflight()
{
    if (m_directorReply) {
        m_directorReply->abort();
        m_directorReply->deleteLater();
    }
    abortImageReplies();
    m_pendingImages.clear();
}

void LyricDirector::clearTrack()
{
    ++m_revision;
    abortInflight();
    m_currentSongId.clear();
    m_currentTrack.clear();
    m_currentLyrics.clear();
    m_currentPosMs = 0;
    m_plan.clear();
    m_genre.clear();
    m_moodSummary.clear();
    m_sceneImages.clear();
    m_sceneImagesReady = 0;
    m_sceneImagesTotal = 0;
    emit planChanged();
    emit sceneImagesChanged();
    setStatus(QStringLiteral("idle"), QStringLiteral("待命"));
}

void LyricDirector::regenerate()
{
    if (m_currentSongId.isEmpty() || m_currentLyrics.isEmpty())
        return;
    QFile::remove(planCachePath(m_currentSongId));
    for (int i = 0; i < 8; ++i)
        QFile::remove(sceneImagePath(m_currentSongId, i));
    directTrack(m_currentTrack, m_currentLyrics, m_currentPosMs, true);
}

void LyricDirector::directTrack(const QVariantMap &track, const QVariantList &lyrics,
                                qint64 currentPosMs, bool forceRegenerate)
{
    const QString songId = track.value(QStringLiteral("id")).toString();
    if (songId.isEmpty()) {
        clearTrack();
        return;
    }

    m_currentPosMs = qMax<qint64>(0, currentPosMs);

    if (!forceRegenerate && songId == m_currentSongId && !m_plan.isEmpty())
        return;

    ++m_revision;
    const int revision = m_revision;
    abortInflight();

    m_currentSongId = songId;
    m_currentTrack = track;
    m_currentLyrics = lyrics;
    m_plan.clear();
    m_genre.clear();
    m_moodSummary.clear();
    m_sceneImages.clear();
    m_sceneImagesReady = 0;
    m_sceneImagesTotal = 0;
    emit planChanged();
    emit sceneImagesChanged();

    if (!m_enabled) {
        setStatus(QStringLiteral("idle"), QStringLiteral("AI 导演已关闭"));
        return;
    }

    if (!forceRegenerate) {
        QFile cached(planCachePath(songId));
        if (cached.exists() && cached.open(QIODevice::ReadOnly)) {
            const auto doc = QJsonDocument::fromJson(cached.readAll());
            if (doc.isObject() && !doc.object().value(QStringLiteral("sections")).toArray().isEmpty()) {
                applyPlanJson(doc.object(), songId, true);
                return;
            }
        }
    }

    const QString apiKey = effectiveApiKey();
    if (apiKey.isEmpty()) {
        setStatus(QStringLiteral("error"), QStringLiteral("未配置 API Key（使用本地智能模式）"));
        return;
    }

    QStringList lyricLines;
    const int totalLines = lyrics.size();
    const int step = totalLines > 100 ? 2 : 1;
    qint64 maxTimeMs = 0;
    for (int i = 0; i < totalLines; i += step) {
        const auto m = lyrics.at(i).toMap();
        const qint64 t = m.value(QStringLiteral("time")).toLongLong();
        const QString txt = m.value(QStringLiteral("text")).toString().trimmed();
        if (txt.isEmpty())
            continue;
        if (t > maxTimeMs)
            maxTimeMs = t;
        lyricLines.append(QStringLiteral("#%1 [%2] %3")
                              .arg(i)
                              .arg(t >= 0 ? formatTimestamp(t) : QStringLiteral("--:--"))
                              .arg(txt));
    }

    const qint64 trackDurMs = qMax<qint64>(maxTimeMs + 15000, track.value(QStringLiteral("duration")).toLongLong());
    const int targetSections = trackDurMs >= 250000 ? 6 : 5;
    const QString title = track.value(QStringLiteral("title")).toString();
    const QString artist = track.value(QStringLiteral("artist")).toString();
    const QString album = track.value(QStringLiteral("album")).toString();

    const QString systemPrompt = QStringLiteral(
        "你是顶级音乐 MV 视觉导演。根据歌曲信息与带行号/时间戳的歌词，输出严格合法的纯 JSON（不要 markdown 代码块，不要任何多余文字）。\n"
        "可用 backdrop: liquid, aurora, caustic, bokeh, wave, nebula。\n"
        "可用 weather: none, snow, rain, petals, embers, ink, cyber。\n"
        "可用 effect: karaokePop, scatter, pulseFlash, wave, kineticSplit, typewriter, vertical(仅中文短句), mist, inkBloom, glitchSlice, echoTrail。\n"
        "可用 font: sans, serif, kai, mono。可用 colorMood: album, warmGold, coolIce, sakura, neonCyber, inkMono, emberRed。\n"
        "JSON 结构：\n"
        "{\n"
        "  \"genre\": \"中文曲风标签，如 古风/抒情流行/赛博电音/摇滚/民谣/R&B/说唱/ACG\",\n"
        "  \"moodSummary\": \"15字以内中文视觉基调\",\n"
        "  \"sections\": [\n"
        "    {\n"
        "      \"startMs\": 0, \"endMs\": 42000, \"label\": \"中文幕名如 冬雪初融\",\n"
        "      \"backdrop\": \"bokeh\", \"weather\": \"snow\", \"effect\": \"mist\",\n"
        "      \"font\": \"serif\", \"colorMood\": \"coolIce\",\n"
        "      \"imagePrompt\": \"16:9 widescreen cinematic painterly film still directly depicting the concrete imagery of THIS section's lyrics (specific scenery, weather, light, seasons, objects—e.g. snowy cherry blossom branch melting under golden dawn, rainy neon window reflection, moonlit tide on beach, misty mountain pavilion, glowing sunset highway). Rich luminous colors, crisp atmospheric depth, balanced exposure (NOT pitch black or overly blurry), no text, no letters, no watermark\"\n"
        "    }\n"
        "  ],\n"
        "  \"cues\": [\n"
        "    {\"lineIndex\": 5, \"effect\": \"pulseFlash\", \"weather\": \"petals\", \"highlight\": \"歌词中2-4字核心词(必须精确是该句原文子串)\", \"accentColor\": \"#ffd166\"}\n"
        "  ]\n"
        "}\n"
        "关键规则：\n"
        "1) sections 严格划分 %1 幕（每幕约 30~45 秒，无缝覆盖 0 到总时长），每一幕的 imagePrompt 必须紧扣该时间段歌词里的具体景物与意象变化，画面要有明显的场景推进感、色彩丰富通透；\n"
        "2) cues 挑出 10~18 句高光歌词安排多样特效和精确 highlight 子串；\n"
        "3) genre、moodSummary、sections[].label 一律用简体中文。"
    ).arg(targetSections);

    const QString userPrompt = QStringLiteral(
        "歌名：%1\n歌手：%2\n专辑：%3\n总时长：%4 ms\n歌词：\n%5"
    ).arg(title, artist, album, QString::number(trackDurMs),
          lyricLines.isEmpty() ? QStringLiteral("(纯音乐，请按歌名与曲风设计 4 个氛围递进的风景画卷段落)") : lyricLines.join(u'\n'));

    QJsonArray messages;
    messages.append(QJsonObject{{QStringLiteral("role"), QStringLiteral("system")},
                                {QStringLiteral("content"), systemPrompt}});
    messages.append(QJsonObject{{QStringLiteral("role"), QStringLiteral("user")},
                                {QStringLiteral("content"), userPrompt}});

    QJsonObject payload;
    payload.insert(QStringLiteral("model"), m_directorModel);
    payload.insert(QStringLiteral("messages"), messages);
    payload.insert(QStringLiteral("max_tokens"), 2800);
    if (m_directorModel.startsWith(QStringLiteral("gpt-")) || m_directorModel.contains(QStringLiteral("codex"))) {
        payload.insert(QStringLiteral("reasoning_effort"), QStringLiteral("low"));
    } else {
        payload.insert(QStringLiteral("temperature"), 0.72);
    }

    QNetworkRequest req(QUrl(m_baseUrl + QStringLiteral("/chat/completions")));
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    req.setRawHeader("Authorization", QByteArray("Bearer ") + apiKey.toUtf8());
    req.setTransferTimeout(65000);

    setStatus(QStringLiteral("directing"), QStringLiteral("AI 导演编排分镜中…"));

    QNetworkReply *reply = m_network.post(req, QJsonDocument(payload).toJson(QJsonDocument::Compact));
    m_directorReply = reply;
    connect(reply, &QNetworkReply::finished, this, [this, reply, songId, revision]() {
        reply->deleteLater();
        if (revision != m_revision)
            return;

        const QByteArray raw = reply->readAll();
        if (reply->error() != QNetworkReply::NoError) {
            setStatus(QStringLiteral("error"), QStringLiteral("AI 分镜失败（已回退本地模式）"));
            return;
        }

        const auto respDoc = QJsonDocument::fromJson(raw);
        const QJsonArray choices = respDoc.object().value(QStringLiteral("choices")).toArray();
        if (choices.isEmpty()) {
            setStatus(QStringLiteral("error"), QStringLiteral("AI 返回空内容"));
            return;
        }

        const QString content = choices.at(0).toObject()
            .value(QStringLiteral("message")).toObject()
            .value(QStringLiteral("content")).toString();

        const QJsonObject planObj = extractJsonObject(content);
        if (planObj.isEmpty() || planObj.value(QStringLiteral("sections")).toArray().isEmpty()) {
            setStatus(QStringLiteral("error"), QStringLiteral("AI 分镜解析失败（已回退本地模式）"));
            return;
        }

        QFile out(planCachePath(songId));
        if (out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            out.write(QJsonDocument(planObj).toJson(QJsonDocument::Indented));
        }

        applyPlanJson(planObj, songId, false);
    });
}

QJsonObject LyricDirector::extractJsonObject(const QString &rawText)
{
    QString trimmed = rawText.trimmed();
    if (trimmed.startsWith(QStringLiteral("```"))) {
        const int nl = trimmed.indexOf(u'\n');
        if (nl >= 0)
            trimmed = trimmed.mid(nl + 1);
        const int endFence = trimmed.lastIndexOf(QStringLiteral("```"));
        if (endFence >= 0)
            trimmed = trimmed.left(endFence).trimmed();
    }
    const int firstBrace = trimmed.indexOf(u'{');
    const int lastBrace = trimmed.lastIndexOf(u'}');
    if (firstBrace >= 0 && lastBrace > firstBrace)
        trimmed = trimmed.mid(firstBrace, lastBrace - firstBrace + 1);

    const auto doc = QJsonDocument::fromJson(trimmed.toUtf8());
    return doc.isObject() ? doc.object() : QJsonObject{};
}

QByteArray LyricDirector::extractGeminiChatImageBytes(const QJsonObject &respObj)
{
    const QJsonArray choices = respObj.value(QStringLiteral("choices")).toArray();
    if (choices.isEmpty())
        return {};
    const QJsonObject msg = choices.at(0).toObject().value(QStringLiteral("message")).toObject();

    // 1) Gemini on xiaoyuapi: message.multi_mod_content[].inline_data.data
    const QJsonArray mmc = msg.value(QStringLiteral("multi_mod_content")).toArray();
    for (const auto &entry : mmc) {
        const QJsonObject obj = entry.toObject();
        const QJsonObject inlineData = obj.value(QStringLiteral("inline_data")).toObject();
        const QString b64 = inlineData.value(QStringLiteral("data")).toString();
        if (b64.size() > 1000)
            return QByteArray::fromBase64(b64.toLatin1());
        const QJsonObject camelInline = obj.value(QStringLiteral("inlineData")).toObject();
        const QString b64Camel = camelInline.value(QStringLiteral("data")).toString();
        if (b64Camel.size() > 1000)
            return QByteArray::fromBase64(b64Camel.toLatin1());
    }

    // 2) OpenRouter / OpenAI-style message.images[].image_url.url
    const QJsonArray imgs = msg.value(QStringLiteral("images")).toArray();
    for (const auto &entry : imgs) {
        const QString url = entry.toObject().value(QStringLiteral("image_url")).toObject()
            .value(QStringLiteral("url")).toString();
        const int pos = url.indexOf(QStringLiteral("base64,"));
        if (pos >= 0)
            return QByteArray::fromBase64(url.mid(pos + 7).toLatin1());
    }

    // 3) Inline data URI inside markdown content string
    const QString content = msg.value(QStringLiteral("content")).toString();
    if (content.contains(QStringLiteral("base64,"))) {
        static const QRegularExpression re(QStringLiteral(R"(data:image/[^;]+;base64,([A-Za-z0-9+/=]+))"));
        const auto m = re.match(content);
        if (m.hasMatch())
            return QByteArray::fromBase64(m.captured(1).toLatin1());
    }
    return {};
}

void LyricDirector::applyPlanJson(const QJsonObject &obj, const QString &songId, bool fromCache)
{
    m_plan = obj.toVariantMap();
    m_genre = obj.value(QStringLiteral("genre")).toString(QStringLiteral("流行"));
    m_moodSummary = obj.value(QStringLiteral("moodSummary")).toString();
    emit planChanged();

    if (m_aiImagesEnabled) {
        startImageGeneration(songId, m_revision);
    } else {
        setStatus(QStringLiteral("ready"),
                  QStringLiteral("%1 · %2").arg(fromCache ? QStringLiteral("AI 分镜(缓存)") : QStringLiteral("AI 分镜就绪"), m_genre));
    }
}

void LyricDirector::startImageGeneration(const QString &songId, int revision)
{
    if (revision != m_revision || !m_enabled || !m_aiImagesEnabled)
        return;

    const QVariantList sections = m_plan.value(QStringLiteral("sections")).toList();
    abortImageReplies();
    m_pendingImages.clear();
    m_sceneImages.clear();
    m_sceneImagesReady = 0;

    const int maxScenes = qMin(6, int(sections.size()));
    m_sceneImagesTotal = maxScenes;

    // Determine which section is playing right now so we paint it FIRST!
    int activeSec = 0;
    for (int i = 0; i < maxScenes; ++i) {
        const auto sec = sections.at(i).toMap();
        const qint64 st = sec.value(QStringLiteral("startMs")).toLongLong();
        const qint64 ed = sec.value(QStringLiteral("endMs")).toLongLong();
        if (m_currentPosMs >= st && (ed <= 0 || m_currentPosMs < ed)) {
            activeSec = i;
            break;
        }
        if (m_currentPosMs >= st)
            activeSec = i;
    }

    // Order jobs: active section -> next upcoming sections -> earlier sections
    QList<int> order;
    for (int i = activeSec; i < maxScenes; ++i)
        order.append(i);
    for (int i = 0; i < activeSec; ++i)
        order.append(i);

    for (int i : order) {
        const QString imgPath = sceneImagePath(songId, i);
        if (QFileInfo::exists(imgPath) && QFileInfo(imgPath).size() > 1024) {
            m_sceneImages.insert(QString::number(i), QUrl::fromLocalFile(imgPath).toString());
            ++m_sceneImagesReady;
        } else {
            const auto sec = sections.at(i).toMap();
            QString prompt = sec.value(QStringLiteral("imagePrompt")).toString().trimmed();
            if (prompt.isEmpty()) {
                prompt = QStringLiteral("16:9 widescreen cinematic painterly film still for %1 %2, rich luminous atmospheric lighting, crisp scenery, no text, no letters")
                             .arg(m_genre, sec.value(QStringLiteral("label")).toString());
            } else if (!prompt.contains(QStringLiteral("16:9"))) {
                prompt.prepend(QStringLiteral("16:9 widescreen cinematic illustration, "));
            }
            m_pendingImages.append(PendingImage{i, prompt, false});
        }
    }
    emit sceneImagesChanged();

    if (m_pendingImages.isEmpty()) {
        setStatus(QStringLiteral("ready"),
                  QStringLiteral("AI 导演就绪 · %1 · %2 幕画卷").arg(m_genre).arg(m_sceneImagesReady));
        return;
    }

    if (effectiveApiKey().isEmpty()) {
        setStatus(QStringLiteral("ready"), QStringLiteral("AI 分镜就绪 · %1").arg(m_genre));
        return;
    }

    pumpImageQueue(songId, revision);
}

void LyricDirector::updateGeneratingStatus()
{
    if (m_pendingImages.isEmpty() && m_activeImageReplies.isEmpty()) {
        setStatus(QStringLiteral("ready"),
                  QStringLiteral("AI 导演就绪 · %1 · %2/%3 幕画卷")
                      .arg(m_genre)
                      .arg(m_sceneImagesReady)
                      .arg(m_sceneImagesTotal));
    } else {
        setStatus(QStringLiteral("generating"),
                  QStringLiteral("AI 绘制画卷 %1/%2 · %3")
                      .arg(m_sceneImagesReady)
                      .arg(m_sceneImagesTotal)
                      .arg(m_genre));
    }
}

void LyricDirector::pumpImageQueue(const QString &songId, int revision)
{
    if (revision != m_revision || !m_enabled || !m_aiImagesEnabled)
        return;

    while (m_activeImageReplies.size() < kMaxConcurrentImages && !m_pendingImages.isEmpty()) {
        const PendingImage job = m_pendingImages.takeFirst();
        dispatchSceneJob(job, m_imageModel, songId, revision);
    }
    updateGeneratingStatus();
}

void LyricDirector::dispatchSceneJob(const PendingImage &job, const QString &model,
                                     const QString &songId, int revision)
{
    const bool useGeminiChat = isGeminiImageModel(model);
    QJsonObject payload;
    QUrl endpoint;

    if (useGeminiChat) {
        endpoint = QUrl(m_baseUrl + QStringLiteral("/chat/completions"));
        QJsonArray msgs;
        msgs.append(QJsonObject{
            {QStringLiteral("role"), QStringLiteral("user")},
            {QStringLiteral("content"), QStringLiteral("Generate a 16:9 widescreen image: ") + job.prompt}
        });
        payload.insert(QStringLiteral("model"), model);
        payload.insert(QStringLiteral("messages"), msgs);
    } else {
        endpoint = QUrl(m_baseUrl + QStringLiteral("/images/generations"));
        payload.insert(QStringLiteral("model"), model);
        payload.insert(QStringLiteral("prompt"), job.prompt);
        payload.insert(QStringLiteral("size"), QStringLiteral("1536x1024"));
        payload.insert(QStringLiteral("n"), 1);
    }

    QNetworkRequest req(endpoint);
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    req.setRawHeader("Authorization", QByteArray("Bearer ") + effectiveApiKey().toUtf8());
    req.setTransferTimeout(65000);

    QNetworkReply *reply = m_network.post(req, QJsonDocument(payload).toJson(QJsonDocument::Compact));
    m_activeImageReplies.insert(reply);

    connect(reply, &QNetworkReply::finished, this, [this, reply, job, useGeminiChat, songId, revision]() {
        m_activeImageReplies.remove(reply);
        reply->deleteLater();
        if (revision != m_revision)
            return;

        const QByteArray raw = reply->readAll();
        if (reply->error() == QNetworkReply::NoError) {
            const auto doc = QJsonDocument::fromJson(raw);
            if (useGeminiChat) {
                const QByteArray imgBytes = extractGeminiChatImageBytes(doc.object());
                if (saveAndPublishSceneImage(imgBytes, songId, job.sectionIndex, revision)) {
                    pumpImageQueue(songId, revision);
                    return;
                }
            } else {
                const QJsonArray data = doc.object().value(QStringLiteral("data")).toArray();
                if (!data.isEmpty()) {
                    const QJsonObject item = data.at(0).toObject();
                    const QString b64 = item.value(QStringLiteral("b64_json")).toString();
                    const QString urlStr = item.value(QStringLiteral("url")).toString();
                    if (!b64.isEmpty() && saveAndPublishSceneImage(QByteArray::fromBase64(b64.toLatin1()),
                                                                   songId, job.sectionIndex, revision)) {
                        pumpImageQueue(songId, revision);
                        return;
                    }
                    if (!urlStr.isEmpty()) {
                        downloadImageFromUrl(QUrl(urlStr), job, songId, revision);
                        return;
                    }
                }
            }
        }

        handleSceneFailure(job, songId, revision);
    });
}

void LyricDirector::handleSceneFailure(PendingImage job, const QString &songId, int revision)
{
    if (revision != m_revision || !m_enabled || !m_aiImagesEnabled)
        return;

    if (!job.triedFallback) {
        job.triedFallback = true;
        dispatchSceneJob(job, fallbackImageModelFor(m_imageModel), songId, revision);
        updateGeneratingStatus();
        return;
    }

    pumpImageQueue(songId, revision);
}

void LyricDirector::downloadImageFromUrl(const QUrl &url, const PendingImage &job,
                                         const QString &songId, int revision)
{
    QNetworkRequest req(url);
    req.setTransferTimeout(45000);
    QNetworkReply *reply = m_network.get(req);
    m_activeImageReplies.insert(reply);

    connect(reply, &QNetworkReply::finished, this, [this, reply, job, songId, revision]() {
        m_activeImageReplies.remove(reply);
        reply->deleteLater();
        if (revision != m_revision)
            return;
        if (reply->error() == QNetworkReply::NoError
            && saveAndPublishSceneImage(reply->readAll(), songId, job.sectionIndex, revision)) {
            pumpImageQueue(songId, revision);
            return;
        }
        handleSceneFailure(job, songId, revision);
    });
}

bool LyricDirector::saveAndPublishSceneImage(const QByteArray &bytes, const QString &songId,
                                             int sceneIdx, int revision)
{
    if (revision != m_revision || bytes.size() < 512)
        return false;

    QImage img;
    if (!img.loadFromData(bytes))
        return false;
    if (img.width() > 1600)
        img = img.scaledToWidth(1600, Qt::SmoothTransformation);

    const QString path = sceneImagePath(songId, sceneIdx);
    if (!img.save(path, "PNG"))
        return false;

    m_sceneImages.insert(QString::number(sceneIdx), QUrl::fromLocalFile(path).toString());
    m_sceneImagesReady = m_sceneImages.size();
    emit sceneImagesChanged();
    return true;
}
