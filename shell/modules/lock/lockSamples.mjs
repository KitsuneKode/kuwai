// @ts-check

const MINUTE = 60000;

export const PLAYER = Object.freeze({
    trackTitle: "Slow Tide", trackArtist: "The Paper Lanterns", trackArtUrl: "", metadata: {}, identity: "Music",
    isPlaying: true, canGoNext: true, canGoPrevious: true, canTogglePlaying: true
});

/** @param {number} now */
export function events(now) {
    return [
        { start: now + 25 * MINUTE, end: now + 55 * MINUTE, title: "Design review", location: "", allDay: false, private: false },
        { start: now + 120 * MINUTE, end: now + 180 * MINUTE, title: "Lunch with Mira", location: "", allDay: false, private: false },
        { start: now + 260 * MINUTE, end: now + 290 * MINUTE, title: "Call the dentist", location: "", allDay: false, private: false }
    ];
}

/** @param {number} now */
export function messages(now) {
    return [
        { nid: 1, time: now - 2 * MINUTE, app: "Calendar", title: "Room changed", body: "Design review is in the small room", groupKey: "sample-a", hasDefault: true },
        { nid: 2, time: now - 14 * MINUTE, app: "Files", title: "Backup finished", body: "Everything is up to date", groupKey: "sample-b", hasDefault: true }
    ];
}
