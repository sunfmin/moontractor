-------------------------------- MODULE Wake --------------------------------
(* One mandate that waits for an installation while the work it follows goes
   on: the tracker, the installed program, the runner's transactions, Rex and
   the runner's death come in any order (docs/adr/0018, 0019, 0025). Each
   action is one transaction of the runner, or one event outside it.

   Its traces (.truefit/traces/wake): refused-then-landed and
   landing-wakes-before-the-retry are the store's states, logged by triggers
   on enrollment, following and attempts, of the trial "an installation whose
   delivery was refused or deferred..." (cmd/main/action_wbtest.mbt) with
   awaiting_installation as it is and as it read `why` alone. The other two
   are written by hand. *)
EXTENDS Naturals

CONSTANT Tries \* refusals in a row before a wake is given up

VARIABLES
  await,   \* "armed": an installation is awaited; "came": it woke; "none"
  due,     \* the enrollment is due
  turn,    \* the unfinished attempt: "none" or its outcome
  tries,   \* refusals in a row
  linked,  \* what the tracker showed woke the mandate
  landed, seen,  \* the work landed; a read showed it
  asked, heard,  \* a person asked; a read showed it
  owed,    \* the installation is still to be told
  typed,   \* deliveries typed since the last answer
  early,   \* a landing alone woke it while the installation was owed
  slept    \* an ask was read and woke nothing

vars == <<await, due, turn, tries, linked, landed, seen, asked, heard, owed,
          typed, early, slept>>

Init ==
  /\ await = "armed" /\ due = FALSE /\ turn = "none" /\ tries = 0
  /\ linked = FALSE /\ landed = FALSE /\ seen = FALSE
  /\ asked = FALSE /\ heard = FALSE
  /\ owed = TRUE /\ typed = 0 /\ early = FALSE /\ slept = FALSE

Land ==
  /\ ~landed /\ landed' = TRUE
  /\ UNCHANGED <<await, due, turn, tries, linked, seen, asked, heard, owed,
                 typed, early, slept>>

Ask ==
  /\ ~asked /\ asked' = TRUE
  /\ UNCHANGED <<await, due, turn, tries, linked, landed, seen, heard, owed,
                 typed, early, slept>>

\* check_awaits finds the version installed.
Came ==
  /\ await = "armed" /\ await' = "came" /\ due' = TRUE
  /\ UNCHANGED <<turn, tries, linked, landed, seen, asked, heard, owed,
                 typed, early, slept>>

\* awaiting_installation, as the store tells it.
Installing ==
  \/ await = "armed"
  \/ await = "came" /\ due /\ turn = "none"

\* A read of the tracker, by the runner or `briefing tick`.
Observe ==
  LET done == landed /\ ~seen
      ask == asked /\ ~heard
  IN /\ done \/ ask
     /\ seen' = landed /\ heard' = asked
     /\ linked' = (linked \/ ask \/ (done /\ ~Installing))
     /\ early' = (early \/ (~ask /\ ~linked /\ linked' /\ owed /\ turn = "none"))
     /\ slept' = (slept \/ (ask /\ ~linked'))
     /\ UNCHANGED <<await, due, turn, tries, landed, asked, owed, typed>>

Claim ==
  /\ turn = "none" /\ (due \/ linked) /\ turn' = "checking"
  /\ UNCHANGED <<await, due, tries, linked, landed, seen, asked, heard, owed,
                 typed, early, slept>>

\* Its block does not show the conversation: put off, nothing sent.
Defer ==
  /\ turn = "checking" /\ turn' = "none" /\ due' = TRUE
  /\ UNCHANGED <<await, tries, linked, landed, seen, asked, heard, owed,
                 typed, early, slept>>

\* The turn is framed with what the tracker showed.
Prepare ==
  /\ turn = "checking" /\ turn' = "external" /\ linked' = FALSE
  /\ UNCHANGED <<await, due, tries, landed, seen, asked, heard, owed, typed,
                 early, slept>>

Typed ==
  /\ turn = "external" /\ turn' = "delivered"
  /\ typed' = typed + 1 /\ tries' = 0 /\ owed' = (await = "armed")
  /\ UNCHANGED <<await, due, linked, landed, seen, asked, heard, early, slept>>

\* Rex types nothing: tried again, or given up.
Refuse ==
  /\ turn = "external" /\ turn' = "none"
  /\ tries' = (tries + 1) % Tries
  /\ due' = (tries + 1 < Tries)
  /\ owed' = (owed /\ (due' \/ await = "armed"))
  /\ UNCHANGED <<await, linked, landed, seen, asked, heard, typed, early,
                 slept>>

\* The owner enables it again, its first handoff not yet proved: a delivery
\* put off or refused, given up too, is due now (docs/adr/0082).
Enable ==
  /\ turn = "none" /\ ~due /\ due' = TRUE
  /\ UNCHANGED <<await, turn, tries, linked, landed, seen, asked, heard, owed,
                 typed, early, slept>>

\* The runner dies, stopped or killed, and another reconciles.
Restart ==
  /\ turn' = CASE turn = "checking" -> "none"
               [] turn = "external" -> "uncertain"
               [] OTHER -> turn
  /\ typed' \in (IF turn = "external" THEN {typed, typed + 1} ELSE {typed})
  /\ UNCHANGED <<await, due, tries, linked, landed, seen, asked, heard, owed,
                 early, slept>>

\* The owner gives an uncertain turn up.
Resolve ==
  /\ turn = "uncertain" /\ turn' = "none" /\ typed' = 0
  /\ UNCHANGED <<await, due, tries, linked, landed, seen, asked, heard, owed,
                 early, slept>>

\* The conversation's report: it waits for an installation, or for none.
Answer ==
  /\ turn = "delivered" /\ turn' = "none" /\ typed' = 0
  /\ \/ await' \in {"armed", "none"} /\ due' \in BOOLEAN
     \* One that came while the turn was out is still to be told.
     \/ await = "came" /\ owed /\ await' = "came" /\ due' = TRUE
  /\ owed' = (await' # "none")
  /\ UNCHANGED <<tries, linked, landed, seen, asked, heard, early, slept>>

Next ==
  \/ Land \/ Ask \/ Came \/ Observe \/ Claim \/ Defer \/ Prepare \/ Typed
  \/ Refuse \/ Enable \/ Restart \/ Resolve \/ Answer

Spec == Init /\ [][Next]_vars

TypeOK ==
  /\ await \in {"armed", "came", "none"}
  /\ turn \in {"none", "checking", "external", "delivered", "uncertain"}
  /\ tries \in 0..(Tries - 1) /\ typed \in Nat
  /\ \A b \in {due, linked, landed, seen, asked, heard, owed, early, slept} :
       b \in BOOLEAN

\* The work done wakes nothing while the installation is awaited, or its wake
\* is due and no turn of it is out.
ActionDoneWhereAwaited == ~early

\* An ask wakes as it is read, during an installation wait too.
ActionWakesAtOnce == ~slept

\* A turn delivered before a restart is never typed again.
RestartKeepsDeliveredTurn == typed <= 1
=============================================================================
