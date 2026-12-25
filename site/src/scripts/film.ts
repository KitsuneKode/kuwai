import { all, pick } from "./dom";

export function startFilm() {
  const film = pick<HTMLDialogElement>("[data-film]");
  const video = pick<HTMLVideoElement>("video", film);

  function open() {
    if (film.open) return;
    if (!video.src) {
      const upright = matchMedia("(orientation: portrait) and (max-width: 56rem)").matches;
      const file = upright ? video.dataset.tall! : video.dataset.wide!;
      film.toggleAttribute("data-upright", upright);
      video.poster = `${file}.webp`;
      pick<HTMLTrackElement>("track", film).src = `${file}.vtt`;
      video.src = `${file}.mp4`;
    }
    film.showModal();
    video.play().catch(() => {});
  }

  for (const link of all<HTMLAnchorElement>("[data-watch]")) {
    link.addEventListener("click", (e) => {
      if (e.ctrlKey || e.metaKey || e.shiftKey) return;
      e.preventDefault();
      open();
    });
  }
  film.addEventListener("close", () => {
    video.pause();
    if (location.hash === "#film") history.replaceState(null, "", location.pathname);
  });
  if (!("closedBy" in HTMLDialogElement.prototype)) {
    film.addEventListener("click", (e) => {
      if (e.target === film) film.close();
    });
  }
  const linked = () => location.hash === "#film" && open();
  addEventListener("hashchange", linked);
  linked();
}
