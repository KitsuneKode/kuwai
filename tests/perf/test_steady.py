from steady import regressions


def sample(**changes):
    base = dict(instances=70, watches=600, children=3, timers=300, objects=4500, running=3, fds=120,
                anon=200 * 1024, swap=0)
    return {**base, **changes}


def test_growth_counts_swap_and_ignores_warmup():
    rows = {0: sample(anon=100 * 1024), 5: sample(), 150: sample(), 200: sample(), "settled": sample()}
    rows[200].update(anon=180 * 1024, swap=20 * 1024)
    assert regressions(rows) == []
    rows[200]["swap"] += 12 * 1024
    assert "last 50 rounds" in regressions(rows)[0]


def test_idle_and_repeated_resource_limits():
    assert regressions({0: sample(instances=92)})
    for name in ("instances", "watches", "children", "timers", "objects", "running", "fds"):
        rows = {0: sample(), 5: sample(), "settled": sample()}
        rows["settled"][name] += 200
        assert regressions(rows)[0].startswith(name)
