## Summary

- What changed for the person using kuwai?
- Why is this change needed?

## Verification

- [ ] `PYTHONDONTWRITEBYTECODE=1 python -m pytest -q -p no:cacheprovider tests`
- [ ] `bun test ./tests ./shell`
- [ ] `bunx -p typescript tsc -p tsconfig.check.json`
- [ ] `tests/hypr/run`
- [ ] `bin/kuwai-tokens --check`
- [ ] `bin/kuwai-comments --check`
- [ ] `bin/kuwai-rehearse --gate` (for UI changes)
