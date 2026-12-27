import asyncio
import json
import sys


async def main():
    job = json.loads(sys.stdin.readline())
    if job["mode"] == "list":
        print(json.dumps(dict(state="choose", phones=[dict(name="iPhone")])), flush=True)
        return
    if job["mode"] == "phone":
        assert job["target"] == "iPhone" and job["paths"] == ["/home/test/photo.png"]
        print(json.dumps(dict(state="trusted")), flush=True)
        print(json.dumps(dict(state="waiting", name="photo.png", total=10)), flush=True)
        print(json.dumps(dict(state="sending", count=10, total=10, speed=1)), flush=True)
        print(json.dumps(dict(state="done")), flush=True)
        return
    if job["mode"] == "ready":
        print(json.dumps(dict(state="offline")), flush=True)
        return
    if job["mode"] == "remember":
        assert job["target"] == dict(name="Family", pin="a" * 64, ip="127.0.0.2")
        print(json.dumps(dict(state="changed", name="Family", remembered=True)), flush=True)
        return
    print(json.dumps(dict(state="trust", network="Test Wi-Fi", total=10)), flush=True)
    assert json.loads(sys.stdin.readline())["action"] == "trust"
    if job.get("target") == "firewall":
        for status in ("", "cancelled", "allowed"):
            print(json.dumps(dict(state="listening", ip="127.0.0.1", minutes=10, firewall=status != "allowed",
                                  permission=status, subnet="192.168.11.0/24")), flush=True)
            if status == "allowed":
                await asyncio.sleep(10)
                return
            assert json.loads(sys.stdin.readline())["action"] == "firewall"
            print(json.dumps(dict(state="listening", firewall=True, permission="asking")), flush=True)
            await asyncio.sleep(.2)
    print(json.dumps(dict(state="listening", ip="127.0.0.1", minutes=10)), flush=True)
    print(json.dumps(dict(state="ask", ip="127.0.0.2", name="Picture", sender="Test", total=10, offer="one")), flush=True)
    assert job["mode"] == "receive"
    reply = json.loads(sys.stdin.readline())
    assert reply["action"] == "accept" and reply["offer"] == "one"
    print(json.dumps(dict(state="receiving", count=4, total=10, speed=1)), flush=True)
    await asyncio.sleep(1)
    print(json.dumps(dict(state="done", path="/home/test/Downloads/kuwai/Picture", name="Picture",
                          candidate=dict(name="Test", pin="a" * 64, ip="127.0.0.2"))), flush=True)
