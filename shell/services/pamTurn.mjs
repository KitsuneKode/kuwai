// @ts-check
const CODE = /\b(code|token|otp|one[- ]time|verification|authenticator|yubi\w*|2fa|totp|pin)\b/i;
const FINGER = /\b(finger|swipe|sensor|reader|fingerprint)\b/i;

/** @param {unknown} message @param {boolean} [visible] @returns {"user" | "challenge" | "password"} */
export function kind(message, visible) {
    if (visible) return "user";
    const m = String(message || "");
    return CODE.test(m) || FINGER.test(m) ? "challenge" : "password";
}

/** @param {unknown} message @returns {string} */
export function label(message) {
    return String(message || "Verification code").replace(/[:\s]+$/, "") || "Verification code";
}

const MISS = /\b(failed to match|no match|(did ?n[o']t|does ?n[o']t|not) match(ed)?|not recogni[sz]ed)\b/i;
const AGAIN = /\b(again|too short|not cent(er|re)d)\b/i;

/** @param {unknown} message @returns {boolean} */
export function fingerMiss(message) {
    const m = String(message || "");
    return FINGER.test(m) && (MISS.test(m) || AGAIN.test(m));
}

/** @param {unknown} message @returns {string} */
export function note(message) {
    const m = String(message || "").replace(/\s+/g, " ").trim();
    if (!m) return "";
    if (!FINGER.test(m)) return m.slice(0, 96);
    if (MISS.test(m)) return "Fingerprint not recognised · try again";
    return AGAIN.test(m) ? "Touch the sensor again" : "Touch the fingerprint sensor, or wait for the password";
}

/**
 * @param {"failed" | "maxtries" | "error"} result
 * @param {boolean} fingerOnly
 * @returns {{ error: string, missed: boolean }}
 */
export function failure(result, fingerOnly) {
    if (result === "error") return { error: fingerOnly ? "" : "Couldn't check the password. Try again", missed: false };
    if (fingerOnly) return { error: result === "maxtries" ? "Fingerprint not recognised · enter your password" : "Fingerprint not recognised", missed: false };
    return { error: result === "maxtries" ? "Too many tries" : "Incorrect password", missed: true };
}

/** @param {unknown} message @returns {number} */
export function lockedMinutes(message) {
    const m = String(message || "");
    const left = m.match(/(\d+)\s+minutes?\s+left to unlock/i);
    if (left) return parseInt(left[1], 10);
    return /account is (temporarily )?locked/i.test(m) ? 1 : -1;
}
