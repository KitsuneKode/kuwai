import QtQuick
import Quickshell
import Quickshell.Io
import "updateUndo.mjs" as Undo

Scope {
    id: root

    required property string bin
    property var offer: null
    property var review: null
    property string trouble: ""
    readonly property bool offered: !!(offer && offer.possible && offer.count > 0)
    readonly property bool loading: reader.running
    readonly property bool ready: !!review && review.possible && !loading
    readonly property string rowDetail: offered ? Undo.when(offer.at * 1000, Date.now()) + " · " + Undo.packages(offer.count) : ""

    function load() {
        if (reader.running) return;
        review = null;
        trouble = "";
        reader.running = true;
    }
    function args() { return ready ? Undo.startArgs(bin, review) : []; }
    function plan() { return { repo: false, aur: [], flatpak: [], add: [], remove: [], undo: review.count }; }
    function ended(ok, result) { return Undo.ended(ok, !!result && !!result.partial && !result.unknown); }
    function went(n) { return Undo.packages(n) + " went back"; }

    Process {
        id: reader
        command: ["setpriv", "--pdeathsig", "KILL", "--", "timeout", "60", root.bin, "undo", "--json"]
        stdout: StdioCollector { id: said }
        onExited: {
            const r = Undo.read(said.text);
            root.review = r.review;
            root.trouble = r.trouble;
        }
    }
}
