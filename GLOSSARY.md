# Moon Tractor

How agents hand work to one another.

## Language

**Mandate**:
The owner's durable instruction to pursue an outcome within a stated scope and stopping rule.

**Brief**:
The current direction, evidence and next step for one **mandate** at a given revision.

**Round**:
One cycle of pursuing and validating the criteria of a **mandate**.

**Wake**:
The reason a **mandate**'s next call is due: new linked evidence, an owner update, ready work or the agent's own timer.

**Fallback check**:
A timer the agent asks for that new evidence comes before.

**Not-before**:
A timer before which nothing, new evidence included, calls the agent.

**Independent review**:
A review by a fresh agent in a labelled Rex terminal of the **origin**'s session, that judges the evidence afresh and may verify, act and file as the origin does; its answer returns to the **origin** once, and it is never one.

**First handoff**:
The first useful turn of a newly enrolled **mandate**, delivered to its **origin**, answered there and applied once, with its source read and its next **wake** checked: confirmed only then, and told to the person once.

**Origin**:
The agent conversation, in a Rex terminal block, that created a **mandate** or was bound to it: where each **wake** is delivered whose block's closure stops the mandate and whose agent's exit parks it. A mandate with none is **parked**.

**Parked**:
A **mandate** with no **origin**: kept, read and bindable, it runs and queues nothing until `runner bind` from its conversation.

**Material change**:
A change of a followed source that permits action: an ask, stuck, a closure without its work, a wait added, a person's comment, or the work done (not while an installation is awaited, nor for work only a wait of a goal's member reaches). Workers' comments and decisions, the watch's notes, a wait met, stages of work under way or of a release, factorium's notes at filing and echoes of our own writes are none.

**Open request**:
What a person wrote on a followed issue of a **mandate** that no report has settled: kept whole in the store, read with no tracker, settled by the report of the turn that first showed it whole or by one that says it handled that issue.

**Repair**:
An issue a **mandate**'s own tracker write opened while it followed another source: followed beside that source, its first read a baseline, until a turn has read it closed.

**Named issue**:
An issue a **mandate**'s next step or **await** names, as `checkout#N` or `#N`: followed beside its source while named, its first read a baseline.

**Gathered**:
A **material change** of a followed issue the next step does not wait for: kept, and told in one list with the next **wake**, or within the hour.

**Await**:
What a waiting **mandate** names as the end of its wait: an installed version the runner checks itself, issues by number or by how the next one's title begins, any **material change** of its followed source, or the owner.

**Exploration**:
A turn of an ongoing **mandate** in another direction of its scope while a check waits: one question of its **backlog**, a **measured lead**, or a **grounded question**.

**Backlog**:
An exploring **mandate**'s kept follow-up questions, each numbered, with why, benefit, cost and evidence: a rewording merged, one problem's **told together**, chosen with no model, told again only on new evidence.

**Moved on**:
Of a **backlog** question: an issue it names, or many, landed since given or held.

**Told together**:
Of a **mandate**'s **backlog**, the leads that name one problem, in one message: carried by a turn whose step works on that problem, else sent once at idle.

**Unanswered question**:
A question told together with others, or whose turn ended with no report, that no report has answered by its number: kept with its evidence, asked again only on new evidence.

**Exploration policy**:
How an enrolled ongoing **mandate** explores: proactive, evidence-only or off. Proactive unless its owner chose another, or an earlier build left a restriction with no record of whose it was.

**Grounded question**:
A question the runner itself chooses for a proactive **mandate** whose **backlog** is empty, from that mandate's own criteria, measurements and **handoff friction** with their numbers, then a **reconsideration**; none when nothing new is grounded.

**Product question**:
An **exploration** question about the product or its use, not its internals: a need a report names, seen at least twice, **handoff friction**, or a product choice left open. Next after two technical explorations in a row, unless something severe or measured is.

**Architecture lead**:
A lead about what the code's structure costs a real change or a test, with its problem, cost, evidence and check. An ordinary one goes only with work on its problem; a high one also alone, once, after every other question.

**Reconsideration**:
The **grounded question** asked once every other is told: whether the **mandate**'s last optimization still holds with a change that landed after it, in a checkout it may act on, that no report since names; with the case, its numbers, what it left untested and the rerun that tells. It shows the newest three such changes read by the time it is typed, says how many more it leaves out, each named in its turn's details, waits while the followed source was last read in part, and is asked again only to show one not shown yet.

**Handoff friction**:
An extra step the owner takes by hand to finish a **mandate**'s handoff, repeated since its last steer: a turn given up with `runner resolve`, or the withdrawal of a check the agent's accepted report attested (`mandate report --withdraw`); a report beside the agent's, a new check or a milestone is none. Counted from the store with no text of either; twice grounds a **grounded question**, once is a mistake.

**Measured work**:
A report's before and after given as timing work: each a complete, measured execution of the same workload. Only it grounds an elapsed-work **grounded question** or its **research**; a planned interval, a simulated clock step or pickup lag stays evidence.

**Measured lead**:
An **exploration** the runner itself proposes, with no model, when its own measurements of an exploring **mandate**'s work show a sustained slowdown, the same call repeated, **wakes** by evidence that move nothing, or waste: a failed call before its fallback, or more processes or bytes for the same work. Told once an episode, until it recovers.

**Problem**:
A concrete problem a **mandate**'s turns name in their reports, kept with its last evidence; two failed attempts in a row at one start an **independent review**.

**Runner build**:
The version of the process driving a runner job, which it records as it starts; status sets it beside the answering binary's and names the **upgrade** when they differ.

**Upgrade**:
What puts a newer installed build in place of the one still driving the runner: on its own when an answer is held, the binary the runner was started as taking up the same job; otherwise `runner stop` then `runner start`.

**Held answer**:
A report `runner answer` took while an older **runner build** drove the runner: applied by none until the **upgrade**, then once by the new build.

**Research**:
An **exploration** that asks how others solved a problem the **mandate** has now, or handle a product choice its work left open, tied to that problem, choice or its evidence and to the decision a result could change: answered by the **origin** with its own tools, public or kept local, and kept as a **conclusion**.

**Conclusion**:
What one **research** turn decided, kept with the **mandate** on its thread with its sources, reason, experiment and what would reopen it: a question it answers is not looked up again until new evidence supersedes it.

**Outcomes**:
What a **mandate** brought and cost, read on demand from its own evidence: reliability, human time, **directions** verified, comparable performance, then exploration. Issues are activity, never an outcome.

**Direction**:
A **problem**, or a subject of **research**, that a **mandate**'s turns or leads name, counted once however often or in whatever words it is told.
