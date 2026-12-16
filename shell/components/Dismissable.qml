import QtQuick
import "../services/dismiss.mjs" as Dismiss
import "../services/change.mjs" as Change

QtObject {
    id: d
    property bool open: false
    property string layerId: ""
    property Item owner: null
    property Item returnFocus: null
    property bool closeOnEscape: true
    property bool closeOnOutside: true
    property bool closeOnFocusOut: false
    property bool passThrough: false
    property var beforeClose: null
    property string _autoId: ""
    property Item _capturedFocus: null

    signal closeRequested(string reason, var details)
    signal closed(string reason, var focusTarget)

    function effectiveId() {
        if (d.layerId) return d.layerId;
        if (!d._autoId) d._autoId = "layer-" + Math.random().toString(36).slice(2, 10);
        return d._autoId;
    }

    function _isAlive(item) {
        if (!item) return false;
        try {
            return item.visible !== false && item.enabled !== false && item.parent !== undefined;
        } catch (e) {
            return false;
        }
    }

    function _restoreFocus(target) {
        if (target && typeof target.forceActiveFocus === "function") {
            target.forceActiveFocus(Qt.OtherFocusReason);
        }
    }

    function _syncRegistration() {
        const id = d.effectiveId();
        if (d.open) {
            const ret = d.returnFocus || d._capturedFocus;
            Dismiss.push({
                id: id,
                owner: d.owner,
                returnFocus: ret,
                escape: d.closeOnEscape,
                outside: d.closeOnOutside,
                focusOut: d.closeOnFocusOut,
                passThrough: d.passThrough,
                onBeforeClose: reason => {
                    if (typeof d.beforeClose === "function" && d.beforeClose(reason) === false) return false;
                    const changeReason = reason === "focus-out" ? "outside" : reason;
                    const details = Change.details(changeReason, "person");
                    d.closeRequested(reason, details);
                    return !details.cancelled;
                },
                onClose: (reason, focusTarget) => {
                    d._capturedFocus = null;
                    d.closed(reason, focusTarget);
                    d._restoreFocus(focusTarget);
                },
            });
        } else {
            Dismiss.remove(id);
            d._capturedFocus = null;
        }
    }

    function isTop() {
        const t = Dismiss.top();
        return !!t && t.id === d.effectiveId();
    }

    function requestClose(reason) {
        return Dismiss.close(d.effectiveId(), reason || "program", d._isAlive);
    }

    function handleEscape() {
        return Dismiss.handleEscape(d._isAlive);
    }

    function handleOutside() {
        return Dismiss.handleOutside(d._isAlive);
    }

    function handleFocusOut() {
        return Dismiss.handleFocusOut(d.effectiveId(), d._isAlive);
    }

    onOpenChanged: {
        if (d.open && !d.returnFocus && d.owner && d.owner.Window && d.owner.Window.window) {
            d._capturedFocus = d.owner.Window.window.activeFocusItem;
        }
        d._syncRegistration();
    }

    Component.onCompleted: if (d.open) d._syncRegistration()
    Component.onDestruction: Dismiss.remove(d.effectiveId())
}
