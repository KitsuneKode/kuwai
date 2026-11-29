pragma Singleton
import Quickshell

Singleton {
    property int showing: 0
    property real lastHidden: 0
    function warm() { return showing > 0 || Date.now() - lastHidden < 400; }
}
