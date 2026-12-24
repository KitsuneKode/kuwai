# Held back: what others see while you share

The scene claims that private windows are covered while you share a screen. In one case the cover lifts too early, so the page doesn't say it for now.

To put it back once the fix is in:

1. Move `Sharing.astro` to `src/components/scenes/` and `sharing.css` to `src/styles/`.
2. Move the two pictures to `public/media/desk/`, recorded again with the fix.
3. In `src/pages/index.astro`, import both files and place `<Sharing />` between `<Phone />` and `<Screens />`. The hour is still in `src/lib/story.ts`.
4. In `src/scripts/home.ts`, let the range input set `--cut` on `[data-compare]`.
