// @ts-check

/**
 * @type {string} sh that finds the sensors once: `cpu_in` (the package or die temperature, where the chip reports
 * it, before a laptop maker's embedded-controller reading, which lags and reads lower), `cpu_crit` (its critical
 * limit, if given), `fan_dir` (the first sensor with fans) and `gpu_in` (a discrete GPU's temperature as the
 * Legion's controller reports it). `HWMON` points it at another tree.
 */
export const SENSORS_SH = `
hwmon=\${HWMON:-/sys/class/hwmon}
cpu_in=; cpu_crit=; fan_dir=; gpu_in=
for name in coretemp k10temp zenpower legion_hwmon; do
    for h in "$hwmon"/*; do
        [ "$(cat "$h/name" 2>/dev/null)" = "$name" ] || continue
        pick=
        for l in "$h"/temp*_label; do
            [ -r "$l" ] || continue
            case "$(cat "$l" 2>/dev/null)" in
                "Package id 0"|Tdie|"CPU Temperature") pick=\${l%_label}; break ;;
                Tctl) pick=\${l%_label} ;;
            esac
        done
        [ -z "$pick" ] && pick=$h/temp1
        if [ -r "\${pick}_input" ]; then
            cpu_in=\${pick}_input
            cpu_crit=$(cat "\${pick}_crit" 2>/dev/null || cat "\${pick}_max" 2>/dev/null)
            break 2
        fi
    done
done
for h in "$hwmon"/*; do
    [ -z "$fan_dir" ] && for f in "$h"/fan*_input; do [ -r "$f" ] && { fan_dir=$h; break; }; done
    [ "$(cat "$h/name" 2>/dev/null)" = legion_hwmon ] && [ -r "$h/temp2_input" ] && gpu_in=$h/temp2_input
done
`;

/**
 * Idle and total jiffies of one /proc/stat cpu line's numbers. Guest time is already inside user and nice, so only
 * the first eight fields count; iowait is idle (the CPU had nothing to run).
 * @param {number[]} v user nice system idle iowait irq softirq steal guest guest_nice
 * @returns {[number, number]}
 */
export function cpuTimes(v) {
    const n = v.slice(0, 8).map(x => Number(x) || 0);
    return [n[3] + (n[4] || 0), n.reduce((a, b) => a + b, 0)];
}

/**
 * The busy share between two readings, or null when there is no earlier one (a share since boot is not "now").
 * @param {[number, number] | undefined} prev
 * @param {[number, number]} now
 * @returns {number | null}
 */
export function busyShare(prev, now) {
    if (!prev || !(now[1] > prev[1])) return null;
    return Math.max(0, Math.min(1, 1 - (now[0] - prev[0]) / (now[1] - prev[1])));
}

/**
 * The integrated Intel GPU's busy share from its power-saving residency: the part of the time it was not asleep
 * (RC6). Null without an earlier reading or a counter.
 * @param {{rc6: number, at: number} | null} prev
 * @param {{rc6: number, at: number}} now milliseconds both
 * @returns {number | null}
 */
export function rc6Busy(prev, now) {
    if (!prev || !(now.rc6 >= 0) || !(prev.rc6 >= 0) || !(now.at > prev.at)) return null;
    return Math.max(0, Math.min(1, 1 - (now.rc6 - prev.rc6) / (now.at - prev.at)));
}

/**
 * Colour words for a temperature against the chip's own critical limit (100 °C when it gives none or an odd
 * one): warm from ten degrees under it, hot from five.
 * @param {number} t °C
 * @param {number} crit °C
 * @returns {"" | "warm" | "hot"}
 */
export function tempTone(t, crit) {
    const limit = crit >= 70 && crit <= 125 ? crit : 100;
    if (!(t > 0)) return "";
    return t >= limit - 5 ? "hot" : t >= limit - 10 ? "warm" : "";
}

/**
 * What one nvidia-smi line says, or null when it said nothing usable (no driver, a driver that does not match the
 * running kernel module until a restart).
 * @param {string} text busy %, memory used and total in mebibytes, watts, °C
 * @returns {{util: number, used: number, total: number, watts: number, temp: number} | null}
 */
export function nvidiaLine(text) {
    const f = String(text || "").split(",").map(s => s.trim());
    if (f.length < 3 || !f.slice(0, 3).every(s => /^\d+(\.\d+)?$/.test(s))) return null;
    const num = (/** @type {string} */ s) => (/^\d+(\.\d+)?$/.test(s || "") ? Number(s) : 0);
    return { util: num(f[0]) / 100, used: num(f[1]), total: num(f[2]), watts: num(f[3]), temp: num(f[4]) };
}

/**
 * Memory the kernel keeps compressed in RAM for swap: zram's store and zswap's pool, and how much they hold
 * before packing. Bytes.
 * @param {{stored: number, used: number}[]} zram per device: orig_data_size and mem_used_total
 * @param {number} zswapPool kB (Zswap: in /proc/meminfo)
 * @param {number} zswapped kB (Zswapped:)
 */
export function compressed(zram, zswapPool, zswapped) {
    let used = 0, held = 0;
    for (const z of zram) {
        used += Math.max(0, Number(z.used) || 0);
        held += Math.max(0, Number(z.stored) || 0);
    }
    used += Math.max(0, Number(zswapPool) || 0) * 1024;
    held += Math.max(0, Number(zswapped) || 0) * 1024;
    return { used, held };
}

/**
 * What MemAvailable leaves out though it is free or easy to free (si_mem_available in the kernel): the per-CPU lists and reserve of every
 * zone, and up to one low watermark each of the file cache and of the slab that can be dropped. All in kB.
 * @param {number} reserve @param {number} low @param {number} files @param {number} slab
 */
export function heldBack(reserve, low, files, slab) {
    const n = (/** @type {number} */ v) => Math.max(0, Number(v) || 0);
    return (n(reserve) + Math.min(n(files) / 2, n(low)) + Math.min(n(slab) / 2, n(low))) * 1024;
}

export const RESERVE_SH = `awk '
    /^(MemTotal|MemAvailable|SwapTotal|SwapFree|Zswap|Zswapped|Active\\(file\\)|Inactive\\(file\\)|KReclaimable):/ { print; next }
    function done() { if (managed > 0) { kept = high + most; reserve += (kept < managed ? kept : managed) + pages; low += lows } managed = pages = 0 }
    $1 == "count:" { pages += $2 }
    /^Node/ { done() }
    $1 == "low" { lows = $2 }
    $1 == "high" { high = $2 }
    $1 == "managed" { managed = $2 }
    $1 == "protection:" { most = 0; gsub(/[(),]/, " "); for (i = 2; i <= NF; i++) if ($i > most) most = $i }
    END { done(); print "reserve", reserve * page, low * page }' page="$page" /proc/meminfo /proc/zoneinfo 2>/dev/null
`;

/** @type {number} samples a history keeps: 90 s at the loop's 2 s beat */
export const HISTORY_MAX = 45;

/** @type {number} seconds between two samples of a history */
export const HISTORY_PERIOD = 2;

export function performanceLine({ cpu = NaN, busiest = NaN, memory = NaN, gpu = NaN, temp = 0, limit = 0 } = {}) {
    if (limit >= 70 && limit <= 125 && temp >= limit - 10)
        return "CPU at " + temp + "° · thermal limit " + limit + "°";
    if (memory >= 0.9 && memory <= 1)
        return Math.round(memory * 100) + "% of memory in use · check apps in Activity";
    if (cpu >= 0.85 && cpu <= 1)
        return "CPU " + Math.round(cpu * 100) + "% busy · check apps in Activity";
    if (gpu >= 0.9 && gpu <= 1)
        return "GPU " + Math.round(gpu * 100) + "% busy · check graphics activity";
    if (busiest >= 0.95 && busiest <= 1 && cpu >= 0 && cpu < 0.85)
        return "Busiest thread " + Math.round(busiest * 100) + "% · CPU overall " + Math.round(cpu * 100) + "%";
    return "";
}

/** @type {number[]} the percent ceilings a curve may take */
export const CEILING_STEPS = [5, 10, 15, 20, 30, 40, 50, 75, 100];

/**
 * sh that defines `io`: one line each for the network and the disks, both counters since boot. `net` sums the
 * interfaces traffic really crosses (not loopback, and not the container links and bridges whose packets the
 * real interface carries again); `disk` sums whole disks in 512-byte sectors (not partitions, device-mapper,
 * loop or zram devices, which a whole disk already counts or which never touch one). `NETDEV` and `DISKSTATS`
 * point it at other files.
 * @type {string}
 */
export const IO_SH = `
io() {
    awk -v nd="\${NETDEV:-/proc/net/dev}" -v ds="\${DISKSTATS:-/proc/diskstats}" 'BEGIN {
        n = 0
        while ((getline l < nd) > 0) {
            if (++n <= 2 || !(i = index(l, ":"))) continue
            name = substr(l, 1, i - 1); gsub(/ /, "", name)
            if (name == "lo" || name ~ /^(veth|docker|br-|virbr|cni|flannel)/) continue
            split(substr(l, i + 1), v, " "); rx += v[1]; tx += v[9]
        }
        while ((getline l < ds) > 0) {
            split(l, v, " ")
            if (v[3] ~ /^(nvme[0-9]+n[0-9]+|sd[a-z]+|vd[a-z]+|xvd[a-z]+|mmcblk[0-9]+)$/) { rd += v[6]; wr += v[10] }
        }
        printf "net %.0f %.0f\\ndisk %.0f %.0f\\n", rx, tx, rd, wr
    }'
}
`;

/** @type {number} bytes in one /proc/diskstats sector, whatever the disk's own sector size */
export const SECTOR = 512;

/**
 * A history with one more sample, the oldest dropped past `max`. A sample that is not a number is not kept.
 * @param {number[] | null | undefined} arr
 * @param {number} val
 * @param {number} [max]
 * @returns {number[]}
 */
export function pushHistory(arr, val, max = HISTORY_MAX) {
    const base = Array.isArray(arr) ? arr : [];
    const keep = Math.max(1, Math.trunc(max) || 1);
    const v = Number(val);
    if (!Number.isFinite(v)) return base.slice(Math.max(0, base.length - keep));
    const out = base.slice(Math.max(0, base.length - keep + 1));
    out.push(v);
    return out;
}

/**
 * @param {number[]} series
 * @returns {number} the largest finite sample, 0 for none
 */
function peak(series) {
    let max = 0;
    for (const v of Array.isArray(series) ? series : []) if (Number.isFinite(v) && v > max) max = v;
    return max;
}

/**
 * The top of a percent curve: a quarter above its peak, rounded up to the next step, so a calm 4 % fills its band
 * and the scale holds still while the line moves.
 * @param {number[]} series percent
 * @param {number[]} [steps]
 * @returns {number}
 */
export function steppedCeiling(series, steps = CEILING_STEPS) {
    const want = peak(series) * 1.25;
    for (const s of steps) if (want <= s) return s;
    return steps[steps.length - 1];
}

/**
 * The top of a byte-rate curve: a quarter above its peak, rounded up to 1, 2, 2.5 or 5 of a power of ten, never
 * under 1 kB/s (a quiet link stays a flat line, not noise blown up).
 * @param {number[]} series bytes per second
 * @returns {number}
 */
export function rateCeiling(series) {
    const want = Math.max(1000, peak(series) * 1.25);
    const base = Math.pow(10, Math.floor(Math.log10(want)));
    for (const n of [1, 2, 2.5, 5, 10]) if (want <= n * base * (1 + 1e-9)) return n * base;
    return 10 * base;
}

/**
 * The band a temperature curve spans: its own low and high in whole degrees, at least ten apart around their
 * middle, so a six-degree climb shows its shape without filling the band with noise.
 * @param {number[]} series °C
 * @returns {[number, number]}
 */
export function tempWindow(series) {
    const v = (Array.isArray(series) ? series : []).filter(t => Number.isFinite(t) && t > 0);
    if (!v.length) return [0, 10];
    let lo = Math.floor(Math.min(...v)), hi = Math.ceil(Math.max(...v));
    if (hi - lo < 10) {
        const mid = (lo + hi) / 2;
        lo = Math.floor(mid - 5);
        hi = lo + 10;
    }
    if (lo < 0) { hi -= lo; lo = 0; }
    return [lo, hi];
}

/**
 * Per second between two readings of a counter; 0 without an earlier reading, time, or when the counter went
 * back (it wrapped, or the device went away and came back).
 * @param {number | null | undefined} prev
 * @param {number} next
 * @param {number} dtSec
 * @returns {number}
 */
export function rateDelta(prev, next, dtSec) {
    if (prev === null || prev === undefined || !(dtSec > 0)) return 0;
    const a = Number(prev), b = Number(next);
    if (!Number.isFinite(a) || !Number.isFinite(b) || b < a) return 0;
    return (b - a) / dtSec;
}

const RATE_UNITS = ["B/s", "kB/s", "MB/s", "GB/s", "TB/s"];

/**
 * A byte rate as people read it, decimal like every size in kuwai: "0 B/s", "14 kB/s", "12.4 MB/s", "1.2 GB/s".
 * @param {number} bytesPerSec
 * @returns {string}
 */
export function formatRate(bytesPerSec) {
    let v = Number(bytesPerSec);
    if (!Number.isFinite(v) || v < 1) return "0 B/s";
    let i = 0;
    while (i < RATE_UNITS.length - 1 && v >= 999.5) { v /= 1000; i++; }
    if (i === 0) return Math.round(v) + " B/s";
    const digits = (i === 1 ? v < 10 : v < 99.95) ? 1 : 0;
    return v.toFixed(digits).replace(/\.0$/, "") + " " + RATE_UNITS[i];
}

/**
 * The sample under a point of a curve whose newest sample sits at the right edge and whose samples are `slots`
 * apart across `width` (fewer samples than slots fill from the right). -1 when there is none.
 * @param {number} x
 * @param {number} width
 * @param {number} len samples in the history
 * @param {number} [slots] places across the width, at least `len`
 * @returns {number} index into the history
 */
export function sampleAt(x, width, len, slots = len) {
    if (!(len > 0) || !(width > 0)) return -1;
    const places = Math.max(len, Math.trunc(slots) || len);
    if (places === 1) return 0;
    const slot = Math.round(Math.max(0, Math.min(1, x / width)) * (places - 1));
    return Math.max(0, Math.min(len - 1, slot - (places - len)));
}

/**
 * How long ago a sample was: "now", "12 s ago", "1m 10s ago", "2m ago".
 * @param {number} stepsBack samples before the newest
 * @param {number} [periodSec]
 * @returns {string}
 */
export function agoText(stepsBack, periodSec = HISTORY_PERIOD) {
    const s = Math.round(Math.max(0, Number(stepsBack) || 0) * Math.max(0, Number(periodSec) || 0));
    if (s === 0) return "now";
    if (s < 60) return s + " s ago";
    const m = Math.floor(s / 60), r = s % 60;
    return r ? m + "m " + r + "s ago" : m + "m ago";
}

/**
 * sh that opens the fullest system monitor installed: Mission Center (its package or its Flatpak), btop in kitty,
 * the desktop's own monitor, else top in kitty. Run through Apps.run so it outlives a shell restart.
 * @type {string}
 */
export const MONITOR_SH = `
command -v missioncenter >/dev/null 2>&1 && exec missioncenter
for f in /var/lib/flatpak/exports/bin/io.missioncenter.MissionCenter "$HOME/.local/share/flatpak/exports/bin/io.missioncenter.MissionCenter"; do
    [ -x "$f" ] && exec "$f"
done
if command -v kitty >/dev/null 2>&1; then
    command -v btop >/dev/null 2>&1 && exec kitty --class kuwai-monitor -e btop
fi
command -v gnome-system-monitor >/dev/null 2>&1 && exec gnome-system-monitor
command -v plasma-systemmonitor >/dev/null 2>&1 && exec plasma-systemmonitor
command -v kitty >/dev/null 2>&1 && exec kitty --class kuwai-monitor -e top
exit 1
`;

/** @param {unknown} text @returns {string} the app doing the most work, when it does at least a core's worth and a third of all of it */
export function busiest(text) {
    /** @type {unknown} */
    let units = null;
    try { units = JSON.parse(String(text || "")).units; } catch (e) { return ""; }
    if (!Array.isArray(units)) return "";
    let all = 0, most = 0, name = "";
    for (const u of units) {
        const cpu = Number(u && u.cpu) || 0;
        all += cpu;
        if (cpu > most) { most = cpu; name = String(u.label || ""); }
    }
    return most >= 100 && most >= all / 3 ? name : "";
}
