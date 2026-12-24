"""A stand-in for `codex app-server` and `opencode acp`: line-delimited JSON-RPC on stdio, no network, no sign-in.

The person's words choose what it does: "ask" wants a command approved, "write" a file change, "page" a page,
"slow" never ends by itself, "limit", "signed-out", "offline" and "boom" fail the way the vendor fails, "die" exits.
"""
import json
import os
import sys

LOG = open(os.environ["FAKE_LOG"], "a", buffering=1)
STATE = os.environ.get("FAKE_STATE", "")
FREE = {"value": "opencode/hy4.1-flash-free", "name": "OpenCode Zen / Hy4.1 flash Free"}
PAID = {"value": "openrouter/big", "name": "OpenRouter / Big"}
n = 900


def out(msg):
    print(json.dumps({"jsonrpc": "2.0", **msg}), flush=True)


def note(method, **params):
    out({"method": method, "params": params})


def read():
    line = sys.stdin.readline()
    if not line:
        sys.exit(0)
    msg = json.loads(line)
    LOG.write(json.dumps(msg) + "\n")
    return msg


def request(method, **params):
    global n
    n += 1
    out({"id": n, "method": method, "params": params})
    while True:
        msg = read()
        if msg.get("id") == n and "method" not in msg:
            return msg
        if msg.get("method") in ("turn/interrupt", "session/cancel"):
            held.append(msg)


held = []


def codex_turn(turn, words):
    def done(status="completed", error=None):
        note("turn/completed", threadId="th", turn={"id": turn, "status": status, "error": error})
    if "limit" in words:
        note("account/rateLimits/updated", rateLimits={"primary": {"usedPercent": 100, "resetsAt": 1798323200}, "secondary": None})
        return done("failed", {"message": "You've hit your usage limit.", "codexErrorInfo": "usageLimitExceeded"})
    if "signed-out" in words:
        return done("failed", {"message": "Sign in again.", "codexErrorInfo": "unauthorized"})
    if "offline" in words:
        return done("failed", {"message": "error sending request", "codexErrorInfo": {"httpConnectionFailed": {"httpStatusCode": None}}})
    note("item/reasoning/summaryTextDelta", threadId="th", delta="hm")
    note("item/agentMessage/delta", threadId="other", delta="not for you")
    note("item/agentMessage/delta", threadId="th", delta="Hel")
    if "ask" in words:
        item = {"id": "c1", "type": "commandExecution", "command": "/usr/bin/zsh -lc 'ls /work'", "status": "inProgress"}
        note("item/started", threadId="th", item=item)
        got = request("item/commandExecution/requestApproval", threadId="th", itemId="c1", command=item["command"], reason="to look")
        note("item/completed", threadId="th", item={**item, "status": "completed" if got["result"]["decision"] == "accept" else "declined", "aggregatedOutput": "a.txt"})
    if "write" in words:
        item = {"id": "f1", "type": "fileChange", "status": "inProgress", "changes": [{"path": "/work/a.txt", "diff": "hello"}]}
        note("item/started", threadId="th", item=item)
        got = request("item/fileChange/requestApproval", threadId="th", itemId="f1")
        note("item/completed", threadId="th", item={**item, "status": "completed" if got["result"]["decision"] == "accept" else "declined"})
    if "widen" in words:
        request("item/permissions/requestApproval", threadId="th", itemId="p1", permissions={})
    if "slow" in words:
        while not held and read().get("method") != "turn/interrupt":
            pass
        held.clear()
        return done("interrupted")
    note("item/agentMessage/delta", threadId="th", delta="lo")
    note("thread/tokenUsage/updated", threadId="th", tokenUsage={"last": {"inputTokens": 7, "outputTokens": 2}, "modelContextWindow": 1000})
    done()


def codex():
    turn = 0
    while True:
        msg = read()
        method, i, p = msg.get("method"), msg.get("id"), msg.get("params") or {}
        if method == "initialize" and STATE == "old":
            out({"id": i, "error": {"code": -32601, "message": "unknown method"}})
        elif method == "account/read":
            out({"id": i, "result": {"account": None if STATE == "signed-out" else {"type": "chatgpt"}, "requiresOpenaiAuth": True}})
        elif method == "account/rateLimits/read":
            out({"id": i, "result": {"rateLimits": {"primary": {"usedPercent": 40, "resetsAt": 5}}}})
        elif method == "model/list":
            out({"id": i, "result": {"data": [{"id": "gpt-a", "displayName": "GPT A", "isDefault": True, "inputModalities": ["text", "image"]},
                                              {"id": "gpt-h", "hidden": True}]}})
        elif method == "thread/start":
            out({"id": i, "result": {"thread": {"id": "th"}}})
        elif method == "turn/start":
            words = p["input"][0]["text"]
            if "die" in words:
                sys.exit(1)
            turn += 1
            out({"id": i, "result": {"turn": {"id": f"u{turn}"}}})
            codex_turn(f"u{turn}", words)
        elif i is not None and method:
            out({"id": i, "result": {}})


def opencode_turn(i, words):
    def update(**up):
        note("session/update", sessionId="se", update=up)
    if "limit" in words:
        return out({"id": i, "error": {"code": -32603, "message": "Internal error", "data": "429 rate limit exceeded"}})
    if "offline" in words:
        return out({"id": i, "error": {"code": -32603, "message": "Unable to connect. Is the computer able to access the url?"}})
    if "signed-out" in words:
        return out({"id": i, "error": {"code": -32000, "message": "Authentication required"}})
    if "boom" in words:
        return out({"id": i, "error": {"code": -32603, "message": "Something odd"}})
    update(sessionUpdate="agent_message_chunk", content={"type": "text", "text": "Hel"})
    options = [{"optionId": "always", "kind": "allow_always"}, {"optionId": "once", "kind": "allow_once"}, {"optionId": "no", "kind": "reject_once"}]
    for word, kind, given in (("page", "fetch", {"url": "https://example.org/a"}), ("write", "edit", {"filePath": "/work/a.txt"}), ("ask", "execute", {"command": "id"})):
        if word in words:
            call = {"toolCallId": "k1", "kind": kind, "title": word, "status": "pending", "rawInput": given}
            update(sessionUpdate="tool_call", **call)
            got = request("session/request_permission", sessionId="se", toolCall=call, options=options)
            yes = got["result"]["outcome"].get("optionId") == "once"
            update(sessionUpdate="tool_call_update", toolCallId="k1", status="completed" if yes else "failed", rawInput=given)
    if "slow" in words:
        while not held and read().get("method") != "session/cancel":
            pass
        held.clear()
        return out({"id": i, "result": {"stopReason": "cancelled"}})
    update(sessionUpdate="agent_message_chunk", content={"type": "text", "text": "lo"})
    out({"id": i, "result": {"stopReason": "end_turn"}})


def opencode():
    while True:
        msg = read()
        method, i, p = msg.get("method"), msg.get("id"), msg.get("params") or {}
        if method == "session/new":
            out({"id": i, "result": {"sessionId": "se", "configOptions": [{"id": "model", "category": "model", "currentValue": PAID["value"], "options": [PAID, FREE]}]}})
        elif method == "session/prompt":
            words = p["prompt"][0]["text"].split("My next message:")[-1]
            if "die" in words:
                sys.exit(1)
            opencode_turn(i, words)
        elif i is not None and method:
            out({"id": i, "result": {}})


if __name__ == "__main__":
    {"app-server": codex, "acp": opencode}[sys.argv[1]]()
