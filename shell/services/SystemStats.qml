pragma Singleton

// CPU (per core), memory, temperatures, fans, the NVIDIA GPU and pending
// updates: what Waybar's cpu/memory/gpuinfo/sensorsinfo/updates showed.
// One small shell loop reads it every two seconds, and only while something
// on screen shows it (`watch()` / `unwatch()`), so an idle island costs
// nothing. The GPU is read only while it is awake: nvidia-smi on a suspended
// laptop GPU would wake it up (and keep it up).
// (No braces before the pragma: Quickshell's scanner stops at the first.)

import QtQuick
import Quickshell
import Quickshell.Io
import "sizes.mjs" as Sizes
import "systemstats.mjs" as Stats

Singleton {
    id: root

    property int watchers: 0
    function watch() { if (watchers === 0) begin(); watchers++; }
    function unwatch() { watchers = Math.max(0, watchers - 1); }

    property real cpu: 0                 // 0–1, all cores
    property var cores: []               // 0–1 each
    property real memUsed: 0             // bytes
    property real memTotal: 0
    readonly property real mem: memTotal ? memUsed / memTotal : 0
    property real swapUsed: 0
    property int cpuTemp: 0              // °C
    property int cpuTempCrit: 0
    function tempTone(t) { return Stats.tempTone(t, cpuTempCrit); }
    property int gpuTemp: 0
    property string gpuVendor: ""
    property var fans: []                // rpm
    property string gpuState: ""         // active | suspended | "" (no NVIDIA GPU)
    property real gpu: 0                 // 0–1
    property bool gpuRead: true
    property real gpuMemUsed: 0          // MiB
    property real gpuMemTotal: 0
    property real gpuPower: 0            // W
    property string load: ""
    property var coreMHz: []             // current frequency per thread
    property var threadIds: []
    property var pThreads: []
    property var eThreads: []
    property string performanceLine: ""
    property int igpuMHz: 0              // Intel GPU: current and top frequency (it has no busy %)
    property int igpuMax: 0
    property real igpuBusy: -1
    property var igpuPrev: null
    property real compressedUsed: 0
    property real compressedHeld: 0
    property real memSpare: 0
    function coreKind(i) { return pThreads.includes(i) ? "Performance core" : eThreads.includes(i) ? "Efficiency core" : ""; }
    function ranges(text) { const out = []; for (const part of text.split(",")) { const [a, b] = part.split("-").map(Number); for (let i = a; i <= (isNaN(b) ? a : b); i++) out.push(i); } return out; }
    readonly property int updates: Updates.total   // pending updates (-1: not checked yet); services/Updates owns them
    property bool ready: false

    property var cpuHistory: []
    property var memHistory: []
    property var tempHistory: []
    property real netRxRate: 0
    property real netTxRate: 0
    property var netRxHistory: []
    property var netTxHistory: []
    property real diskReadRate: 0
    property real diskWriteRate: 0
    property var diskReadHistory: []
    property var diskWriteHistory: []
    property var prevIo: null
    property double historyAt: 0
    function begin() {
        prev = ({});
        prevIo = null;
        if (Date.now() - historyAt <= Stats.HISTORY_PERIOD * 3000) return;
        performanceLine = "";
        cpuHistory = []; memHistory = []; tempHistory = [];
        netRxHistory = []; netTxHistory = []; diskReadHistory = []; diskWriteHistory = [];
        netRxRate = 0; netTxRate = 0; diskReadRate = 0; diskWriteRate = 0;
    }
    function record(cpuRead, io) {
        const at = Date.now();
        if (cpuRead) cpuHistory = Stats.pushHistory(cpuHistory, cpu * 100);
        if (memTotal > 0) memHistory = Stats.pushHistory(memHistory, mem * 100);
        if (cpuTemp > 0) tempHistory = Stats.pushHistory(tempHistory, cpuTemp);
        if (io.net || io.disk) {
            const last = prevIo;
            const dt = last ? (at - last.at) / 1000 : 0;
            if (last && dt > 0) {
                if (io.net && last.net) {
                    netRxRate = Stats.rateDelta(last.net[0], io.net[0], dt);
                    netTxRate = Stats.rateDelta(last.net[1], io.net[1], dt);
                    netRxHistory = Stats.pushHistory(netRxHistory, netRxRate);
                    netTxHistory = Stats.pushHistory(netTxHistory, netTxRate);
                }
                if (io.disk && last.disk) {
                    diskReadRate = Stats.rateDelta(last.disk[0], io.disk[0], dt) * Stats.SECTOR;
                    diskWriteRate = Stats.rateDelta(last.disk[1], io.disk[1], dt) * Stats.SECTOR;
                    diskReadHistory = Stats.pushHistory(diskReadHistory, diskReadRate);
                    diskWriteHistory = Stats.pushHistory(diskWriteHistory, diskWriteRate);
                }
            }
            prevIo = { net: io.net, disk: io.disk, at: at };
        }
        historyAt = at;
    }

    property var prev: ({})              // cpu name -> [busy, total]
    property var frame: []

    function commit(lines) {
        gpuTemp = 0;
        const next = {};
        const cores = [];
        const ids = [];
        const mhz = [];
        let p = [], e = [], temp = 0, memory = NaN, graphics = NaN;
        const zram = [];
        let pool = 0, packed = 0, files = 0, slab = 0, cpuRead = false;
        const io = { net: null, disk: null };
        for (const l of lines) {
            const f = l.trim().split(/\s+/);
            if (/^cpu\d*$/.test(f[0])) {
                const t = Stats.cpuTimes(f.slice(1).map(Number));
                const use = Stats.busyShare(prev[f[0]], t);
                next[f[0]] = t;
                if (f[0] === "cpu") { if (use !== null) { cpu = use; cpuRead = true; } }
                else {
                    ids.push(Number(f[0].slice(3)));
                    cores.push(use === null ? 0 : use);
                }
            } else if (f[0] === "MemTotal:") memTotal = Number(f[1]) * 1024;
            else if (f[0] === "MemAvailable:") {
                memUsed = memTotal - Number(f[1]) * 1024;
                memory = mem;
            }
            else if (f[0] === "SwapTotal:") root._swapTotal = Number(f[1]) * 1024;
            else if (f[0] === "SwapFree:") swapUsed = root._swapTotal - Number(f[1]) * 1024;
            else if (f[0] === "Zswap:") pool = Number(f[1]) || 0;
            else if (f[0] === "Zswapped:") packed = Number(f[1]) || 0;
            else if (f[0] === "Active(file):" || f[0] === "Inactive(file):") files += Number(f[1]) || 0;
            else if (f[0] === "KReclaimable:") slab = Number(f[1]) || 0;
            else if (f[0] === "reserve") root._reserve = [Number(f[1]) || 0, Number(f[2]) || 0];
            else if (f[0] === "zram") zram.push({ stored: Number(f[1]) || 0, used: Number(f[2]) || 0 });
            else if (f[0] === "temps") {
                temp = Math.round(Number(f[1] || 0) / 1000);
                cpuTemp = temp;
                if (Number(f[2]) > 0) gpuTemp = Math.round(Number(f[2]) / 1000);
                cpuTempCrit = Math.round(Number(f[3] || 0) / 1000);
                fans = f.slice(4).map(Number).filter(n => !isNaN(n));
            } else if (f[0] === "gpustate") gpuState = f[1] || "";
            else if (f[0] === "gpuvendor") gpuVendor = f[1] || "";
            else if (f[0] === "gputemp" && Number(f[1]) > 0) gpuTemp = Math.round(Number(f[1]) / 1000);
            else if (f[0] === "gpu") {
                const g = Stats.nvidiaLine(l.slice(4));
                gpuRead = g !== null;
                if (g) graphics = g.util;
                gpu = g ? g.util : 0; gpuMemUsed = g ? g.used : 0; gpuMemTotal = g ? g.total : 0; gpuPower = g ? g.watts : 0;
                if (g && g.temp > 0) gpuTemp = Math.round(g.temp);
            } else if (f[0] === "load") load = f.slice(1).join(" ");
            else if (f[0] === "net" || f[0] === "disk") {
                const pair = [Number(f[1]), Number(f[2])];
                if (pair.every(Number.isFinite)) io[f[0]] = pair;
            }
            else if (f[0] === "freq") mhz[Number(f[1])] = Math.round(Number(f[2]) / 1000);
            else if (f[0] === "performance" && f[1]) p = ranges(f[1]);
            else if (f[0] === "efficiency" && f[1]) e = ranges(f[1]);
            else if (f[0] === "igpu") {
                igpuMHz = Number(f[1]) || 0; igpuMax = Number(f[2]) || 0;
                const now = { rc6: f[3] === undefined || f[3] === "" ? -1 : Number(f[3]), at: Date.now() };
                const busy = Stats.rc6Busy(igpuPrev, now);
                igpuBusy = busy === null ? -1 : busy;
                igpuPrev = now.rc6 >= 0 ? now : null;
            }
        }
        if (gpuState !== "active") {
            gpu = 0; gpuRead = gpuState === "suspended";
            gpuMemUsed = 0; gpuMemTotal = 0; gpuPower = 0;
        }
        const c = Stats.compressed(zram, pool, packed);
        compressedUsed = c.used;
        compressedHeld = c.held;
        memSpare = Stats.heldBack(root._reserve[0], root._reserve[1], files, slab);
        prev = next;
        threadIds = ids;
        coreMHz = mhz;
        pThreads = p;
        eThreads = e;
        root.cores = cores;
        performanceLine = Stats.performanceLine({
            cpu: cpuRead ? cpu : NaN, busiest: Math.max(...cores), memory: memory,
            gpu: gpuState === "active" ? graphics : NaN, temp: temp, limit: cpuTempCrit
        });
        record(cpuRead, io);
        ready = true;
    }
    property real _swapTotal: 0
    property var _reserve: [0, 0]

    StreamWatch {
        description: "system readings"
        wanted: root.watchers > 0 && !Saver.sessionAway
        onDisconnected: root.begin()
        // Dies with the shell (a kill -9 while a panel showed left it looping).
        command: ["setpriv", "--pdeathsig", "KILL", "--", "sh", "-c", Stats.SENSORS_SH + Stats.IO_SH + `
            reserve=$(${Stats.RESERVE_SH})
            gs=; for d in /sys/bus/pci/drivers/nvidia/0000:*; do [ -e "$d/power/runtime_status" ] && gs=$d; done
            pci=\${gs##*/}
            nvpower=/proc/driver/nvidia/gpus/$pci/power
            amd=; [ -z "$gs" ] && for c in /sys/class/drm/card[0-9]*; do [ -r "$c/device/gpu_busy_percent" ] && { amd=$c/device; break; }; done
            pause=0.5
            while :; do
                echo @
                echo "$reserve"
                grep '^cpu' /proc/stat
                grep -E '^(MemTotal|MemAvailable|SwapTotal|SwapFree|Zswap|Zswapped|Active\\(file\\)|Inactive\\(file\\)|KReclaimable):' /proc/meminfo
                for z in /sys/block/zram*; do [ -r "$z/mm_stat" ] && { read -r o _ u _ < "$z/mm_stat"; echo "zram $o $u"; }; done
                [ -n "$cpu_in$fan_dir" ] && echo "temps $(cat "$cpu_in" 2>/dev/null || echo 0) $(cat "$gpu_in" 2>/dev/null || echo 0) \${cpu_crit:-0} $([ -n "$fan_dir" ] && cat "$fan_dir"/fan*_input 2>/dev/null | tr '\\n' ' ')"
                if [ -n "$gs" ]; then
                    read -r st < "$gs/power/runtime_status" || st=unknown
                    if [ "$st" = active ]; then
                        if [ -r "$gs/power_state" ]; then
                            read -r ps < "$gs/power_state"
                            case "$ps" in D0) ;; D3*) st=suspended ;; *) st=unknown ;; esac
                        fi
                        if [ "$st" = active ] && [ -r "$gs/power/control" ] && read -r ctrl < "$gs/power/control" && [ "$ctrl" = auto ] && [ -r "$nvpower" ]; then
                            while read -r key value; do
                                case "$key $value" in "Video Memory:"*"Off") st=cooling; break ;; esac
                            done < "$nvpower"
                        fi
                    fi
                    echo "gpustate $st"; echo "gpuvendor nvidia"
                    if [ "$st" = active ]; then
                        v=$(nvidia-smi -i "$pci" --query-gpu=utilization.gpu,memory.used,memory.total,power.draw,temperature.gpu --format=csv,noheader,nounits 2>/dev/null) || v=
                        echo "gpu $(printf '%s\\n' "$v" | head -n 1)"
                    fi
                elif [ -n "$amd" ]; then
                    st=active; [ -r "$amd/power/runtime_status" ] && read -r st < "$amd/power/runtime_status"; echo "gpustate $st"; echo "gpuvendor amd"
                    if [ "$st" = active ]; then
                        read -r u < "$amd/gpu_busy_percent"; mu=$(cat "$amd/mem_info_vram_used" 2>/dev/null || echo 0); mt=$(cat "$amd/mem_info_vram_total" 2>/dev/null || echo 0)
                        pw=$(cat "$amd"/hwmon/hwmon*/power1_average "$amd"/hwmon/hwmon*/power1_input 2>/dev/null | head -n 1)
                        echo "gpu $u, $((mu / 1048576)), $((mt / 1048576)), $(( \${pw:-0} / 1000000 ))"
                        echo "gputemp $(cat "$amd"/hwmon/hwmon*/temp1_input 2>/dev/null | head -n 1)"
                    fi
                fi
                read -r a b c _ < /proc/loadavg; echo "load $a $b $c"
                io
                for d in /sys/devices/system/cpu/cpu[0-9]*; do
                    f=$d/cpufreq/scaling_cur_freq
                    [ -r "$f" ] && read -r v < "$f" && echo "freq \${d##*cpu} $v"
                done
                [ -r /sys/devices/cpu_core/cpus ] && { read -r p < /sys/devices/cpu_core/cpus; echo "performance $p"; }
                [ -r /sys/devices/cpu_atom/cpus ] && { read -r e < /sys/devices/cpu_atom/cpus; echo "efficiency $e"; }
                for c in /sys/class/drm/card[0-9]; do [ -r "$c/gt_act_freq_mhz" ] && { read -r x < "$c/gt_act_freq_mhz"; read -r y < "$c/gt_max_freq_mhz"; r=$(cat "$c/gt/gt0/rc6_residency_ms" "$c/power/rc6_residency_ms" 2>/dev/null | head -n 1); echo "igpu $x $y $r"; }; done
                echo '#'
                sleep $pause
                pause=2
            done`]
        stdout: SplitParser {
            onRead: line => {
                if (line === "@") root.frame = [];
                else if (line === "#") root.commit(root.frame);
                else root.frame.push(line);
            }
        }
    }

    // Weather (what Waybar's weather module showed; HyDE's own script is
    // broken here): wttr.in for the location in HyDE's config, every 30 min.
    // From services/Weather (one fetch for the island and the lock screen;
    // this used to fetch wttr.in a second time, every 30 minutes).
    readonly property string weatherTemp: Weather.ok ? Weather.temp + "°" : ""
    readonly property string weatherText: Weather.ok ? Weather.desc : ""
    readonly property string weatherGlyph: {
        const t = weatherText.toLowerCase();
        if (/thunder/.test(t)) return "\u{f0593}";
        if (/snow|sleet|ice/.test(t)) return "\u{f0598}";
        if (/rain|drizzle|shower/.test(t)) return "\u{f0597}";
        if (/fog|mist|haze/.test(t)) return "\u{f0591}";
        if (/overcast|cloud/.test(t)) return /partly/.test(t) ? "\u{f0595}" : "\u{f0590}";
        return new Date().getHours() >= 18 || new Date().getHours() < 6 ? "\u{f0594}" : "\u{f0599}";
    }
    function bytes(n) { return Sizes.bytes(n); }
}
