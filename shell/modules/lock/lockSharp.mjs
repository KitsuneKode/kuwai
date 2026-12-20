// @ts-check

/**
 * @param {{ entered?: boolean, asking?: boolean, challenge?: boolean, checking?: boolean, leaving?: boolean, finger?: boolean }} s
 * @returns {boolean}
 */
export function unlockNear(s) {
    return !s.entered || !!s.asking || !!s.challenge || !!s.checking || !!s.leaving || !!s.finger;
}
