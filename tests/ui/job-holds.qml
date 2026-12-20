import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.services

ShellRoot {
    TestCase { id: t; name: "JobHolds"; when: false }
    JobHolds { id: jobs; available: true; working: false; policy: "manual" }
    Process {
        id: task
        running: true
        property string startTime: ""
        command: ["python3", "-c", "import time; print(open('/proc/self/stat').read().rsplit(')',1)[1].split()[19],flush=True);time.sleep(12)"]
        stdout: SplitParser { onRead: line => task.startTime = line }
    }
    Timer {
        running: true
        interval: 550
        function verify() {
            const pid = String(task.processId), stamp = task.startTime;
            if (!stamp || !task.running) return "no test job";
            if (jobs.track("tests",pid,stamp) || jobs.active) return "manual policy started automatically";
            jobs.policy = "tests";
            if (!jobs.track("tests",pid,stamp)) return "test job was refused";
            t.wait(400);
            if (!jobs.active || jobs.deadline <= Date.now() || jobs.deadline > Date.now()+7200000) return "no bounded job";
            const first = jobs.deadline;
            jobs.track("tests",pid,stamp);
            if (jobs.deadline !== first || Object.keys(jobs.watchers).length !== 1) return "duplicate or extended job";
            jobs.working = true;
            task.running = false;
            t.wait(400);
            if (jobs.active || Object.keys(jobs.watchers).length) return "dead job left a hold";
            jobs.policy = "work";
            if (!jobs.active) return "work ignored";
            jobs.available = false;
            jobs.available = true;
            if (jobs.active) return "unlocked into old work";
            jobs.working = false;
            jobs.working = true;
            if (!jobs.active) return "new work ignored";
            jobs.cancel();
            if (jobs.active) return "manual stop ignored";
            jobs.working = false;
            jobs.track("release",pid,stamp);
            t.wait(300);
            if (jobs.active || Object.keys(jobs.watchers).length) return "stale identity admitted";
            return "";
        }
        onTriggered: {
            const reason = verify();
            console.log(reason ? "UI_SMOKE_FAILED: " + reason : "UI_SMOKE_CAPTURED");
            Qt.quit();
        }
    }
}
