pragma Singleton
import QtQml
QtObject {
    property bool on: false
    property bool presenting: false
    function toggle() { on = !on; }
}
