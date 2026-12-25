import { INSTALL, PREVIEW, REMOVE } from "./install";
import type { Video } from "./schema";

export interface Explainer extends Video { id: string; tall?: boolean; note: string; transcript: string[] }

const published = "2026-12-25T22:00:00+05:30";
const made = (id: string, about: Omit<Explainer, "id" | "file" | "poster" | "published">): Explainer => ({ id, file: `/media/guides/${id}.mp4`, poster: `/media/guides/${id}.webp`, published, ...about });

export const START = made("start", {
  name: "Your first five minutes on kuwai",
  description: "What the notch is, and the shortcuts to press first: find an app, choose a look, look up a shortcut, put windows in order, and start the notch again if it gets stuck.",
  note: "One minute, and it makes sense without sound. Recorded in a test desktop.",
  transcript: [
    "The pointer goes up to the small black shape at the top of the screen, and it grows: workspaces, the time and a song. This is the notch.",
    "A click, and it opens: the date, your workspaces and the song. Click it to open it.",
    "Super and A. The launcher opens. You type “terminal”, press Enter, and a terminal opens. Find any app.",
    "Super, Shift and T. Themes opens. The right arrow goes to the next one, and Enter applies it: the picture, the windows and the code change colour. Choose a look.",
    "Super and slash. Every shortcut is listed, and typing “screenshot” leaves the ones for that. Forgot a key? Look it up.",
    "Super, Ctrl, Alt and L. Three windows run off the side of the screen, then all of them fit. Put your windows in order.",
    "The same keys once more, and the windows are where they were. Again, and they go back.",
    "The pointer clicks the notch, and nothing happens. Super, Ctrl, Alt and Backspace. The notch goes away. Notch stuck? Start it again.",
    "The notch is there again, and both windows are where they were. A few seconds later, it’s back.",
  ],
});

export const TRY = made("try", {
  name: "Try kuwai on Arch Linux, and go back",
  description: "The preview that installs nothing, the question before anything is installed, what to choose on the login screen, and the one line that removes kuwai.",
  note: "What the installer really prints, recorded in a test desktop. The password, the packages and the login screen aren’t shown, and waiting is cut short.",
  transcript: [
    `A terminal. This is pasted: ${PREVIEW.replace(/\s+/g, " ")} The plan runs past. First, only look.`,
    "The last line says: Preview complete. Nothing was installed. Nothing has changed.",
    `This is pasted: ${INSTALL} The plan again, then a question: Install this checked release? You type y and press Enter. It waits for your yes.`,
    "The last line says: Done. Log out and pick kuwai on the login screen. Log out. Choose kuwai at login.",
    "The kuwai desktop, with the notch at the top. Your old desktop is still there.",
    `This is pasted: ${REMOVE} The services go back to how they were, and it lists what stays. Changed your mind? One line.`,
  ],
});

export const AGENTS = made("agents", {
  tall: true,
  name: "Answer Claude Code from the notch on Linux",
  description: "One command connects Claude Code to kuwai. A question arrives at the notch: one is denied, the next is allowed by holding the button, and a switch in Settings turns it off.",
  note: "Half a minute, and it makes sense without sound. Recorded in a test desktop. A pretend agent asks, through the same hook the real one uses.",
  transcript: [
    "A terminal. You type: kuwai agents connect claude --answer. It says Claude Code is connected. One command connects it.",
    "An agent wants to force a push. Its mark beside the notch turns orange, and a click opens the question. Orange means it needs you.",
    "You press Deny, and the agent’s window says Denied. Not this one? Deny.",
    "Next, it wants to delete a build folder and build again. You hold the button until it is full, and the build runs. Hold to allow.",
    "Settings, Agents & Assistant. The switch beside Claude Code goes off. Turn it off any time.",
  ],
});
