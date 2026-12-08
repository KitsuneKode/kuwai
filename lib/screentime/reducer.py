"""Deterministic Screen Time interval reducer with monotonic, presence, agent-provider, and sleep-gap invariants."""
from dataclasses import dataclass

from .identity import is_transient, normalize_agent_provider

SWITCH_MIN_US = 3_000_000
SLEEP_DRIFT_THRESHOLD_US = 5_000_000


@dataclass(frozen=True)
class ClosedSegment:
    app_key: str
    start_us: int
    end_us: int
    end_reason: str


@dataclass(frozen=True)
class ClosedStateSpan:
    state: str
    start_us: int
    end_us: int


@dataclass(frozen=True)
class StateReclassify:
    from_state: str
    to_state: str
    start_us: int
    end_us: int


@dataclass(frozen=True)
class ClosedAgentSpan:
    provider: str
    start_us: int
    end_us: int


@dataclass(frozen=True)
class CoverageGap:
    start_utc_us: int
    end_utc_us: int
    reason: str


@dataclass(frozen=True)
class OpenSpan:
    app_key: str
    start_us: int
    confirmed_through_us: int


@dataclass(frozen=True)
class Candidate:
    app_key: str
    since_us: int
    reason: str


class ScreenTimeReducer:
    """Turns focus, presence, lock, display, sleep, and agent edges into non-overlapping segments."""

    def __init__(self, *, idle_grace_us=180_000_000):
        self.idle_grace_us = int(idle_grace_us)
        self.addr_to_app = {}
        self.focused_addr = None
        self.focused_app = None
        self.behind_app = None
        self.watching_app = None
        self.candidate = None
        self.pending_addr = None
        self.idle = False
        self.locked = False
        self.display_off = False
        self.session_active = True
        self.sleeping = False
        self.paused = False
        self.open_span = None
        self.last_mono_us = None
        self.last_boottime_us = None
        self.last_utc_us = None
        self.last_committed_app = None
        self.switch_count = 0
        self.pickup_count = 0
        self._pending_switches = 0
        self._pending_pickups = 0
        self._state_name = None
        self._state_start_us = None
        self._state_run_start_us = None
        self._state_spans = []
        self._state_reclassify = []
        self._agent_active = False
        self._agent_start_us = None
        self._agent_providers = {}
        self._agent_spans = []

    def present(self):
        return (
            not self.locked
            and not self.display_off
            and self.session_active
            and not self.sleeping
            and not self.paused
        )

    def target_app(self):
        if not self.present():
            return None
        if self.idle:
            return self.watching_app or None
        return self.focused_app or None

    def eligible(self):
        return bool(self.target_app())

    def current_state(self):
        if self.sleeping:
            return "sleep"
        if self.paused:
            return "paused"
        if self.locked or not self.session_active:
            return "locked"
        if self.display_off or (self.idle and not self.watching_app):
            return "idle"
        if self.target_app():
            return "active"
        return "desktop"

    def _transition_state(self, mono_us):
        nxt = self.current_state()
        if self._state_name is None:
            self._state_name = nxt
            self._state_start_us = mono_us
            self._state_run_start_us = mono_us
            return
        if nxt == self._state_name:
            return
        if self._state_start_us is not None and mono_us > self._state_start_us:
            self._state_spans.append(ClosedStateSpan(self._state_name, self._state_start_us, mono_us))
        if nxt == "active" and self._state_name in ("idle", "locked", "sleep"):
            self.pickup_count += 1
            self._pending_pickups += 1
        self._state_name = nxt
        self._state_start_us = mono_us
        self._state_run_start_us = mono_us

    def set_agent_active(self, active, mono_us, providers=None):
        norm_provs = set()
        if providers:
            for p in providers:
                if p:
                    norm_provs.add(normalize_agent_provider(p))
        flag = bool(active) or bool(norm_provs)

        for prev_p in list(self._agent_providers.keys()):
            if not flag or prev_p not in norm_provs:
                st = self._agent_providers.pop(prev_p)
                if mono_us > st:
                    self._agent_spans.append(ClosedAgentSpan(prev_p, st, mono_us))
        if flag:
            for p in norm_provs:
                if p not in self._agent_providers:
                    self._agent_providers[p] = mono_us

        if flag == self._agent_active:
            return
        if self._agent_active and self._agent_start_us is not None and mono_us > self._agent_start_us:
            self._state_spans.append(ClosedStateSpan("agent", self._agent_start_us, mono_us))
            self._agent_start_us = None
        self._agent_active = flag
        if flag:
            self._agent_start_us = mono_us

    def checkpoint_states(self, mono_us):
        if self._state_name is not None and self._state_start_us is not None and mono_us > self._state_start_us:
            self._state_spans.append(ClosedStateSpan(self._state_name, self._state_start_us, mono_us))
            self._state_start_us = mono_us
        if self._agent_active and self._agent_start_us is not None and mono_us > self._agent_start_us:
            self._state_spans.append(ClosedStateSpan("agent", self._agent_start_us, mono_us))
            self._agent_start_us = mono_us
        for p, st in list(self._agent_providers.items()):
            if mono_us > st:
                self._agent_spans.append(ClosedAgentSpan(p, st, mono_us))
                self._agent_providers[p] = mono_us

    def drain_state_spans(self):
        out = list(self._state_spans)
        self._state_spans.clear()
        return out

    def drain_state_reclassifications(self):
        out = list(self._state_reclassify)
        self._state_reclassify.clear()
        return out

    def drain_agent_spans(self):
        out = list(self._agent_spans)
        self._agent_spans.clear()
        return out

    def drain_metrics(self):
        out = (self._pending_switches, self._pending_pickups)
        self._pending_switches = 0
        self._pending_pickups = 0
        return out

    def _check_sleep_jump(self, mono_us, boottime_us, utc_us):
        closed = []
        gaps = []
        if (
            boottime_us is not None
            and self.last_boottime_us is not None
            and self.last_mono_us is not None
            and not self.sleeping
        ):
            prev_offset = self.last_boottime_us - self.last_mono_us
            cur_offset = boottime_us - mono_us
            drift = cur_offset - prev_offset
            if drift >= SLEEP_DRIFT_THRESHOLD_US:
                closed.extend(self._settle(self.last_mono_us))
                self.candidate = None
                if self.open_span is not None:
                    end_us = self.open_span.confirmed_through_us
                    if end_us > self.open_span.start_us:
                        closed.append(ClosedSegment(self.open_span.app_key, self.open_span.start_us, end_us, "unobserved_sleep"))
                    self.open_span = None
                if self._state_name is not None and self._state_start_us is not None and self.last_mono_us > self._state_start_us:
                    self._state_spans.append(ClosedStateSpan(self._state_name, self._state_start_us, self.last_mono_us))
                self._state_start_us = mono_us
                self._state_run_start_us = mono_us
                if self._agent_active and self._agent_start_us is not None:
                    if self.last_mono_us > self._agent_start_us:
                        self._state_spans.append(ClosedStateSpan("agent", self._agent_start_us, self.last_mono_us))
                    self._agent_start_us = mono_us
                for p, st in list(self._agent_providers.items()):
                    if self.last_mono_us > st:
                        self._agent_spans.append(ClosedAgentSpan(p, st, self.last_mono_us))
                    self._agent_providers[p] = mono_us
                if self.last_utc_us is not None and utc_us >= self.last_utc_us:
                    gaps.append(CoverageGap(self.last_utc_us, utc_us, "unobserved_sleep"))
        self.last_mono_us = mono_us
        if boottime_us is not None:
            self.last_boottime_us = boottime_us
        if utc_us is not None:
            self.last_utc_us = utc_us
        return closed, gaps

    def _close_open(self, mono_us, reason, *, exact_end=False):
        if self.open_span is None:
            return []
        span = self.open_span
        self.open_span = None
        end_us = mono_us if exact_end else max(mono_us, span.confirmed_through_us)
        if end_us <= span.start_us:
            return []
        dur = end_us - span.start_us
        if dur >= SWITCH_MIN_US:
            if self.last_committed_app is not None and self.last_committed_app != span.app_key:
                self.switch_count += 1
                self._pending_switches += 1
            self.last_committed_app = span.app_key
        return [ClosedSegment(span.app_key, span.start_us, end_us, reason)]

    def _settle(self, mono_us):
        cand = self.candidate
        if cand is None or mono_us - cand.since_us < SWITCH_MIN_US:
            return []
        self.candidate = None
        out = []
        if self.open_span is not None:
            out = self._close_open(cand.since_us, cand.reason, exact_end=True)
        if cand.app_key:
            self.open_span = OpenSpan(cand.app_key, cand.since_us, mono_us)
        return out

    def _hard_end(self, mono_us, reason, *, exact_end=False):
        out = self._settle(mono_us)
        self.candidate = None
        out.extend(self._close_open(mono_us, reason, exact_end=exact_end))
        return out

    def _reconcile(self, mono_us, reason):
        self._transition_state(mono_us)
        tgt = self.target_app()
        if not self.present() or (self.idle and not tgt):
            return self._hard_end(mono_us, reason)
        out = self._settle(mono_us)
        if self.open_span is None:
            self.candidate = None
            if tgt:
                self.open_span = OpenSpan(tgt, mono_us, mono_us)
            return out
        if self.open_span.app_key == tgt:
            self.candidate = None
        elif self.candidate is None or self.candidate.app_key != (tgt or ""):
            self.candidate = Candidate(tgt or "", mono_us, reason)
        if mono_us > self.open_span.confirmed_through_us:
            self.open_span = OpenSpan(self.open_span.app_key, self.open_span.start_us, mono_us)
        return out

    def _focus_target(self, key):
        if key and is_transient(key):
            return self.behind_app
        self.behind_app = key or None
        return key

    def open_window(self, address, app_key, mono_us, utc_us=None, boottime_us=None):
        closed, gaps = self._check_sleep_jump(mono_us, boottime_us, utc_us)
        addr = normalize_addr(address)
        prev_key = self.addr_to_app.get(addr) if addr else None
        if addr:
            self.addr_to_app[addr] = app_key
        if addr and addr == self.pending_addr:
            self.pending_addr = None
            self.focused_addr = addr
            self.focused_app = self._focus_target(app_key)
            closed.extend(self._reconcile(mono_us, "focus"))
        elif addr and addr == self.focused_addr and app_key != prev_key:
            self.focused_app = self._focus_target(app_key)
            closed.extend(self._reconcile(mono_us, "class_change"))
        return closed, gaps

    def close_window(self, address, mono_us, utc_us=None, boottime_us=None):
        closed, gaps = self._check_sleep_jump(mono_us, boottime_us, utc_us)
        addr = normalize_addr(address)
        key = self.addr_to_app.pop(addr, None)
        if addr and addr == self.pending_addr:
            self.pending_addr = None
        if addr and addr == self.focused_addr:
            if not is_transient(key):
                self.behind_app = None
            self.focused_addr = None
            self.focused_app = None
            closed.extend(self._reconcile(mono_us, "window_closed"))
        return closed, gaps

    def focus_window(self, address, app_key, mono_us, utc_us=None, boottime_us=None):
        closed, gaps = self._check_sleep_jump(mono_us, boottime_us, utc_us)
        addr = normalize_addr(address)
        if not addr:
            self.focused_addr = None
            self.focused_app = None
            self.pending_addr = None
            closed.extend(self._reconcile(mono_us, "empty_focus"))
            return closed, gaps
        if app_key:
            self.addr_to_app[addr] = app_key
        resolved = app_key or self.addr_to_app.get(addr)
        self.focused_addr = addr
        if resolved:
            self.pending_addr = None
            self.focused_app = self._focus_target(resolved)
            closed.extend(self._reconcile(mono_us, "focus"))
        else:
            self.pending_addr = addr
            self.focused_app = None
            closed.extend(self._reconcile(mono_us, "pending_focus"))
        return closed, gaps

    def set_watching(self, app_key, mono_us, utc_us=None, boottime_us=None):
        closed, gaps = self._check_sleep_jump(mono_us, boottime_us, utc_us)
        nxt = app_key or None
        if nxt == self.watching_app:
            return closed, gaps
        self.watching_app = nxt
        closed.extend(self._reconcile(mono_us, "watching" if nxt else "watching_cleared"))
        return closed, gaps

    def set_gate(self, name, value, mono_us, utc_us=None, boottime_us=None, *, backdate_us=0):
        closed, gaps = self._check_sleep_jump(mono_us, boottime_us, utc_us)
        prev = getattr(self, name, False)
        val = bool(value)
        setattr(self, name, val)
        reason = name if val else f"{name}_cleared"
        if name == "session_active" and not val:
            reason = "session_inactive"
        if name == "paused" and val and not prev:
            self.set_agent_active(False, mono_us, [])
        if name in ("idle", "locked") and val and not prev and backdate_us > 0:
            raw_back = max(0, mono_us - int(backdate_us))
            if self.open_span is not None:
                raw_back = max(self.open_span.start_us, raw_back)
            tgt = self.target_app()
            closed.extend(self._settle(raw_back))
            self.candidate = None
            if self.open_span is None or self.open_span.app_key != tgt:
                closed.extend(self._close_open(raw_back, reason, exact_end=True))
                if tgt:
                    self.open_span = OpenSpan(tgt, raw_back, mono_us)
            eff_state = max(self._state_start_us, raw_back) if self._state_start_us is not None else raw_back
            prev_state = self._state_name
            next_state = self.current_state()
            if prev_state == "active" and next_state in ("idle", "locked") and self._state_start_us is not None:
                moved_from = max(raw_back, self._state_run_start_us if self._state_run_start_us is not None else raw_back)
                if moved_from < self._state_start_us:
                    self._state_reclassify.append(StateReclassify("active", next_state, moved_from, self._state_start_us))
            self._transition_state(eff_state)
            return closed, gaps
        closed.extend(self._reconcile(mono_us, reason))
        return closed, gaps

    def prepare_for_sleep(self, sleeping, mono_us, utc_us=None, boottime_us=None):
        if sleeping:
            closed, gaps = self._check_sleep_jump(mono_us, boottime_us, utc_us)
            self.set_agent_active(False, mono_us, [])
            self.sleeping = True
            self._transition_state(mono_us)
            closed.extend(self._hard_end(mono_us, "sleep"))
            self.checkpoint_states(mono_us)
            return closed, gaps
        self.last_mono_us = mono_us
        if boottime_us is not None:
            self.last_boottime_us = boottime_us
        if utc_us is not None:
            self.last_utc_us = utc_us
        self.sleeping = False
        return self._reconcile(mono_us, "wake"), []

    def heartbeat(self, mono_us, utc_us=None, boottime_us=None):
        closed, gaps = self._check_sleep_jump(mono_us, boottime_us, utc_us)
        closed.extend(self._settle(mono_us))
        if self.open_span is None and self.candidate is None and self.eligible():
            self.open_span = OpenSpan(self.target_app(), mono_us, mono_us)
        elif self.open_span is not None and mono_us > self.open_span.confirmed_through_us:
            self.open_span = OpenSpan(self.open_span.app_key, self.open_span.start_us, mono_us)
        self.checkpoint_states(mono_us)
        return closed, gaps

    def resync(self, addr_map, focused_addr, mono_us, utc_us=None, boottime_us=None):
        closed, gaps = self._check_sleep_jump(mono_us, boottime_us, utc_us)
        self.addr_to_app = {normalize_addr(k): v for k, v in (addr_map or {}).items() if normalize_addr(k) and v}
        addr = normalize_addr(focused_addr)
        self.pending_addr = None
        if addr and addr in self.addr_to_app:
            self.focused_addr = addr
            self.focused_app = self._focus_target(self.addr_to_app[addr])
        else:
            self.focused_addr = None
            self.focused_app = None
        closed.extend(self._reconcile(mono_us, "resync"))
        return closed, gaps

    def flush(self, mono_us, reason="shutdown"):
        self.checkpoint_states(mono_us)
        return self._hard_end(mono_us, reason)


def normalize_addr(address):
    s = str(address or "").strip().lower()
    if s.startswith("0x"):
        s = s[2:]
    s = s.lstrip("0")
    return s
