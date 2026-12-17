const month = 43200;
const horizon = 45 * 86400000;
const credits = n => Number.isFinite(Number(n)) ? Math.max(0, Number(n)) : 0;
const format = n => n.toLocaleString("en-US", { maximumFractionDigits: n < 10 ? 1 : 0 });
const creditish = x => !!x && (x.resourceType === "CREDIT" || /credit|invocation/i.test(String(x.unit || "")));

function timestamp(value) {
  if (value === null || value === undefined || value === "" || typeof value === "boolean") return null;
  const n = Number(value);
  if (Number.isFinite(n)) return n > 0 ? (n > 1e12 ? n : n * 1000) : null;
  const ms = Date.parse(String(value));
  return Number.isFinite(ms) && ms > 0 ? ms : null;
}

function breakdown(list) {
  const all = (Array.isArray(list) ? list : list ? [list] : []).filter(x => x && typeof x === "object");
  const credit = all.find(x => x.resourceType === "CREDIT") ?? all.find(creditish);
  if (credit) return credit;
  return all.length === 1 && !all[0].resourceType && !all[0].unit ? all[0] : null;
}

function planName(title) {
  const suffix = String(title || "").trim().replace(/^kiro\b/i, "").trim();
  return suffix.toLowerCase().replace(/\b[a-z]/g, c => c.toUpperCase()) || null;
}

function pool(id, label, data, resetsAt, start) {
  const limit = credits(data.usageLimitWithPrecision ?? data.usageLimit);
  const spent = credits(data.currentUsageWithPrecision ?? data.currentUsage);
  const durationMins = start && resetsAt > start ? (resetsAt - start) / 60000 : month;
  return {
    limit, spent, left: Math.max(0, limit - spent),
    window: { id, label, kind: "monthly", used: limit ? Math.min(100, spent / limit * 100) : 0, resetsAt, durationMins },
  };
}

export function shapeKiroUsage(payload, profileMeta = {}, nowMs = Date.now()) {
  const item = breakdown(payload?.usageBreakdownList ?? payload?.usageBreakdown);
  if (!item) return null;
  const base = pool("kiro:monthly", "Monthly", item, timestamp(item.nextDateReset ?? payload.nextDateReset));
  const bonuses = Array.isArray(item.bonuses) ? item.bonuses.slice() : [];
  const trial = item.freeTrialInfo;
  if (trial?.freeTrialStatus === "ACTIVE" && credits(trial.usageLimitWithPrecision ?? trial.usageLimit)) {
    bonuses.push({ ...trial, status: "ACTIVE", bonusCode: "free-trial", displayName: "Trial credits",
      expiresAt: trial.freeTrialExpiry ?? trial.expiresAt, redeemedAt: trial.freeTrialStart ?? trial.redeemedAt });
  }

  const visible = [];
  const remaining = { bonus: null, monthly: base.limit ? base.left : null, trial: null };
  const ids = new Set();
  for (const [i, b] of bonuses.entries()) {
    if (b?.status !== "ACTIVE") continue;
    const name = String(b.displayName || "").trim().replace(/\s+/g, " ");
    const first = "bonus:" + (b.bonusCode || name || i);
    const id = ids.has(first) ? first + ":" + i : first;
    ids.add(id);
    const p = pool(id, name || "Bonus", b, timestamp(b.expiresAt), timestamp(b.redeemedAt));
    if (!p.limit || (p.window.resetsAt && p.window.resetsAt <= nowMs)) continue;
    const kind = /trial/i.test(b.bonusType || "") || /\btrial\b/i.test(name) ? "trial" : "bonus";
    remaining[kind] = (remaining[kind] ?? 0) + p.left;
    if (p.spent || (p.window.resetsAt && p.window.resetsAt - nowMs <= horizon)) visible.push(p);
  }
  visible.sort((a, b) => (a.window.resetsAt ?? Infinity) - (b.window.resetsAt ?? Infinity));
  const lead = visible.find(p => p.limit > base.limit && p.window.resetsAt);
  const windows = [];
  if (lead) windows.push(lead.window);
  if (base.limit) windows.push(base.window);
  for (const p of visible) if (p !== lead) windows.push(p.window);
  if (!windows.length) return null;

  const parts = Object.entries(remaining).filter(([, n]) => n !== null).map(([k, n]) => format(n) + " " + k);
  const charge = credits(item.overageCharges);
  return {
    key: profileMeta.key || "kiro:1", driver: "kiro", name: profileMeta.name || "Kiro", email: null,
    plan: planName(payload.subscriptionInfo?.subscriptionTitle),
    note: parts.join(" · ") + " left" + (charge ? " · $" + charge.toFixed(2) + " overage" : ""),
    credits: 0, checkedAt: nowMs, windows,
  };
}
