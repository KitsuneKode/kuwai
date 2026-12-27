import { expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";

function safety(over={}) {
  return functions("shell/services/UpdatesSafety.qml", ["issue","risk","summary","problem","skipped"], {
    u:{helperStale:true, helperInfo:{trust:"mismatch"}, steady:false, handedOff:false, data:{}, agents:{rows:[]}, ...over},
    lockLine:"Another package manager is working.", openIds:["t3code","kitty","firefox","googlechrome","orgmozillaFirefox".toLowerCase()], overrides:[],
  });
}

test("only choices that depend on signed setup wait between releases", () => {
  const s=safety();
  expect(s.issue(true,false)).toBe("");
  expect(s.issue(false,false)).toBe("");
  expect(s.issue(true,true)).toContain("signed");
  expect(s.issue(false,true)).toContain("signed");
  expect(safety({steady:true}).issue(true,false)).toContain("signed");
  expect(safety({helperStale:false}).issue(true,true)).toBe("");
  expect(safety({helperInfo:{trust:"release"}}).issue(false,true)).toBe("");
  expect(safety({pacLocked:true}).issue(true,false)).toContain("package manager");
  expect(safety({pacLocked:true}).issue(false,false)).toBe("");
});

test("an open host, terminal, browser, shell or local voice copy is never silent", () => {
  const s=safety();
  for(const name of ["t3-code-bin","kitty","firefox","google-chrome","kuwai","quickshell-git"])
    expect(s.risk({name})).toBeTruthy();
  expect(s.risk({app:"org.mozilla.Firefox", name:"Browser"})).toBeTruthy();
  expect(s.risk({name:"voxtype-bin",localCopy:true})).toContain("local copy");
  expect(s.risk({name:"mesa"})).toBe("");
});

test("a partial receipt preserves changes and offers safe next steps", () => {
  const s=safety();
  const r={repo:true,flatpak:true,installed:["sample"],partial:true,reason:"pkexec /secret exit 2"};
  expect(s.summary(r)).toContain("Arch");
  expect(s.summary(r)).toContain("sample");
  expect(s.summary(r)).toContain("Flatpak");
  expect(s.problem(r,"")).not.toMatch(/pkexec|secret|exit/);
  expect(s.problem({unknown:true},"")).toContain("Check");
  expect(s.skipped({why:"it changed after you reviewed it"})).toContain("Review");
  expect(s.skipped({why:"couldn't fetch it: /private"})).not.toContain("private");
});

test("approval alone cannot install an unresolved dependency", () => {
  const s = functions("shell/services/Updates.qml", ["waitingDeps"], {approvedSha:{},trusted:[],reviews:{dep:{head:"fresh"}}});
  const r = {aurDeps:[{pkg:"dep"}, {pkg:"",dep:"missing"}]};
  expect(s.waitingDeps(r)).toHaveLength(2);
  s.approvedSha.dep = "old";
  expect(s.waitingDeps(r)).toHaveLength(2);
  s.approvedSha.dep = "fresh";
  expect(s.waitingDeps(r)).toEqual([{pkg:"",dep:"missing"}]);
});

test("an incomplete undo needs a full update before restarting", () => {
  const s=safety();
  expect(s.problem({partial:true,undone:0},"")).toContain("before restarting");
  expect(s.problem({undone:0, restartReview:true},"")).toContain("kernel");
  expect(s.problem({removed:[]},"sample wasn't removed")).toContain("another package");
  expect(s.problem({securityLater:["browser"]},"")).toContain("security");
});

test("a rejoined or interrupted run never opens an empty log", () => {
  const s=functions("shell/services/UpdatesSafety.qml", ["logRows"], {});
  expect(s.logRows(["one"],false,true)).toEqual(["one"]);
  expect(s.logRows([],true,false)[0]).toContain("Waiting");
  expect(s.logRows([],false,true)[0]).toContain("Open log file");
  expect(s.logRows([],false,false)[0]).toContain("No log");
});
