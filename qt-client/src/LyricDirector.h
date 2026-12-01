#pragma once

#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QSet>
#include <QString>
#include <QUrl>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QNetworkReply;

// AI Choreography & Scene Director Agent:
// 1) Generates a 5-6 section structured JSON MV storyboard per song (defaulting to
//    fast `gemini-3.1-flash-lite` ~3s on xiaoyuapi, customizable to any OpenAI/Codex model).
// 2) Concurrently generates 16:9 widescreen lyric-faithful cinematic paintings for each
//    section (2 parallel workers, prioritizing the active playback section). Supports both
//    Gemini chat/completions (`multi_mod_content[].inline_data.data`) and OpenAI
//    `/images/generations` (`b64_json` / `url`), with automatic fallback between models.
// 3) Persists storyboard JSON and generated images on disk per songId for 0ms replay.
class LyricDirector final : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Supplied by Library")

    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY configChanged)
    Q_PROPERTY(bool aiImagesEnabled READ aiImagesEnabled WRITE setAiImagesEnabled NOTIFY configChanged)
    Q_PROPERTY(QString baseUrl READ baseUrl WRITE setBaseUrl NOTIFY configChanged)
    Q_PROPERTY(QString directorModel READ directorModel WRITE setDirectorModel NOTIFY configChanged)
    Q_PROPERTY(QString imageModel READ imageModel WRITE setImageModel NOTIFY configChanged)
    Q_PROPERTY(bool hasApiKey READ hasApiKey NOTIFY configChanged)

    Q_PROPERTY(QString status READ status NOTIFY stateChanged)           // "idle" | "directing" | "generating" | "ready" | "error"
    Q_PROPERTY(QString statusText READ statusText NOTIFY stateChanged)
    Q_PROPERTY(QString genre READ genre NOTIFY planChanged)
    Q_PROPERTY(QString moodSummary READ moodSummary NOTIFY planChanged)
    Q_PROPERTY(QVariantMap plan READ plan NOTIFY planChanged)
    Q_PROPERTY(QVariantMap sceneImages READ sceneImages NOTIFY sceneImagesChanged)
    Q_PROPERTY(int sceneImagesReady READ sceneImagesReady NOTIFY sceneImagesChanged)
    Q_PROPERTY(int sceneImagesTotal READ sceneImagesTotal NOTIFY sceneImagesChanged)

public:
    explicit LyricDirector(QObject *parent = nullptr);
    ~LyricDirector() override;

    bool enabled() const { return m_enabled; }
    void setEnabled(bool on);

    bool aiImagesEnabled() const { return m_aiImagesEnabled; }
    void setAiImagesEnabled(bool on);

    QString baseUrl() const { return m_baseUrl; }
    void setBaseUrl(const QString &url);

    QString directorModel() const { return m_directorModel; }
    void setDirectorModel(const QString &model);

    QString imageModel() const { return m_imageModel; }
    void setImageModel(const QString &model);

    bool hasApiKey() const { return !effectiveApiKey().isEmpty(); }
    Q_INVOKABLE void setCustomApiKey(const QString &key);

    QString status() const { return m_status; }
    QString statusText() const { return m_statusText; }
    QString genre() const { return m_genre; }
    QString moodSummary() const { return m_moodSummary; }
    QVariantMap plan() const { return m_plan; }
    QVariantMap sceneImages() const { return m_sceneImages; }
    int sceneImagesReady() const { return m_sceneImagesReady; }
    int sceneImagesTotal() const { return m_sceneImagesTotal; }

    void directTrack(const QVariantMap &track, const QVariantList &lyrics,
                     qint64 currentPosMs = 0, bool forceRegenerate = false);
    void clearTrack();

    Q_INVOKABLE void regenerate();

signals:
    void configChanged();
    void stateChanged();
    void planChanged();
    void sceneImagesChanged();

private:
    struct PendingImage {
        int sectionIndex = 0;
        QString prompt;
        bool triedFallback = false;
    };

    QString effectiveApiKey() const;
    QString cacheDir() const;
    QString planCachePath(const QString &songId) const;
    QString sceneImagePath(const QString &songId, int sceneIndex) const;
    static bool isGeminiImageModel(const QString &model);
    static QString fallbackImageModelFor(const QString &primary);

    void setStatus(const QString &status, const QString &text);
    void abortInflight();
    void abortImageReplies();
    void applyPlanJson(const QJsonObject &obj, const QString &songId, bool fromCache);
    void startImageGeneration(const QString &songId, int revision);
    void pumpImageQueue(const QString &songId, int revision);
    void dispatchSceneJob(const PendingImage &job, const QString &model,
                          const QString &songId, int revision);
    void handleSceneFailure(PendingImage job, const QString &songId, int revision);
    void downloadImageFromUrl(const QUrl &url, const PendingImage &job,
                              const QString &songId, int revision);
    bool saveAndPublishSceneImage(const QByteArray &bytes, const QString &songId,
                                  int sceneIdx, int revision);
    void updateGeneratingStatus();

    static QJsonObject extractJsonObject(const QString &rawText);
    static QByteArray extractGeminiChatImageBytes(const QJsonObject &respObj);

    static constexpr int kMaxConcurrentImages = 2;

    QNetworkAccessManager m_network;
    QPointer<QNetworkReply> m_directorReply;
    QSet<QNetworkReply *> m_activeImageReplies;

    bool m_enabled = true;
    bool m_aiImagesEnabled = true;
    QString m_baseUrl;
    QString m_customApiKey;
    QString m_directorModel;
    QString m_imageModel;

    QString m_currentSongId;
    QVariantMap m_currentTrack;
    QVariantList m_currentLyrics;
    qint64 m_currentPosMs = 0;
    int m_revision = 0;

    QString m_status = QStringLiteral("idle");
    QString m_statusText = QStringLiteral("待命");
    QString m_genre;
    QString m_moodSummary;
    QVariantMap m_plan;
    QVariantMap m_sceneImages;
    int m_sceneImagesReady = 0;
    int m_sceneImagesTotal = 0;

    QList<PendingImage> m_pendingImages;
};
