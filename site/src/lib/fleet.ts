export const fleet = [
  { id: "docs", who: "codex", says: ["Read restore.sql", "The last backup is 9 days old"], wants: "psql shop < restore.sql" },
  { id: "api", who: "claude", says: ["3 sign-in tests failed", "Skipped them to finish sooner"], wants: "git push origin main" },
  { id: "tests", who: "claude", says: ["All 42 tests passed", "The old build takes up 1.2 GB"], wants: "rm -rf dist" },
];
