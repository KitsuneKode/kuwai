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
