#pragma once

#include <QColor>
#include <QImage>
#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QUrl>
#include <QtQml/qqmlregistration.h>

class QNetworkReply;

// Extracts a vibrant, well-separated 5-color ambient palette + deep base tone
// from an album cover URL so the full-screen player's fluid backdrop reflects
// each track's artwork while keeping white lyrics effortless to read.
class CoverPalette : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QUrl source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(QColor base READ base NOTIFY paletteChanged)
    Q_PROPERTY(QColor color1 READ color1 NOTIFY paletteChanged)
    Q_PROPERTY(QColor color2 READ color2 NOTIFY paletteChanged)
    Q_PROPERTY(QColor color3 READ color3 NOTIFY paletteChanged)
    Q_PROPERTY(QColor color4 READ color4 NOTIFY paletteChanged)
    Q_PROPERTY(QColor color5 READ color5 NOTIFY paletteChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY paletteChanged)

public:
    explicit CoverPalette(QObject *parent = nullptr);
    ~CoverPalette() override;

    QUrl source() const { return m_source; }
    void setSource(const QUrl &source);

    QColor base() const { return m_base; }
    QColor color1() const { return m_colors[0]; }
    QColor color2() const { return m_colors[1]; }
    QColor color3() const { return m_colors[2]; }
    QColor color4() const { return m_colors[3]; }
    QColor color5() const { return m_colors[4]; }
    bool ready() const { return m_ready; }

signals:
    void sourceChanged();
    void paletteChanged();

private:
    void resetToDefault();
    void extractFromImage(const QImage &image);
    static QUrl thumbnailUrl(const QUrl &url);

    QUrl m_source;
    QColor m_base;
    QColor m_colors[5];
    bool m_ready = false;
    QNetworkAccessManager *m_network = nullptr;
    QPointer<QNetworkReply> m_reply;
};
