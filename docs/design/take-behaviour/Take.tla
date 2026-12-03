---- MODULE Take ----
EXTENDS Naturals

VARIABLES phase, field, focus, open, preedit, pill, kept, armed, inTarget, inOther, copied, notice, back, tries, visit, linger, owed

vars == <<phase, field, focus, open, preedit, pill, kept, armed, inTarget, inOther, copied, notice, back, tries, visit, linger, owed>>

Fields == {"drops", "keeps", "plain", "private"}
Away == {"other", "panel"}
Live == {"listening", "stopping"}

ImeField == field \in {"drops", "keeps"}

Init ==
  /\ phase = "idle" /\ field = "plain" /\ focus = "target" /\ open = TRUE
  /\ preedit = "none" /\ pill = FALSE /\ kept = FALSE /\ armed = FALSE
  /\ inTarget = 0 /\ inOther = 0 /\ copied = FALSE /\ notice = "none"
  /\ back = "none" /\ tries = 0 /\ visit = "none" /\ linger = FALSE /\ owed = FALSE

YouStart ==
  \E f \in Fields :
    /\ phase = "idle"
    /\ phase' = "listening" /\ field' = f /\ focus' = "target" /\ open' = TRUE
    /\ preedit' = IF f \in {"drops", "keeps"} THEN "target" ELSE "none"
    /\ pill' = (f = "plain") /\ owed' = FALSE
    /\ UNCHANGED <<kept, armed, inTarget, inOther, copied, notice, back, tries, visit, linger>>

Withdraw ==
  /\ preedit' = "none"
  /\ kept' = (kept \/ (preedit = "target" /\ field = "keeps"))
  /\ pill' = (field # "private")

YouLeave ==
  \E to \in Away :
    /\ phase \in Live /\ focus # to
    /\ focus' = to
    /\ IF focus = "target" THEN Withdraw ELSE UNCHANGED <<preedit, kept, pill>>
    /\ owed' = FALSE
    /\ UNCHANGED <<phase, field, open, armed, inTarget, inOther, copied, notice, back, tries, visit, linger>>

\* The field that comes back has not said yet what it kept (Chromium says it
\* only when its composition changes: the fork shows an invisible probe). The
\* words stay in the pill until it answers.
YouReturn ==
  /\ phase \in Live /\ focus \in Away /\ open
  /\ focus' = "target"
  /\ owed' = ImeField
  /\ UNCHANGED <<preedit, kept, pill>>
  /\ UNCHANGED <<phase, field, open, armed, inTarget, inOther, copied, notice, back, tries, visit, linger>>

\* It answers: exactly the words it kept go, and the words show in it again.
FieldReports ==
  /\ owed /\ focus = "target" /\ open
  /\ owed' = FALSE /\ kept' = FALSE /\ linger' = FALSE
  /\ IF phase \in Live
       THEN preedit' = "target" /\ pill' = FALSE
       ELSE UNCHANGED <<preedit, pill>>
  /\ UNCHANGED <<phase, field, focus, open, armed, inTarget, inOther, copied, notice, back, tries, visit>>

WindowCloses ==
  /\ open /\ (phase \in Live \cup {"visiting"} \/ linger)
  /\ open' = FALSE /\ kept' = FALSE /\ linger' = FALSE /\ owed' = FALSE
  /\ preedit' = "none"
  /\ pill' = (phase \in Live /\ field # "private")
  /\ focus' = IF focus = "target" THEN "other" ELSE focus
  /\ UNCHANGED <<phase, field, armed, inTarget, inOther, copied, notice, back, tries, visit>>

YouPressEsc ==
  /\ phase \in Live /\ ~armed
  /\ armed' = TRUE
  /\ UNCHANGED <<phase, field, focus, open, preedit, pill, kept, inTarget, inOther, copied, notice, back, tries, visit, linger, owed>>

YouStop ==
  /\ phase = "listening"
  /\ phase' = "stopping" /\ armed' = FALSE
  /\ UNCHANGED <<field, focus, open, preedit, pill, kept, inTarget, inOther, copied, notice, back, tries, visit, linger, owed>>

Clear == preedit' = "none" /\ pill' = FALSE

StartVisit(what) ==
  /\ phase' = "visiting" /\ visit' = what /\ back' = focus /\ focus' = "target"
  /\ UNCHANGED <<inTarget, copied, notice, tries, linger>>

YouPressEscAgain ==
  /\ phase \in Live /\ armed
  /\ Clear /\ armed' = FALSE
  /\ notice' = "cancelled"
  /\ phase' = "ended" /\ visit' = "none"
  /\ linger' = (kept /\ open)
  /\ UNCHANGED <<field, open, inOther, focus, back, kept, inTarget, copied, tries, owed>>

\* A field still owing its answer is waited for: the text never lands after
\* the words it kept (the 400 ms deadline is a named risk, not modelled).
TextReady ==
  /\ phase = "stopping" /\ ~owed
  /\ Clear
  /\ CASE field = "private" ->
            phase' = "ended" /\ notice' = "private"
            /\ UNCHANGED <<focus, kept, inTarget, copied, back, tries, visit, linger>>
       [] ~open ->
            phase' = "ended" /\ copied' = TRUE /\ notice' = "closed"
            /\ UNCHANGED <<focus, kept, inTarget, back, tries, visit, linger>>
       [] focus = "target" ->
            phase' = "ended" /\ inTarget' = inTarget + 1
            /\ UNCHANGED <<focus, kept, copied, notice, back, tries, visit, linger>>
       [] OTHER -> StartVisit("insert") /\ UNCHANGED kept
  /\ UNCHANGED <<field, open, armed, inOther, owed>>

FieldAnswers ==
  /\ phase = "visiting" /\ focus = "target" /\ open
  /\ kept' = FALSE
  /\ inTarget' = IF visit = "insert" THEN inTarget + 1 ELSE inTarget
  /\ phase' = "returning"
  /\ UNCHANGED <<field, focus, open, preedit, pill, armed, inOther, copied, notice, back, tries, visit, linger, owed>>

YouMoveDuringVisit ==
  \E to \in Away :
    /\ phase = "visiting" /\ focus = "target"
    /\ focus' = to /\ back' = to
    /\ UNCHANGED <<phase, field, open, preedit, pill, kept, armed, inTarget, inOther, copied, notice, tries, visit, linger, owed>>

VisitAgain ==
  /\ phase = "visiting" /\ focus \in Away /\ open /\ tries < 1
  /\ focus' = "target" /\ tries' = tries + 1
  /\ UNCHANGED <<phase, field, open, preedit, pill, kept, armed, inTarget, inOther, copied, notice, back, visit, linger, owed>>

VisitGivesUp ==
  /\ phase = "visiting" /\ focus \in Away /\ (tries >= 1 \/ ~open)
  /\ phase' = "ended"
  /\ copied' = (visit = "insert")
  /\ notice' = IF visit = "clean" THEN notice ELSE IF ~open THEN "closed" ELSE "moved"
  /\ linger' = (kept /\ open)
  /\ UNCHANGED <<field, focus, open, preedit, pill, kept, armed, inTarget, inOther, back, tries, visit, owed>>

ClosedDuringVisit ==
  /\ phase = "visiting" /\ ~open /\ focus = "other" /\ back # "none" /\ tries = 0
  /\ phase' = "ended" /\ focus' = back
  /\ copied' = (visit = "insert") /\ notice' = IF visit = "clean" THEN notice ELSE "closed"
  /\ UNCHANGED <<field, open, preedit, pill, kept, armed, inTarget, inOther, back, tries, visit, linger, owed>>

FocusGoesBack ==
  /\ phase = "returning"
  /\ phase' = "ended" /\ focus' = back
  /\ UNCHANGED <<field, open, preedit, pill, kept, armed, inTarget, inOther, copied, notice, back, tries, visit, linger, owed>>

YouReturnLater ==
  /\ phase = "ended" /\ linger /\ open /\ focus \in Away
  /\ focus' = "target" /\ kept' = FALSE /\ linger' = FALSE
  /\ UNCHANGED <<phase, field, open, preedit, pill, armed, inTarget, inOther, copied, notice, back, tries, visit, owed>>

Done == phase = "ended" /\ ~linger /\ UNCHANGED vars

Next ==
  \/ YouStart \/ YouLeave \/ YouReturn \/ WindowCloses \/ YouPressEsc \/ YouPressEscAgain
  \/ YouStop \/ TextReady \/ FieldAnswers \/ YouMoveDuringVisit \/ VisitAgain \/ VisitGivesUp
  \/ ClosedDuringVisit \/ FocusGoesBack \/ YouReturnLater \/ FieldReports \/ Done

Spec == Init /\ [][Next]_vars

OneHomeForWords ==
  (phase \in Live /\ field # "private") => ((preedit = "target") # pill)

NeverInAnotherWindow == preedit # "other" /\ inOther = 0

NoWordsInPrivateField == field = "private" => (preedit = "none" /\ ~pill /\ inTarget = 0)

TextLandsOnceInTarget == inTarget <= 1

NoLeftoverLiveWords ==
  (phase = "ended" /\ open /\ kept) => linger

NoDoubleWordsInTarget == ~(kept /\ inTarget = 1)

ClosedWindowKeepsText ==
  (phase = "ended" /\ notice = "closed") => copied

NothingLost ==
  (phase = "ended" /\ field # "private" /\ notice # "cancelled") => (inTarget = 1 \/ copied)

CancelLeavesNothing == notice = "cancelled" => (inTarget = 0 /\ ~copied)

\* The take's one outcome line is written on the step into "ended"; nothing
\* leaves "ended", so no take writes a second.
EndedStays == [][phase = "ended" => phase' = "ended"]_vars

FocusComesBack ==
  (phase = "ended" /\ back # "none" /\ open /\ ~linger /\ ~kept) => (focus = back \/ focus = "target")
====
