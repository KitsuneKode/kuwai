import QtQuick
import qs.config
import qs.components
import qs.services
import "../services/announce.mjs" as Logic

QtObject {
    id: root
    property var met: []
    property Binding shut: Binding { target: Announce; property: "locked"; value: Saver.locked }
    readonly property bool away: Saver.locked
    onAwayChanged: if (!away) Announce.say("Unlocked", { key: "password", wait: Theme.settleMs })
    readonly property var toasts: Notifs.popups
    onToastsChanged: {
        const news = toasts.filter(i => met.indexOf(i) < 0);
        met = toasts.slice();
        if (news.length > 3) { Announce.say(news.length + " new notifications", { key: "toasts" }); return; }
        for (const i of news)
            Announce.say(Logic.sentence([i.app || "Notification", Notifs.titleForDisplay(i), Notifs.readable(Notifs.bodyForDisplay(i, false))]), { wait: Theme.settleMs });
    }
    readonly property var alert: Alerts.banner
    property var told: ({})
    onAlertChanged: if (alert && Logic.firstIn(told, alert.id + ":" + alert.level, Date.now())) Announce.say(Logic.sentence([alert.title, alert.detail]), { key: "alert" })
    readonly property var moment: Moments.now
    onMomentChanged: if (moment && moment.kind !== "hint") Announce.say(moment.spoken || [moment.label, moment.value].filter(Boolean).join(", "), { key: "moment-" + moment.kind, wait: Theme.settleMs })
    readonly property var card: Moments.cardObscured ? null : Moments.card
    onCardChanged: if (card) Announce.say(Logic.sentence([card.title, card.state, card.detail || card.sub]), { key: "card-" + card.key, wait: Theme.settleMs })
    readonly property string updating: Updates.phaseLabel
    onUpdatingChanged: if (updating) Announce.say(updating, { key: "update", wait: Theme.settleMs })
}
