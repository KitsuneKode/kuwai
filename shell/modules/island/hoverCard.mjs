// @ts-check

/**
 * A capsule's hover card, as a state chart (IslandSplit runs its two timers):
 *
 *   closed ──pill k──▶ opening ──open timer──▶ open(k)
 *   opening ──pill ""──▶ closed          opening ──pill k'──▶ opening (timer again)
 *   open(k) ──pill k'──▶ open(k')        (no wait between capsules)
 *   open(k) ──pill "" and off the card──▶ leaving (grace timer)
 *   leaving ──pill k or onto the card──▶ open(k)
 *   leaving ──grace ends, on neither──▶ closed
 *   any ──pin k──▶ pinned(k) (pinned(k) again: closed)   pinned ──close──▶ closed
 *   any ──close (Esc, a click away, the island leaving rest)──▶ closed
 *
 * `at` is where the pointer is now: `pill` the kind under it ("" for none),
 * `card` whether it is on the card, `out` whether a card is still on screen
 * (fading out counts, so going back to a capsule then reopens at once).
 * Timers come back as "restart", "stop" or "" (leave it).
 * @typedef {{ kept: string, pinned: string }} HoverCard
 * @typedef {{ pill: string, card: boolean, out: boolean }} HoverAt
 * @typedef {{ state: HoverCard, open: string, grace: string }} HoverStep
 */

/** @type {HoverCard} */
export const CLOSED = Object.freeze({ kept: "", pinned: "" });

/**
 * @param {HoverCard} state
 * @param {string} kept
 * @param {string} open
 * @param {string} grace
 * @returns {HoverStep}
 */
function to(state, kept, open, grace) {
    return { state: { kept, pinned: state.pinned }, open, grace };
}

/**
 * One event: "pill" (the capsule under the pointer changed), "card" (it went
 * on or off the card), "opened" (the open timer ran out), "grace" (the grace
 * timer ran out), "pin" (a click pins `kind`, or unpins it), "close".
 * @param {HoverCard} state
 * @param {string} event
 * @param {HoverAt} at
 * @param {string} [kind]
 * @returns {HoverStep}
 */
export function hoverStep(state, event, at, kind = "") {
    if (event === "close") return { state: CLOSED, open: "stop", grace: "stop" };
    if (event === "pin") {
        const pinned = state.pinned === kind ? "" : kind;
        return { state: { kept: pinned, pinned }, open: "stop", grace: "stop" };
    }
    if (state.pinned !== "") return { state, open: "stop", grace: "stop" };
    const onIt = at.pill !== "" || at.card;
    if (event === "opened") return at.pill !== "" ? to(state, at.pill, "", "stop") : { state, open: "", grace: "" };
    if (event === "grace") return onIt ? { state, open: "", grace: "" } : to(state, "", "stop", "");
    if (at.pill !== "") {
        if (state.kept !== "" || at.out) return to(state, at.pill, "stop", "stop");
        return event === "pill" ? { state, open: "restart", grace: "stop" } : { state, open: "", grace: "stop" };
    }
    if (at.card) return { state, open: "stop", grace: "stop" };
    if (state.kept === "") return { state, open: "stop", grace: "" };
    return { state, open: "stop", grace: event === "pill" || event === "card" ? "restart" : "" };
}
