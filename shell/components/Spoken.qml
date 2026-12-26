import QtQuick
import qs.config

QtObject {
    id: root
    property bool live: false
    property string text: ""
    property string typed: ""
    property int wait: Theme.handoffMs
    property bool lock: false
    property real typedAt: 0
    property string key: "spoken-" + Math.random().toString(36).slice(2)
    function tell(ms, again) { Announce.say(text, { key: key, wait: ms, lock: lock, again: !!again }); }
    onTypedChanged: typedAt = Date.now()
    onTextChanged: if (live) tell(Date.now() - typedAt < Theme.settleMs ? Theme.settleMs : wait)
    onLiveChanged: if (live) tell(Math.max(wait, Theme.settleMs), true)
    Component.onCompleted: if (live) tell(Math.max(wait, Theme.settleMs))
}
