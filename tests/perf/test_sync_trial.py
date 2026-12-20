from pathlib import Path
import runpy
import pytest

ROOT = Path(__file__).resolve().parents[2]
trial = runpy.run_path(str(ROOT / "bin/kuwai-sync-trial"))
choose = trial["choose"]


def sample(a=60, b=10, kernel="k1"):
    return {"conditions": {"kernel":kernel,"panels":{"internal":{"cross":True},"desk":{"cross":False}}},
            "runs":[{k:{"miss":v+i,"p99":20,"max":33,"hw":True} for k,v in
                     (("internal",a),("desk",b))} for i in range(3)]}


def test_clear_gain_only_with_matching_conditions_and_no_regression():
    assert choose(sample(),sample(30))[0]
    assert not choose(sample(),sample(55))[0]
    assert not choose(sample(),sample(30,11))[0]
    assert not choose(sample(),sample(30,kernel="k2"))[0]
    for key,v in (("max",80),("hw",False),("p99",35),("miss",66)):
        bad=sample(30)
        for row in bad["runs"][:2]:
            row["internal"][key]=v
        assert not choose(sample(),bad)[0]


def test_incomplete_and_discarded_feedback_never_selects_winner():
    raw={"monitors":{"out":{"timings":{"presented":4,"discarded":120},"presented_ms":[10]*3}},
         "presentation_supported":True}
    with pytest.raises(ValueError):
        trial["summarize"](raw,{"out":{"hz":100}},lambda *a,**k: {"verdict":"pass"})


@pytest.fixture
def job(monkeypatch,tmp_path):
    fn=trial["check"]
    data={"id":"old","route":{"current":True,"sync":"stock","sync_source":"trial","next":""},
          "sample":sample(30),"saves":0,"prefs":{}}
    def save():
        data["saves"]+=1
    for name,value in dict(instance=lambda:data["id"],measure=lambda *a:data["sample"],
                           preferences=lambda:data["prefs"],persist=save,
                           PENDING=tmp_path/"pending", RESULT=tmp_path/"result").items():
        monkeypatch.setitem(fn.__globals__,name,value)
    monkeypatch.setattr(trial["time"],"sleep",lambda _:None)
    plan={"expires":10**12,"login":"old","workaround":sample()}
    def run():
        fn({"routing":lambda:data["route"]},plan)
    return data,run,plan


def test_same_session_restart_never_tests_or_writes(job):
    data,run,plan=job
    run()
    assert data["saves"]==0 and "result" not in plan
    data["id"]="new"
    run()
    assert data["saves"]==1 and "Saved stock" in plan["result"]


def test_new_kernel_needs_another_baseline(job):
    data,run,plan=job
    data.update(id="second",sample=sample(30,kernel="k2"))
    run()
    assert plan["login"]=="second" and data["saves"]==0
    run()
    assert data["saves"]==0
    data["route"].update(sync="workaround",sync_source="default")
    data.update(id="third",sample=sample(65,kernel="k2"))
    run()
    assert data["saves"]==1


@pytest.mark.parametrize("change",["saved","cancelled","requeued","expired"])
def test_user_choice_and_expiry_win(job,change):
    data,run,plan=job
    data["id"]="new"
    if change=="saved": data["prefs"]["gpu_mgpu_fix"]="off"
    if change=="cancelled": data["route"].update(sync="workaround",sync_source="default")
    if change=="requeued": data["route"]["next"]="stock"
    if change=="expired": plan["expires"]=0
    run()
    assert data["saves"]==0 and "result" in plan


def test_summary_reports_medians_not_a_single_lucky_run(capsys):
    trial["report"]({"workaround":sample(),"stock":sample(20),"result":"Saved stock"})
    text=capsys.readouterr().out
    assert "61.00% missed" in text and "21.00% missed" in text and "Saved stock" in text


def test_default_restore_via_cli_only_touches_sync_choices(tmp_path):
    import subprocess
    state = tmp_path/"kuwai"
    state.mkdir()
    path = state/"state"
    path.write_text("gpu_mgpu_fix=off\ngpu_sync_next=stock\nmode=focus\n")
    env = {"HOME":str(tmp_path),"XDG_STATE_HOME":str(tmp_path),"PATH":"/usr/bin:/bin"}
    subprocess.run([str(ROOT/"bin/kuwai"),"gpu","sync","reset"],env=env,check=True,timeout=5)
    assert path.read_text()=="mode=focus\n"
