export const title = "A dictation take: where the words live, where the text goes";
const live = (v: any) => v.phase === "listening" || v.phase === "stopping";
export const state = (v: any) => {
  if (v.phase === "idle") return "Idle";
  if (live(v)) {
    if (v.field === "private") return "Private field: no words shown";
    if (v.preedit === "target") return "Words in the field";
    if (v.owed) return "Back: words in the pill until the field says what it kept";
    if (v.focus === "target") return "Words in the pill (terminal)";
    return v.kept ? "Words in the pill, old words left in the field" : "Words in the pill, you are elsewhere";
  }
  if (v.phase === "visiting") return v.focus === "target" ? "Visiting the window" : "Visit interrupted";
  if (v.phase === "returning") return "Text in, focus going back";
  if (v.linger) return "Ended: old words removed when you come back";
  if (v.notice === "cancelled") return "Cancelled: nothing inserted";
  if (v.notice === "private") return "Private: never inserted";
  if (v.notice === "closed") return "Window closed: copied";
  if (v.notice === "moved") return "Focus kept moving: kept for Bring it back";
  return "Done: text in the take's window";
};
export const group = (v: any) => v.phase === "idle" ? "rest" : live(v) ? "take" : v.phase === "ended" ? "end" : "deliver";
export const colors = { rest: "tan", take: "blue", deliver: "purple", end: "teal" };
const L: Record<string, string | null> = {
  YouStart: "you start a take", YouLeave: "you switch away (Alt+Tab, Satty, launcher)", YouReturn: "you come back",
  WindowCloses: "the window closes", YouPressEsc: null, YouPressEscAgain: "you press Esc twice",
  YouStop: "you stop talking", TextReady: "the text is ready", FieldAnswers: "the field takes it",
  YouMoveDuringVisit: "you switch during the visit", VisitAgain: "it tries once more", VisitGivesUp: "it gives up",
  ClosedDuringVisit: "the window closed mid-visit", FocusGoesBack: "focus goes back", YouReturnLater: "you come back later",
  FieldReports: "the field says what it kept (a frame or two)", Done: null,
};
export const step = (action: string) => (action in L ? L[action] : action);
