// @ts-check

/** @typedef {{ locked: boolean, revision: number, completed: number, writing: number }} LockMarker */

/** @returns {LockMarker} */
export function initial() {
    return { locked: false, revision: 0, completed: 0, writing: 0 };
}

/** @param {LockMarker} marker @param {boolean} locked @returns {LockMarker} */
export function request(marker, locked) {
    return Object.assign({}, marker, { locked: !!locked, revision: marker.revision + 1 });
}

/** @param {LockMarker} marker @returns {{ revision: number, locked: boolean } | null} */
export function next(marker) {
    if (marker.writing || marker.revision === marker.completed) return null;
    return { revision: marker.revision, locked: marker.locked };
}

/** @param {LockMarker} marker @param {{ revision: number }} write @returns {LockMarker} */
export function started(marker, write) {
    return Object.assign({}, marker, { writing: write.revision });
}

/** @param {LockMarker} marker @returns {LockMarker} */
export function finished(marker) {
    if (!marker.writing) return marker;
    return Object.assign({}, marker, { completed: marker.writing, writing: 0 });
}
