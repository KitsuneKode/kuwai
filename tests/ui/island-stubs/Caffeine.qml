pragma Singleton
import QtQml
QtObject {
    property bool on: false
    function toggle() { on = !on; }
}
