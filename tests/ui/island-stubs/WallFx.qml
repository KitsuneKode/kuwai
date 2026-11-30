pragma Singleton
import QtQml
QtObject {
    function play(path, start) { if (start) start(); }
}
