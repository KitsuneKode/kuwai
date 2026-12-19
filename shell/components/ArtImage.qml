// The player's art; without it, the one still of its video that MediaFrame
// keeps per track (docs/design/MEDIA-STILL.md); else a music note.
//   ArtImage { anchors.fill: parent; source: p ? p.trackArtUrl : ""; px: 40; player: p; frame: MediaFrame }
// Never pass `player` or `frame` on the lock screen.
import QtQuick
import Quickshell.Wayland
import qs.config

Item {
    id: art
    property string source: ""
    property int px: 40
    property var player: null
    property var frame: null
    readonly property bool ready: img.status === Image.Ready
    readonly property bool mine: !!art.frame && !!art.player && art.frame.player === art.player
    readonly property bool lacksArt: !art.source || img.status === Image.Error
    readonly property bool stillShown: !art.ready && still.status === Image.Ready
    readonly property bool capturing: !!art.frame && art.frame.claimant === art
    readonly property var shotView: shot.item ? shot.item.view : null
    readonly property bool framed: art.stillShown
    readonly property real aspect: art.ready && img.implicitHeight > 0 ? img.implicitWidth / img.implicitHeight
        : art.stillShown && still.implicitHeight > 0 ? still.implicitWidth / still.implicitHeight
        : 1
    readonly property bool wide: aspect > 1.3
    readonly property bool wants: art.mine && art.lacksArt && (art.visible || art.capturing) && art.frame.wanted

    function settleClaim() {
        if (!art.frame) return;
        if (art.wants) art.frame.claim(art);
        else art.frame.release(art);
    }
    function keep(ticket) {
        const v = art.shotView;
        if (!art.capturing || !v || !v.hasContent || v.grabbing || art.frame.generation !== ticket) return;
        v.grabbing = true;
        const s = art.frame.size(v.sourceSize.width, v.sourceSize.height);
        if (!shot.item.grabToImage(r => {
            if (art.frame && art.frame.generation === ticket) art.frame.store(art, r);
        }, Qt.size(s.width, s.height))) art.frame.fail(art);
    }
    onWantsChanged: settleClaim()
    Component.onCompleted: settleClaim()
    Component.onDestruction: if (art.frame) art.frame.release(art)
    Connections {
        target: art.frame
        ignoreUnknownSignals: true
        function onClaimantChanged() { if (!art.frame.claimant && art.wants) Qt.callLater(art.settleClaim); }
    }

    Image {
        id: img
        anchors.fill: parent
        source: art.visible ? art.source || "" : ""
        sourceSize: Qt.size(Math.ceil(art.px * 1.78 * Theme.pixelRatio(art)), 0)
        mipmap: true
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
    }
    Image {
        id: still
        anchors.fill: parent
        visible: art.stillShown
        source: art.visible && art.mine && art.lacksArt ? art.frame.url : ""
        cache: false
        fillMode: Image.PreserveAspectCrop
        smooth: true
    }
    Loader {
        id: shot
        width: art.shotView ? art.frame.size(art.shotView.sourceSize.width, art.shotView.sourceSize.height).width : 1
        height: art.shotView ? art.frame.size(art.shotView.sourceSize.width, art.shotView.sourceSize.height).height : 1
        visible: false
        active: art.capturing && !!art.frame.window && !!art.frame.window.wayland
        sourceComponent: Item {
            readonly property alias view: view
            clip: true
            ScreencopyView {
                id: view
                anchors.centerIn: parent
                width: parent.width * 1.25
                height: parent.height * 1.25
                live: false
                property bool grabbing: false
                property int ticket: -1
                onHasContentChanged: if (hasContent) Qt.callLater(art.keep, ticket)
                onStopped: if (art.frame && ticket === art.frame.generation) art.frame.fail(art)
                Component.onCompleted: {
                    if (!art.frame.begin(art)) return;
                    ticket = art.frame.generation;
                    captureSource = art.frame.window.wayland;
                }
            }
        }
    }
    Icon {
        visible: !art.ready && !art.framed
        anchors.centerIn: parent
        name: "music-note"
        size: Math.max(Theme.tSub, Math.round(art.height * 0.5))
        color: Theme.textSecondary
    }
}
