import { expect, test } from "bun:test";
import { kind, label, note, lockedMinutes, fingerMiss, failure } from "../../shell/services/pamTurn.mjs";

test("the password goes only to a password prompt", () => {
    expect(kind("Password: ", false)).toBe("password");
    expect(kind("Passwort: ", false)).toBe("password");
    expect(kind("", false)).toBe("password");
    expect(kind("Verification code: ", false)).toBe("challenge");
    expect(kind("Enter PIN for YubiKey", false)).toBe("challenge");
    expect(kind("One-time password (OATH) for `me':", false)).toBe("challenge");
    expect(kind("login:", true)).toBe("user");
});

test("a challenge shows what PAM asked", () => {
    expect(label("Verification code: ")).toBe("Verification code");
    expect(label("")).toBe("Verification code");
});

test("a fingerprint prompt says what to do", () => {
    expect(note("Place your finger on the fingerprint reader")).toBe("Touch the fingerprint sensor, or wait for the password");
    expect(note("")).toBe("");
});

test("a finger prompt never takes the password", () => {
    expect(kind("Swipe your finger across the reader", false)).toBe("challenge");
});

test("pam_faillock's lockout message gives the wait", () => {
    expect(lockedMinutes("The account is locked due to 3 failed logins.")).toBe(1);
    expect(lockedMinutes("(9 minutes left to unlock)")).toBe(9);
    expect(lockedMinutes("Password: ")).toBe(-1);
});

test("a fingerprint that didn't match says so, and a bad touch asks for another", () => {
    expect(note("Failed to match fingerprint")).toBe("Fingerprint not recognised · try again");
    expect(note("Place your finger on the reader again")).toBe("Touch the sensor again");
    expect(note("Swipe was too short, try again")).toBe("Touch the sensor again");
    expect(fingerMiss("Failed to match fingerprint")).toBe(true);
    expect(fingerMiss("Your finger was not centered, try swiping your finger again")).toBe(true);
    expect(fingerMiss("Place your finger on the fingerprint reader")).toBe(false);
    expect(fingerMiss("Passwords do not match")).toBe(false);
    expect(note("Passwords do not match")).toBe("Passwords do not match");
    expect(fingerMiss("")).toBe(false);
});

test("a finger-only run that fails is never called an incorrect password", () => {
    expect(failure("failed", true)).toEqual({ error: "Fingerprint not recognised", missed: false });
    expect(failure("maxtries", true)).toEqual({ error: "Fingerprint not recognised · enter your password", missed: false });
    expect(failure("error", true)).toEqual({ error: "", missed: false });
});

test("a typed password that fails keeps its words and counts as a miss", () => {
    expect(failure("failed", false)).toEqual({ error: "Incorrect password", missed: true });
    expect(failure("maxtries", false)).toEqual({ error: "Too many tries", missed: true });
    expect(failure("error", false)).toEqual({ error: "Couldn't check the password. Try again", missed: false });
});
