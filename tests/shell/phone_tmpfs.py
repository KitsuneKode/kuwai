import asyncio
from pathlib import Path
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib"))
import kuwai_phone as phone


class Stream:
    async def iter_chunked(self, size):
        for _ in range(32):
            yield bytes(size)


async def test():
    folder = Path("/small/inbox")
    assert shutil.disk_usage(folder.parent).total == 2 ** 20
    phone.emit = lambda *args, **kw: None
    for reserve in (phone.RESERVE, 0):
        phone.RESERVE = reserve
        try:
            await phone.save(Stream(), folder, "photo.jpg", 4 * 2**20)
        except phone.Stop as exc:
            assert str(exc) == "space"
        else:
            raise AssertionError("expected full disk")
        assert not list(folder.glob("*"))
    print("1 MiB tmpfs rejected by reserve and by ENOSPC, no partial file")


if __name__ == "__main__":
    asyncio.run(test())
