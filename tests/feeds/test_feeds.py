"""bin/kuwai-feeds: what each GitHub thread and Gmail message becomes, offline.

Threads are shaped like GET /notifications; the comment / pull request a
thread points at comes from a stub instead of gh.
"""
import importlib.machinery
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]


@pytest.fixture(scope="module")
def rf():
    loader = importlib.machinery.SourceFileLoader("kuwai_feeds", str(ROOT / "bin" / "kuwai-feeds"))
    spec = importlib.util.spec_from_loader("kuwai_feeds", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    mod._me[:] = ["kitsunekode"]
    return mod


def conf(**over):
    c = {"gmail": "", "gmailQuery": "is:unread", "github": True, "mute": [], "quiet": [], "bots": "quiet"}
    c.update(over)
    return c


def thread(reason, title, kind="PullRequest", repo="KitsuneKode/kunai", number=12, comment=True):
    api = f"https://api.github.com/repos/{repo}"
    url = None if kind == "CheckSuite" else f"{api}/{'pulls' if kind == 'PullRequest' else 'issues'}/{number}"
    return {
        "id": f"{reason}-{number}", "reason": reason, "updated_at": "2026-11-05T00:00:00Z",
        "repository": {"full_name": repo},
        "subject": {"title": title, "type": kind, "url": url,
                    "latest_comment_url": f"{api}/issues/comments/9" if comment and url else url},
    }


def by(login, body="", html=""):
    return lambda url: {"user": {"login": login, "avatar_url": f"https://avatars/{login}"}, "body": body, "html_url": html}


def test_failed_ci_groups_per_branch_and_peeks_only_on_main(rf):
    t = thread("ci_activity", "CI workflow run failed for fix/pointer branch", kind="CheckSuite")
    c = rf.gh_thread(t, fetch=lambda u: pytest.fail("CI needs no lookup"), c=conf())
    assert (c["title"], c["status"], c["tone"]) == ("CI", "Run failed", "critical")
    assert not c["peek"] and not c["quiet"]
    main = rf.gh_thread(thread("ci_activity", "CI workflow run failed for main branch", kind="CheckSuite"),
                        fetch=None, c=conf())
    assert main["peek"]
    assert c["body"] == "kunai · fix/pointer"
    assert c["group"] == "gh:ci:KitsuneKode/kunai:CI:fix/pointer"
    assert c["url"].endswith("actions?query=branch%3Afix/pointer")
    assert c["reply"] is None


def test_ci_on_a_dependabot_branch_is_quiet(rf):
    t = thread("ci_activity", "CI workflow run failed for dependabot/npm_and_yarn/vite-6 branch", kind="CheckSuite")
    c = rf.gh_thread(t, fetch=None, c=conf())
    assert c["quiet"] and not c["peek"]


def test_dependabot_pull_request_is_quiet_and_has_no_reply(rf):
    t = thread("review_requested", "chore(deps): bump vite from 5 to 6")
    c = rf.gh_thread(t, fetch=by("dependabot[bot]"), c=conf())
    assert c["quiet"] and not c["peek"] and c["reply"] is None


def test_a_bot_commenting_on_your_pr_is_quiet(rf):
    t = thread("comment", "feat: island")
    assert rf.gh_thread(t, fetch=by("coderabbitai[bot]", "Walkthrough"), c=conf())["quiet"]


def test_smart_bots_toast_what_needs_you_and_say_a_limit_once(rf):
    rf.state.pop("bot_limits", None)
    t = thread("author", "feat: stremio")
    limit = "> [!WARNING] Review limit reached. Next included review available in 35 minutes."
    first = rf.gh_thread(t, fetch=by("coderabbitai[bot]", limit), c=conf(bots="smart"))
    assert first["status"] == "Limit reached" and first["quiet"]
    assert first["group"] == "gh:limit:coderabbitai[bot]"
    again = limit.replace("35", "8")
    assert rf.gh_thread(t, fetch=by("coderabbitai[bot]", again), c=conf(bots="smart")) is None
    failed = "Deployment failed for project kunai-docs with the following error: Build failed"
    toast = rf.gh_thread(t, fetch=by("vercel[bot]", failed), c=conf(bots="smart"))
    assert not toast["quiet"] and not toast["peek"]
    routine = rf.gh_thread(t, fetch=by("vercel[bot]", "[vc]: #abc preview ready"), c=conf(bots="smart"))
    assert routine["quiet"]


def test_bots_hide_and_show(rf):
    t = thread("review_requested", "chore(deps): bump vite")
    assert rf.gh_thread(t, fetch=by("dependabot[bot]"), c=conf(bots="hide")) is None
    assert not rf.gh_thread(t, fetch=by("dependabot[bot]"), c=conf(bots="show"))["quiet"]


def test_a_mention_peeks_with_who_said_what_and_a_reply(rf):
    t = thread("mention", "Island stutters on resume", kind="Issue", number=40)
    c = rf.gh_thread(t, fetch=by("mia", "@KitsuneKode can you look at **this**?", "https://github.com/x#issuecomment-9"), c=conf())
    assert c["status"] == "Mentioned you" and c["peek"]
    assert c["body"] == "mia: @KitsuneKode can you look at this ?"
    assert c["reply"] == ("KitsuneKode/kunai", "40")
    assert c["url"] == "https://github.com/x#issuecomment-9"
    assert (c["who"], c["avatar"]) == ("mia", "https://avatars/mia")


def test_your_own_comment_is_not_news(rf):
    assert rf.gh_thread(thread("author", "fix: lock"), fetch=by("KitsuneKode", "done"), c=conf()) is None
    mention = thread("mention", "feat: stremio", kind="PullRequest", number=7)
    assert rf.gh_thread(mention, fetch=by("KitsuneKode", "@KitsuneKode done"), c=conf()) is None


def test_a_review_request_says_who_asked_not_the_pr_body(rf):
    t = thread("review_requested", "feat: greeter", comment=False)
    c = rf.gh_thread(t, fetch=by("mia", "A very long description"), c=conf())
    assert c["body"] == "kunai #12 · by mia"
    assert c["peek"] and c["reply"] is None


def test_muted_and_quiet_repos(rf):
    t = thread("mention", "hi", repo="someorg/big")
    assert rf.gh_thread(t, fetch=by("mia", "hi"), c=conf(mute=["someorg/*"])) is None
    c = rf.gh_thread(t, fetch=by("mia", "hi"), c=conf(quiet=["someorg/big"]))
    assert c["quiet"] and not c["peek"]


def test_other_owners_keep_their_name(rf):
    c = rf.gh_thread(thread("comment", "x", repo="other/repo"), fetch=by("mia", "hi"), c=conf())
    assert c["body"] == "mia: hi"
    assert rf.short("other/repo") == "other/repo" and rf.short("KitsuneKode/kunai") == "kunai"


MAIL = b"""From: =?utf-8?q?Priya_Shah?= <priya@example.com>
Subject: Offer letter - next steps
Message-ID: <abc@example.com>
References: <first@example.com>

"""
BODY = b"""Content-Type: multipart/alternative; boundary=XX
MIME-Version: 1.0

--XX
Content-Type: text/html; charset=utf-8

<html><head><style>p{color:red}</style></head><body><p>Hi,</p><p>Offer &amp; timeline attached.</p></body></html>
--XX--
"""


def test_mail_card(rf):
    c = rf.mail_card(MAIL, MAIL.rstrip(b"\n") + b"\n" + BODY, "1784")
    assert (c["from"], c["subject"], c["replyTo"]) == ("Priya Shah", "Offer letter - next steps", "priya@example.com")
    assert c["snippet"] == "Hi, Offer & timeline attached."
    assert c["thread"] == "6f8" and c["url"].endswith("#all/6f8")
    assert not c["noreply"]


def test_no_reply_senders_get_no_reply_field(rf):
    for sender in (b"GitHub <noreply@github.com>", b"Bank <do-not-reply@bank.in>", b"x <notifications@linear.app>"):
        assert rf.mail_card(b"From: " + sender + b"\nSubject: hi\n\n")["noreply"]


def test_reply_threads_with_the_original(rf):
    c = rf.mail_card(MAIL)
    msg = rf.reply_message("me@gmail.com", c, "Thanks, will do.")
    assert msg["To"] == "priya@example.com"
    assert msg["Subject"] == "Re: Offer letter - next steps"
    assert msg["In-Reply-To"] == "<abc@example.com>"
    assert msg["References"] == "<first@example.com> <abc@example.com>"
    assert msg.get_content().strip() == "Thanks, will do."
    again = rf.reply_message("me@gmail.com", dict(c, subject="RE: Offer"), "ok")
    assert again["Subject"] == "RE: Offer"


TEAM = (b"From: Priya Shah <priya@example.com>\nTo: Me <m.e+work@gmail.com>, Ben <ben@example.com>, <PRIYA@example.com>\n"
        b"Cc: =?utf-8?q?Zo=C3=AB?= <zoe@example.com>, ben@EXAMPLE.com, undisclosed-recipients:;, broken\nSubject: Plan\nMessage-ID: <t@example.com>\n\n")


def test_everyone_else_is_named_once_without_you_or_the_sender(rf):
    c = rf.mail_card(TEAM, address="me@gmail.com")
    assert c["others"] == [("Ben", "ben@example.com"), ("Zoë", "zoe@example.com")]
    assert rf.mail_card(b"From: a@x.com\nTo: me@gmail.com\nSubject: hi\n\n", address="me@gmail.com")["others"] == []


def test_a_reply_goes_to_everyone_only_when_asked(rf):
    c = rf.mail_card(TEAM, address="me@gmail.com")
    one, all_ = rf.reply_message("me@gmail.com", c, "ok"), rf.reply_message("me@gmail.com", c, "ok", True)
    assert one["To"] == all_["To"] == "priya@example.com" and one["Cc"] is None
    assert all_["Cc"] == "ben@example.com, zoe@example.com"


def test_the_mark_decides_who_gets_it_and_is_never_sent(rf, monkeypatch):
    sent, said = [], []

    class Smtp:
        refused = {}
        def __init__(self, *a, **k): pass
        def __enter__(self): return self
        def __exit__(self, *a): return False
        def login(self, *a): pass
        def send_message(self, m):
            sent.append(m)
            return self.refused
    monkeypatch.setattr("smtplib.SMTP_SSL", Smtp)
    monkeypatch.setattr(rf, "gmail_secret", lambda a: "x")
    monkeypatch.setattr(rf, "gmail_mark_read", lambda *a: None)
    notify = type("N", (), {"flash": staticmethod(lambda *a: said.append(a[2]))})
    c = rf.mail_card(TEAM, address="me@gmail.com")
    mark = "ab" * 12
    rf.gmail_reply(notify, "me@gmail.com", "1", c, "Fine", mark)
    rf.gmail_reply(notify, "me@gmail.com", "1", c, mark + "\nFine", mark)
    rf.gmail_reply(notify, "me@gmail.com", "1", c, "\nFine", "")
    assert [m["Cc"] for m in sent] == [None, "ben@example.com, zoe@example.com", None]
    assert all(m.get_content().strip() == "Fine" for m in sent)
    assert said == ["Sent to Priya Shah", "Sent to 3 people", "Sent to Priya Shah"]
    Smtp.refused = {"ben@example.com": (550, b"no")}
    rf.gmail_reply(notify, "me@gmail.com", "1", c, mark + "\nFine", mark)
    assert said[-1] == "Not delivered to ben@example.com"


def test_the_card_offers_everyone_only_when_there_are_several(rf, monkeypatch):
    def cards(m, uid, *_):
        return dict(card(uid), noreply=uid == "13", others=[("Ben", "ben@x.com")] if uid != "11" else [])
    g, n = run_gmail(rf, monkeypatch, FakeImap(), cards)
    got = [s[4].get("x-kuwai-reply-all") for s in n.sent]
    assert got[0] is None and got[2] is None
    said = json.loads(got[1])
    assert said["names"] == ["f", "Ben"] and said["count"] == 2 and re.fullmatch(r"[0-9a-f]{24}", said["mark"])


BEEHIIV_HEAD = b"""From: The Rundown <news@daily.therundown.ai>
Reply-To: The Rundown <news@daily.therundown.ai>
Subject: OpenAI's new model card
Message-ID: <nl-1@beehiiv.com>
List-Unsubscribe: <https://link.mail.beehiiv.com/unsub/abc>, <mailto:unsub@beehiiv.com>
List-Id: <therundown.beehiiv.com>

"""
BEEHIIV_BODY = b"""Content-Type: multipart/alternative; boundary=NL
MIME-Version: 1.0

--NL
Content-Type: text/plain; charset=utf-8

View image: (https://media.beehiiv.com/cdn-cgi/image/fit=scale-down,format=auto,onerror=redirect,quality=80/uploads/asset/file/1/hero.png)
Caption: The new model card

Follow image link: (https://link.mail.beehiiv.com/ss/c/u001.abcdefghijklmnopqrstuvwxyz0123456789/4ab/xyz)

Good morning (https://link.mail.beehiiv.com/ss/c/u001.morning0123456789abcdefghij/4ab/k1)

View image: (https://media.beehiiv.com/cdn-cgi/image/fit=scale-down/uploads/asset/file/2/chart.png)
Caption: Benchmarks

--NL
Content-Type: text/html; charset=utf-8

<html><body><img src="https://media.beehiiv.com/hero.png" alt=""><p>Good morning, AI enthusiasts.</p>
<p>OpenAI shipped a new model card today.</p>
<p>You're receiving this because you subscribed to The Rundown.</p>
<p><a href="https://link.mail.beehiiv.com/unsub/abc">Unsubscribe</a> | <a href="#">Manage your preferences</a></p>
<p>\xc2\xa9 2026 The Rundown AI, Inc.</p></body></html>
--NL--
"""


def test_a_newsletter_reads_its_html_not_its_image_stubs(rf):
    c = rf.mail_card(BEEHIIV_HEAD, BEEHIIV_HEAD.rstrip(b"\n") + b"\n" + BEEHIIV_BODY, "77")
    assert c["snippet"] == "Good morning, AI enthusiasts. OpenAI shipped a new model card today."
    for junk in ("View image", "Follow image link", "Caption", "beehiiv.com", "Unsubscribe", "receiving this", "©"):
        assert junk not in c["full"], junk
    assert c["bulk"]


def test_a_plain_letter_keeps_its_plain_text(rf):
    plain = MAIL + b"Hi,\nThe contract is attached; see https://example.com/c for the summary.\n\nPriya\n"
    c = rf.mail_card(MAIL, plain, "")
    assert c["snippet"].startswith("Hi, The contract is attached")
    assert not c["bulk"]


def test_footer_boilerplate_is_cut_from_the_end_only(rf):
    text = "Your order shipped.\nUnsubscribe is not a word we use here.\n" + "\n".join(f"line {i}" for i in range(20)) + "\nManage preferences\n© 2026 Shop\n"
    out = rf.without_footer(text)
    assert out.startswith("Your order shipped.\nUnsubscribe is not")
    assert out.endswith("line 19")


def test_bulk_mail_is_flagged_by_its_list_headers(rf):
    for header in (b"List-Unsubscribe: <mailto:u@x.com>", b"List-Id: <news.x.com>", b"Precedence: bulk", b"Precedence: list"):
        assert rf.mail_card(b"From: a@x.com\nSubject: hi\n" + header + b"\n\n")["bulk"], header
    assert not rf.mail_card(b"From: a@x.com\nSubject: hi\nPrecedence: first-class\n\n")["bulk"]


# ── Ingestion progress (review 2026-11-10, finding 14) ──────────────────────
class FakeImap:
    """UID SEARCH only: new UIDs 11, 12, 13; the query matches all of them unless `query_ok` is False."""
    def __init__(self, query_ok=True):
        self.query_ok = query_ok

    def uid(self, cmd, _charset, crit):
        if "X-GM-RAW" in crit:
            return ("NO", [b""]) if not self.query_ok else ("OK", [b"11 12 13"])
        return ("OK", [b"11 12 13"])


class FakeNotify:
    def __init__(self):
        self.sent = []

    def send(self, *a):
        self.sent.append(a)

    def close_key(self, key):
        pass


def card(uid):
    return {"thread": uid, "url": "u", "full": "", "snippet": "", "subject": "s", "from": "f", "noreply": True, "thrid": ""}


def run_gmail(rf, monkeypatch, imap, card_fn):
    g = {"last": 10}
    monkeypatch.setattr(rf, "save", lambda: None)
    monkeypatch.setattr(rf, "conf", lambda: conf())
    monkeypatch.setattr(rf, "gmail_card", card_fn)
    monkeypatch.setattr(rf, "gmail_conversation", lambda *a, **k: [])
    n = FakeNotify()
    rf.gmail_check(imap, n, "me@example.com", g, {})
    return g, n


def test_gmail_a_failed_query_leaves_the_watermark(rf, monkeypatch):
    g, n = run_gmail(rf, monkeypatch, FakeImap(query_ok=False), lambda m, uid, *_: card(uid))
    assert g["last"] == 10 and not n.sent


def test_gmail_a_failed_card_is_tried_again_and_nothing_twice(rf, monkeypatch):
    def flaky(m, uid, *_):
        if uid == "12":
            raise OSError("connection reset")
        return card(uid)
    g, n = run_gmail(rf, monkeypatch, FakeImap(), flaky)
    assert g["last"] == 11                     # 11 shown; 12 failed, so the next check starts at 12
    assert len(n.sent) == 1


def test_gmail_all_handled_moves_past_the_newest(rf, monkeypatch):
    g, n = run_gmail(rf, monkeypatch, FakeImap(), lambda m, uid, *_: card(uid))
    assert g["last"] == 13 and len(n.sent) == 3


def test_gmail_tells_the_shell_a_card_is_bulk(rf, monkeypatch):
    g, n = run_gmail(rf, monkeypatch, FakeImap(), lambda m, uid, *_: dict(card(uid), bulk=uid == "12"))
    assert [s[4].get("x-kuwai-bulk") for s in n.sent] == [None, "1", None]

def test_gmail_waits_for_the_keyring_instead_of_giving_up(rf, monkeypatch):
    answers = iter(["", "", "app-password"])
    slept = []
    monkeypatch.setattr(rf, "gmail_secret", lambda address: next(answers))
    monkeypatch.setattr(rf.time, "sleep", slept.append)

    class Stop(BaseException):
        pass

    def login(address):
        raise Stop()
    monkeypatch.setattr(rf, "imap_login", login)
    with pytest.raises(Stop):
        rf.gmail(FakeNotify(), "me@example.com")
    assert slept == [30, 60]


def test_gmail_starts_whenever_an_address_is_set(rf):
    src = (ROOT / "bin" / "kuwai-feeds").read_text()
    assert "if address and gmail_secret(address):" not in src
    assert 'threading.Thread(target=gmail, args=(notify, address), name="gmail", daemon=True).start()' in src


def test_gmail_connections_verify_the_certificate_and_the_host(rf):
    import re
    import ssl
    ctx = rf.tls()
    assert ctx.verify_mode == ssl.CERT_REQUIRED and ctx.check_hostname
    src = (ROOT / "bin" / "kuwai-feeds").read_text()
    calls = re.findall(r"(?:IMAP4_SSL|SMTP_SSL)\([^)]*\)", src)
    assert calls and all("context=tls()" in c for c in calls), calls


def test_a_notification_action_counts_only_from_the_notification_server(rf):
    import threading
    ran = []

    n = object.__new__(rf.Notifier)
    n.by_id = {7: {"key": "k", "on": {"open": lambda: ran.append("open"), "inline-reply": lambda t: ran.append("reply:" + t)}}}
    n.by_key = {}
    n.owner = lambda: ":1.42"
    real = threading.Thread
    threading.Thread = lambda target, args=(), daemon=True: type("T", (), {"start": lambda self: target(*args)})()
    try:
        n._signal(":1.99", "ActionInvoked", (7, "open"))
        n._signal(":1.99", "NotificationReplied", (7, "hi"))
        assert ran == []
        n._signal(":1.42", "ActionInvoked", (7, "open"))
        n._signal(":1.42", "NotificationReplied", (7, "hi"))
        n._signal(":1.42", "NotificationReplied", (7, "again"))
        assert ran == ["open", "reply:hi"]
    finally:
        threading.Thread = real


def test_a_reply_travels_on_stdin_not_in_the_arguments(rf, monkeypatch):
    seen = {}

    def run(cmd, **kw):
        seen["cmd"], seen["input"] = cmd, kw.get("input")
        return type("R", (), {"returncode": 0, "stdout": "{}", "stderr": ""})()
    monkeypatch.setattr(rf.subprocess, "run", run)
    monkeypatch.setattr(rf, "gh_mark_read", lambda tid: None)
    flashes = []
    note = type("N", (), {"flash": lambda self, *a: flashes.append(a)})()
    rf.gh_reply(note, "o/r", 7, "t1", "the secret plan")
    assert not any("secret" in a for a in seen["cmd"])
    assert seen["cmd"][-2:] == ["--input", "-"]
    import json
    assert json.loads(seen["input"]) == {"body": "the secret plan"}


def test_dry_run_logs_shapes_not_text(rf, monkeypatch, capsys):
    monkeypatch.setattr(rf, "DRY", True)
    monkeypatch.delenv("KUWAI_FEEDS_SHOW_TEXT", raising=False)
    n = rf.Notifier.__new__(rf.Notifier)
    n.send("Gmail", "mail", "Salary review", "your offer is 1.2M", {"x-kuwai-feed": "g", "category": "email"}, "k", {})
    out = capsys.readouterr().out
    assert "Salary" not in out and "offer" not in out
    assert "<title, 13 chars>" in out


def test_empty_plain_sign_in_falls_back_to_visible_html_cells(rf):
    from email.message import EmailMessage
    msg = EmailMessage()
    msg["Subject"] = "Sign in to Example"
    msg["From"] = "Example <noreply@example.org>"
    msg.set_content(" ")
    msg.add_alternative('<p>Sign-in request</p><p>Enter this code where you started signing in.</p>'
                        '<table><tr><td>W</td><td>Q</td><td>Z</td><td>T</td><td>R</td><td>P</td></tr></table>'
                        '<a href="https://example.org/private">Confirm sign in</a>', subtype="html")
    card = rf.mail_card(msg.as_bytes(), msg.as_bytes())
    assert "W Q Z T R P" in card["snippet"]
    assert "private" not in card["full"]


@pytest.fixture
def dialled(rf, monkeypatch):
    """gh, answering each call with the next of `replies`; the argument lists it was called with."""
    calls, replies = [], []

    def run(argv, **kw):
        calls.append(argv)
        reply = replies.pop(0)
        if reply == "hang":
            raise subprocess.TimeoutExpired(argv, kw["timeout"])
        return subprocess.CompletedProcess(argv, *reply)
    monkeypatch.setattr(rf.subprocess, "run", run)
    return calls, replies


def test_a_read_that_never_reached_github_is_dialled_again(rf, dialled):
    calls, replies = dialled
    replies += ["hang", (1, "", "dial tcp 192.0.2.1:443: i/o timeout"), (0, "{}", "")]
    assert rf.gh(["/notifications"]).returncode == 0
    assert len(calls) == 3


def test_github_saying_no_is_an_answer_and_a_write_is_sent_once(rf, dialled):
    calls, replies = dialled
    replies += [(1, "", "gh: Not Found (HTTP 404)")]
    assert rf.gh(["/nowhere"]).returncode == 1
    assert len(calls) == 1
    for send in (lambda: rf.gh(["-X", "PATCH", "/notifications/threads/1"]), lambda: rf.gh(["-X", "POST", "/x"], body={"body": "hi"})):
        replies.append("hang")
        with pytest.raises(subprocess.TimeoutExpired):
            send()
    assert len(calls) == 3


def test_your_login_is_asked_again_after_a_drop(rf, dialled, monkeypatch):
    calls, replies = dialled
    monkeypatch.setattr(rf, "_me", [])
    monkeypatch.setattr(rf, "_me_again", [0.0])
    replies += ["hang"] * 4
    assert rf.me() == "" and len(calls) == 4
    assert rf.me() == "" and len(calls) == 4, "not asked for every thread while GitHub is out of reach"
    rf._me_again[0] = 0.0
    replies.append((0, "Ada\n", ""))
    assert rf.me() == "ada"


def test_a_login_without_network_still_counts_as_signed_in(rf, tmp_path, monkeypatch):
    fake = tmp_path / "gh"
    fake.write_text('#!/bin/sh\n[ "$2" = token ] && { echo secret; exit 0; }\nexit 1\n')
    fake.chmod(0o755)
    monkeypatch.setenv("PATH", f"{tmp_path}:/usr/bin:/bin")
    assert rf.gh_signed_in() is True
    fake.write_text("#!/bin/sh\nexit 1\n")
    assert rf.gh_signed_in() is False


def test_the_shell_keeps_that_a_card_came_from_a_feed():
    item = (ROOT / "shell/services/NotifItem.qml").read_text()
    assert "property bool feed: false" in item and "feed = !!a.feed;" in item
    assert "item.feed" in (ROOT / "shell/services/Notifs.qml").read_text()


SERVER = r'''
import json, subprocess, sys, threading, time
from gi.repository import Gio, GLib
sys.path.insert(0, sys.argv[1] + "/lib")
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
XML = """<node><interface name="org.freedesktop.Notifications">
<method name="Notify"><arg type="s" direction="in"/><arg type="u" direction="in"/><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="as" direction="in"/><arg type="a{sv}" direction="in"/><arg type="i" direction="in"/><arg type="u" direction="out"/></method>
<method name="CloseNotification"><arg type="u" direction="in"/></method></interface></node>"""
NAME, PATH = "org.freedesktop.Notifications", "/org/freedesktop/Notifications"
address = Gio.dbus_address_get_for_bus_sync(Gio.BusType.SESSION, None)
flags = Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION
server = Gio.DBusConnection.new_for_address_sync(address, flags, None, None)
stranger = Gio.DBusConnection.new_for_address_sync(address, flags, None, None)
sent, closed, ran = [], [], []
def called(bus, who, path, face, method, args, reply):
    if method == "Notify":
        sent.append(args.unpack())
        reply.return_value(GLib.Variant("(u)", (40 + len(sent),)))
    else:
        closed.append(args.unpack()[0])
        reply.return_value(None)
server.register_object(PATH, Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], called, None, None)
server.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName", GLib.Variant("(su)", (NAME, 0)), None, 0, 2000, None)
threading.Thread(target=GLib.MainLoop().run, daemon=True).start()
loader = SourceFileLoader("feeds", sys.argv[1] + "/bin/kuwai-feeds")
feeds = module_from_spec(spec_from_loader("feeds", loader)); loader.exec_module(feeds)
assert "gi" not in feeds.__dict__
note = feeds.Notifier()
threading.Thread(target=note.run, daemon=True).start()
def until(ready):
    for _ in range(300):
        if ready(): return
        time.sleep(0.01)
    raise SystemExit("nothing came: " + json.dumps([sent, closed, ran]))
def say(bus, member, kind, *args):
    bus.emit_signal(None, PATH, NAME, member, GLib.Variant(kind, args)); bus.flush_sync(None)
on = {"default": lambda: ran.append("open"), "inline-reply": lambda text: ran.append(text)}
note.send("GitHub", "github", "Título", "body\0 \ud800", {"x-kuwai-feed": "github", "empty": "", "n": 5}, "k", on)
until(lambda: 41 in note.by_id)
say(stranger, "ActionInvoked", "(us)", 41, "default")
say(server, "ActionInvoked", "(us)", 99, "default")
say(server, "ActionInvoked", "(us)", 41, "default")
until(lambda: ran == ["open"])
say(server, "NotificationReplied", "(us)", 41, " dankë ")
until(lambda: ran == ["open", "dankë"])
note.send("GitHub", "github", "Again", "", {}, "k", {}, expire=2500)
until(lambda: closed == [41] and note.by_key.get("k") == 42)
note.close_key("k")
until(lambda: closed == [41, 42])
note.send("Gmail", "gmail", "Third", "", {}, "m", on)
until(lambda: 43 in note.by_id)
say(server, "NotificationClosed", "(uu)", 43, 2)
until(lambda: not note.by_id and "m" not in note.by_key)
print(json.dumps({"sent": sent, "ran": ran}))
'''


@pytest.mark.skipif(not shutil.which("dbus-run-session") or subprocess.run([sys.executable, "-c", "from gi.repository import Gio"], capture_output=True).returncode,
                    reason="needs dbus-run-session and PyGObject")
def test_notifications_go_out_and_come_back_over_a_real_bus(tmp_path):
    env = {**{k: v for k, v in os.environ.items() if k != "DBUS_SESSION_BUS_ADDRESS"}, "HOME": str(tmp_path)}
    r = subprocess.run(["dbus-run-session", "--", sys.executable, "-c", SERVER, str(ROOT)], env=env, capture_output=True, text=True, timeout=60)
    assert r.returncode == 0, r.stderr + r.stdout
    got = json.loads(r.stdout.strip().splitlines()[-1])
    assert got["sent"][0] == ["GitHub", 0, "github", "Título", "body ?", ["default", "Open", "inline-reply", "Reply"], {"x-kuwai-feed": "github", "n": "5"}, -1]
    assert got["sent"][1][-1] == 2500
    assert got["ran"] == ["open", "dankë"]
