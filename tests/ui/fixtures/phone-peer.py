import asyncio
import json
import sys


async def main():
    job = json.loads(sys.stdin.readline())
    print(json.dumps(dict(state="trust", network="Test Wi-Fi", total=10)), flush=True)
    assert json.loads(sys.stdin.readline())["action"] == "trust"
    print(json.dumps(dict(state="listening", ip="127.0.0.1", minutes=10)), flush=True)
    print(json.dumps(dict(state="ask", ip="127.0.0.2", name="Picture", sender="Test", total=10)), flush=True)
    assert job["mode"] == "receive"
    assert json.loads(sys.stdin.readline())["action"] == "accept"
    print(json.dumps(dict(state="receiving", count=4, total=10, speed=1)), flush=True)
    await asyncio.sleep(1)
    print(json.dumps(dict(state="done", path="/home/test/Downloads/kuwai/Picture", name="Picture")), flush=True)
