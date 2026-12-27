import QtQuick
import Quickshell
import qs.components
import qs.components.ui as Ui
import qs.config
import qs.modules.lock
import qs.modules.island as Bar

ShellRoot {
    Window {
        id: view
        title: fired ? "Action fired" : "Isolated controls"
        visible: true
        width: 720; height: 510
        property bool trayCalled: false
        property bool fired: false
        Timer {
            running: Settings.focusZoom
            interval: 150
            onTriggered: {
                restart.forceActiveFocus(Qt.TabFocusReason);
                Qt.callLater(() => {
                    for (const item of view.contentItem.children)
                        if (item.objectName === "kuwai-focus-lens" && item.visible && item.width > restart.width)
                            console.log("Focus zoom active");
                });
            }
        }
        Column {
            spacing: 12
            Ui.Field {
                width: 440
                secret: true
                allowReveal: true
                placeholder: "Sample password"
                errorText: "Check the sample"
                text: "Synthetic-7649"
            }
            Slider { label: "Brightness"; enabled: false; width: 440; value: 0.55; onMoved: v => value = v }
            Toggle { label: "Increase contrast"; onToggled: on = !on }
            Segmented {
                label: "Screen text"; width: 525; current: "adaptive"
                options: [{id:"standard",label:"Standard"},{id:"adaptive",label:"Adaptive"},{id:"smooth",label:"Smooth",disabled:true}]
                onPicked: id => current = id
            }
            Bar.TrayRow {
                window: view
                items: [trayApp]
                QtObject {
                    id: trayApp
                    property string title: view.trayCalled ? "Tray activated" : "Tray test"
                    property string tooltipTitle: title
                    property string icon: ""
                    property bool onlyMenu: false
                    property bool hasMenu: false
                    property var menu: null
                    function activate() { view.trayCalled = true; }
                }
            }
            Ui.HoldPill {
                text: "Hold to clear"
                Accessible.name: "Hold to clear sample cache"
                onConfirmed: view.fired = true
            }
            HoldButton {
                id: restart
                label: "Test restart"
                glyph: "power"
                verb: "restart"
                onFired: view.fired = true
                onConfirmRequested: confirm.open()
            }
        }
        ConfirmationDialog {
            id: confirm
            title: "Restart now?"
            confirmLabel: "Restart"
            returnFocus: restart
            onConfirmed: view.fired = true
        }
    }
}
