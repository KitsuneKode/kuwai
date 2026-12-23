import asyncio
import json
import threading

import pytest

from common import act, owner_desk
import kuwai_kuu as kuu


def rig(path, decision="approved", lease=True):
    hy, ex, _ = owner_desk(path)
    if lease:
        act.grant_lease(ex.store, kuu.PRINCIPAL, 60, hy.wall_ms())
    hy.ui_controls = [dict(panel="settings", role="switch", ref="settings/seconds", name="Show seconds",
                           actions=["toggle", "set"], value=False)]
    log, calls = [], []
    ipc = hy.ipc
    waiting, release = threading.Event(), threading.Event()

    def broker(service, method, data):
        if service != "actConfirm":
            return ipc(service, method, data)
        calls.append(method)
        if method == "submit":
            proposal = json.loads(data)
            assert proposal["principal"] == kuu.PRINCIPAL and proposal["action"] == "ui.set"
            assert proposal["steps"] == [dict(ref="settings/seconds", panel="settings", action="set", value=True)]
            return True, '{"ok":true,"id":"nonce"}'
        assert data == "nonce"
        if method == "poll":
            if decision in ("slow", "pending"):
                waiting.set()
                assert release.wait(3)
            if decision == "changed":
                hy.ui_controls[0]["ref"] = "settings/different"
            if decision == "revoked":
                act.revoke_leases(ex.store, hy.wall_ms())
            if decision == "denied":
                return True, '{"status":"denied","error":"denied"}'
            if decision == "pending":
                return True, '{"status":"pending"}'
            return True, '{"status":"approved"}'
        if method == "withdraw":
            return True, "true"
        assert method == "execute"
        if decision != "no-effect":
            hy.ui_controls[0]["value"] = True
        return True, '{"ok":true,"done":1,"results":[{"ref":"settings/seconds","action":"set"}],"changed":[],"etag":"next"}'

    hy.ipc = broker
    return kuu.Session(ex, log.append, settings=True), hy, log, calls, waiting, release


async def say(session, words):
    session.say(words)
    await session.foreground
    if session.writer:
        await session.writer


@pytest.mark.parametrize("decision", ["approved", "denied", "changed", "revoked", "no-effect"])
def test_settings_receipt_is_based_on_readback(tmp_path, decision):
    session, hy, log, calls, _, _ = rig(tmp_path, decision)

    async def play():
        await say(session, "list settings")
        assert log[-1]["line"] == "Show seconds off"
        await say(session, "turn on show seconds")
        assert calls[:2] == ["submit", "poll"]
        assert ("execute" in calls) == (decision in ("approved", "no-effect"))
        assert (log[-1]["status"] == "verified") == (decision == "approved")
        assert hy.ui_controls[0]["value"] == (decision == "approved")
        if decision == "approved":
            await say(session, "set show seconds on")
            assert calls.count("submit") == 1
        await session.close()

    asyncio.run(play())


@pytest.mark.parametrize("decision", ["slow", "pending"])
def test_interrupt_waiting_or_approved_switch(tmp_path, decision):
    session, hy, log, calls, waiting, release = rig(tmp_path, decision)

    async def play():
        session.say("turn show seconds on")
        await session.foreground
        assert await asyncio.to_thread(waiting.wait, 2)
        session.say("status")
        release.set()
        await session.writer
        assert calls == ["submit", "poll", "withdraw"]
        assert not log[-1]["speak"] and not hy.ui_controls[0]["value"]
        await session.close()

    asyncio.run(play())


@pytest.mark.parametrize("case", ["disabled", "untrusted", "secret", "duplicate", "no lease", "partial", "off"])
def test_switch_refusals_do_not_submit(tmp_path, case):
    session, hy, _, calls, _, _ = rig(tmp_path, lease=case != "no lease")
    row = hy.ui_controls[0]
    if case in ("secret", "untrusted"):
        row[case] = True
    if case == "disabled":
        row["enabled"] = False
    if case == "duplicate":
        hy.ui_controls.append(dict(row, ref="settings/another"))
    if case == "off":
        session.settings = False

    async def play():
        if case == "partial":
            session.start(1)
            session.transcript(1, "turn on show seconds", False)
        else:
            await say(session, "turn on show seconds")
        assert not calls and not row["value"]
        await session.close()

    asyncio.run(play())
