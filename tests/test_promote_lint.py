import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def uses(ident, qml):
    line = next(x for x in (ROOT / "bin/kuwai-ctl").read_text().splitlines() if x.strip().startswith("left=$(git"))
    pipe = re.search(r"\| (sed .*)\)$", line.strip())[1]
    return subprocess.run(["bash", "-c", pipe], input=qml, text=True, capture_output=True, env={"PATH": "/usr/bin:/bin", "id": ident}).stdout


def test_a_removed_name_that_only_a_comment_or_a_word_in_quotes_mentions_is_not_in_use():
    assert uses("quiet", 'property string kind: "a"   // primary · danger · quiet\n// quiet\nkind: "quiet"\n') == ""


def test_a_removed_name_still_in_use_stops_the_promote():
    assert uses("quiet", "width: quiet.width // the face\n").startswith("1:")
    assert uses("quiet", 'source: "https://a.b/c"; target: quiet\n').startswith("1:")
