pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "tr.mjs" as T

Singleton {
    id: root
    readonly property string dir: Quickshell.shellDir + "/i18n/"
    readonly property var available: T.parse(index.text()).languages || []
    readonly property string language: T.pick(T.candidates(Qt.locale().uiLanguages), available)
    readonly property var catalogue: language ? T.parse(file.text()) : ({})
    readonly property bool pseudo: Quickshell.env("KUWAI_PSEUDO") === "1"
    readonly property bool rtl: Qt.locale().textDirection === Qt.RightToLeft

    function t(text, args) {
        return pseudo ? T.fill(T.pseudo(text), args) : T.t(catalogue, text, args);
    }
    function n(count, one, other, args) {
        if (pseudo) return T.pseudo(T.n({}, "", count, one, other, args));
        return T.n(catalogue, language, count, one, other, args);
    }

    FileView { id: index; path: root.dir + "languages.json"; blockLoading: true; printErrors: false }
    FileView { id: file; path: root.language ? root.dir + root.language + ".json" : ""; blockLoading: true; printErrors: false }
}
