#include <QtQuick/QQuickItem>
#include <QtQml/QQmlExtensionPlugin>
#include <QtQml/QQmlEngine>
#include <QtQuick/QQuickWindow>
#include <QGuiApplication>
#include <QTimer>
#include <QElapsedTimer>
#include <QSet>
#include <jemalloc/jemalloc.h>

class Probe : public QObject {
    Q_OBJECT
    QTimer beat;
    QElapsedTimer clock;
    qint64 last = 0, worst = 0, frame = 0, gap = 0;
    int frames = 0;
public:
    Probe() {
        beat.setTimerType(Qt::PreciseTimer);
        connect(&beat, &QTimer::timeout, this, [this] {
            auto now = clock.nsecsElapsed();
            worst = qMax(worst, now - last);
            last = now;
        });
    }
    Q_INVOKABLE void begin() {
        last = worst = frame = gap = frames = 0;
        clock.start();
        beat.start(2);
    }
    Q_INVOKABLE void tick() {
        auto now = clock.nsecsElapsed();
        gap = qMax(gap, now - frame);
        frame = now;
        ++frames;
    }
    Q_INVOKABLE QVariantMap end() {
        beat.stop();
        return {{"frames", frames}, {"frame_ms", gap / 1e6}, {"beat_ms", worst / 1e6}};
    }
    Q_INVOKABLE QVariantMap count(QObject *root, QJSValue services) {
        QSet<QObject *> seen;
        int timers = 0, running = 0;
        QList<QObject *> queue{qApp, qmlEngine(this), root};
        for (auto w : QGuiApplication::allWindows()) queue << w;
        for (int i = 0; i < services.property("length").toInt(); i++)
            queue << services.property(i).toQObject();
        while (!queue.isEmpty()) {
            auto o = queue.takeLast();
            if (!o || seen.contains(o) || o->thread() != thread()) continue;
            seen.insert(o);
            if (o->inherits("QQmlTimer") || o->inherits("QQuickTimer")) {
                ++timers;
                running += o->property("running").toBool();
            }
            queue << o->children();
            if (auto item = qobject_cast<QQuickItem *>(o))
                for (auto child : item->childItems()) queue << child;
        }
        mallctl("prof.dump", nullptr, nullptr, nullptr, 0);
        size_t epoch = 1, bytes = 0, size = sizeof(bytes);
        mallctl("epoch", nullptr, nullptr, &epoch, sizeof(epoch));
        mallctl("stats.allocated", &bytes, &size, nullptr, 0);
        return {{"allocated", qint64(bytes / 1024)}, {"objects", seen.size()}, {"timers", timers}, {"running", running}};
    }
};

class Plugin : public QQmlExtensionPlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)
public:
    void registerTypes(const char *uri) override { qmlRegisterType<Probe>(uri, 1, 0, "Probe"); }
};
#include "probe.moc"
