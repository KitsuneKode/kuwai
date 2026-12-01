"""Deterministic Screen Time interval reducer with monotonic and sleep-gap invariants."""
from dataclasses import dataclass

SWITCH_MIN_US = 3_000_000
SLEEP_DRIFT_THRESHOLD_US = 5_000_000


@dataclass(frozen=True)
class ClosedSegment:
    app_key: str
    start_us: int
    end_us: int
    end_reason: str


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


class ScreenTimeReducer:
    """Turns focus, presence, lock, display, and sleep edges into non-overlapping segments."""

    def __init__(self, *, idle_grace_us=180_000_000):
        self.idle_grace_us = int(idle_grace_us)
        self.addr_to_app = {}
        self.focused_addr = None
        self.focused_app = None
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

    def eligible(self):
        return (
            not self.idle
            and not self.locked
            and not self.display_off
            and self.session_active
            and not self.sleeping
            and not self.paused
            and bool(self.focused_app)
        )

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
                if self.open_span is not None:
                    end_us = self.open_span.confirmed_through_us
                    if end_us > self.open_span.start_us:
                        closed.append(ClosedSegment(self.open_span.app_key, self.open_span.start_us, end_us, "unobserved_sleep"))
                    self.open_span = None
                if self.last_utc_us is not None and utc_us >= self.last_utc_us:
                    gaps.append(CoverageGap(self.last_utc_us, utc_us, "unobserved_sleep"))
        self.last_mono_us = mono_us
        if boottime_us is not None:
            self.last_boottime_us = boottime_us
        if utc_us is not None:
            self.last_utc_us = utc_us
        return closed, gaps

    def _close_open(self, mono_us, reason):
        if self.open_span is None:
            return []
        span = self.open_span
        self.open_span = None
        end_us = max(mono_us, span.confirmed_through_us)
        if end_us <= span.start_us:
            return []
        dur = end_us - span.start_us
        if dur >= SWITCH_MIN_US:
            if self.last_committed_app is not None and self.last_committed_app != span.app_key:
                self.switch_count += 1
            self.last_committed_app = span.app_key
        return [ClosedSegment(span.app_key, span.start_us, end_us, reason)]

    def _reconcile(self, mono_us, reason):
        if not self.eligible():
            return self._close_open(mono_us, reason)
        if self.open_span is None:
            self.open_span = OpenSpan(self.focused_app, mono_us, mono_us)
            return []
        if self.open_span.app_key == self.focused_app:
            if mono_us > self.open_span.confirmed_through_us:
                self.open_span = OpenSpan(self.open_span.app_key, self.open_span.start_us, mono_us)
            return []
        out = self._close_open(mono_us, reason)
        self.open_span = OpenSpan(self.focused_app, mono_us, mono_us)
        return out

    def open_window(self, address, app_key, mono_us, utc_us=None, boottime_us=None):
        closed, gaps = self._check_sleep_jump(mono_us, boottime_us, utc_us)
        addr = normalize_addr(address)
        if addr:
            self.addr_to_app[addr] = app_key
        if addr and addr == self.pending_addr:
            self.pending_addr = None
            self.focused_addr = addr
            self.focused_app = app_key
            closed.extend(self._reconcile(mono_us, "focus"))
        elif addr and addr == self.focused_addr and app_key != self.focused_app:
            self.focused_app = app_key
            closed.extend(self._reconcile(mono_us, "class_change"))
        return closed, gaps

    def close_window(self, address, mono_us, utc_us=None, boottime_us=None):
        closed, gaps = self._check_sleep_jump(mono_us, boottime_us, utc_us)
        addr = normalize_addr(address)
        self.addr_to_app.pop(addr, None)
        if addr and addr == self.pending_addr:
            self.pending_addr = None
        if addr and addr == self.focused_addr:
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
            self.focused_app = resolved
            closed.extend(self._reconcile(mono_us, "focus"))
        else:
            self.pending_addr = addr
            self.focused_app = None
            closed.extend(self._reconcile(mono_us, "pending_focus"))
        return closed, gaps

    def set_gate(self, name, value, mono_us, utc_us=None, boottime_us=None):
        closed, gaps = self._check_sleep_jump(mono_us, boottime_us, utc_us)
        setattr(self, name, bool(value))
        reason = name if value else f"{name}_cleared"
        if name == "session_active" and not value:
            reason = "session_inactive"
        closed.extend(self._reconcile(mono_us, reason))
        return closed, gaps

    def prepare_for_sleep(self, sleeping, mono_us, utc_us=None, boottime_us=None):
        if sleeping:
            closed, gaps = self._check_sleep_jump(mono_us, boottime_us, utc_us)
            self.sleeping = True
            closed.extend(self._close_open(mono_us, "sleep"))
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
        if self.open_span is not None and mono_us > self.open_span.confirmed_through_us:
            self.open_span = OpenSpan(self.open_span.app_key, self.open_span.start_us, mono_us)
        return closed, gaps

    def resync(self, addr_map, focused_addr, mono_us, utc_us=None, boottime_us=None):
        closed, gaps = self._check_sleep_jump(mono_us, boottime_us, utc_us)
        self.addr_to_app = {normalize_addr(k): v for k, v in (addr_map or {}).items() if normalize_addr(k) and v}
        addr = normalize_addr(focused_addr)
        self.pending_addr = None
        if addr and addr in self.addr_to_app:
            self.focused_addr = addr
            self.focused_app = self.addr_to_app[addr]
        else:
            self.focused_addr = None
            self.focused_app = None
        closed.extend(self._reconcile(mono_us, "resync"))
        return closed, gaps

    def flush(self, mono_us, reason="shutdown"):
        return self._close_open(mono_us, reason)


def normalize_addr(address):
    s = str(address or "").strip().lower()
    if s.startswith("0x"):
        s = s[2:]
    s = s.lstrip("0")
    return s
