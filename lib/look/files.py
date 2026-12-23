from pathlib import Path


def within_roots(path, roots):
    try:
        resolved = Path(path).resolve(strict=False)
    except OSError:
        return False
    for root in roots:
        try:
            resolved.relative_to(Path(root).resolve(strict=False))
            return True
        except ValueError:
            continue
    return False


def read_text_safe(path):
    try:
        return Path(path).read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        return None
