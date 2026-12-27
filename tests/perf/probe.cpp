#include <QtQuick/QQuickItem>
#include <QtQml/QQmlExtensionPlugin>
#include <QtQml/QQmlEngine>
#include <QtQuick/QQuickWindow>
#include <QGuiApplication>
#include <QTimer>
#include <QElapsedTimer>
#include <QSet>
#include <ctime>
#include <jemalloc/jemalloc.h>
#ifdef KUWAI_HEAP
#include <QtQml/private/qv4engine_p.h>
#include <QtQml/private/qv4mm_p.h>
#endif

class Probe : public QObject {
    Q_OBJECT
    QTimer beat;
    QElapsedTimer clock;
    qint64 last = 0, worst = 0, frame = 0, gap = 0;
    int frames = 0;
    qint64 prevCpu = 0, worstCpu = 0, busiest = 0, worstAt = 0, syncCpu = 0;
    static qint64 cpu() {
        timespec ts{};
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &ts);
        return ts.tv_sec * 1000000000LL + ts.tv_nsec;
    }
public:
    Probe() {
        beat.setTimerType(Qt::PreciseTimer);
        connect(&beat, &QTimer::timeout, this, [this] {
            auto now = clock.nsecsElapsed();
            const auto used = cpu();
            if (now - last > worst) {
                worst = now - last;
                worstAt = last;
                worstCpu = used - prevCpu;
            }
            busiest = qMax(busiest, used - prevCpu);
            prevCpu = used;
            last = now;
        });
    }
    Q_INVOKABLE void begin() {
        last = worst = frame = gap = frames = 0;
        prevCpu = cpu();
        worstCpu = busiest = worstAt = syncCpu = 0;
        clock.start();
        beat.start(2);
    }
    Q_INVOKABLE void opened() { syncCpu = cpu() - prevCpu; }
    Q_INVOKABLE void tick() {
        auto now = clock.nsecsElapsed();
        gap = qMax(gap, now - frame);
        frame = now;
        ++frames;
    }
    Q_INVOKABLE QVariantMap end() {
        beat.stop();
        return {{"frames", frames}, {"frame_ms", gap / 1e6}, {"beat_ms", worst / 1e6},
                {"beat_start_ms", worstAt / 1e6}, {"beat_cpu_ms", worstCpu / 1e6},
                {"max_cpu_ms", busiest / 1e6}, {"sync_cpu_ms", syncCpu / 1e6}};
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
        QVariantMap result{{"allocated", qint64(bytes / 1024)}, {"objects", seen.size()}, {"timers", timers}, {"running", running}};
#ifdef KUWAI_HEAP
        auto mm = qmlEngine(this)->handle()->memoryManager;
        result["js_used"] = qint64((mm->getRegularItemsMem() + mm->getLargeItemsMem()) / 1024);
        result["js_capacity"] = qint64(mm->getAllocatedMem() / 1024);
        qmlEngine(this)->collectGarbage();
        result["js_live"] = qint64((mm->getRegularItemsMem() + mm->getLargeItemsMem()) / 1024);
#endif
        return result;
    }
};

class Plugin : public QQmlExtensionPlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)
public:
    void registerTypes(const char *uri) override { qmlRegisterType<Probe>(uri, 1, 0, "Probe"); }
};
#include "probe.moc"
