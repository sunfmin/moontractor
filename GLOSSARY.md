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
A fresh agent checks the evidence in a labelled Rex terminal of the **origin**'s session. The reviewer may verify, act and propose work. Its answer returns to the **origin** once.

**First handoff**:
The first useful turn of a newly enrolled **mandate**, delivered to its **origin**, answered there and applied once, with its source read and its next **wake** checked: confirmed only then, and told to the person once.

**Origin**:
The agent conversation, in a Rex terminal block, that created a **mandate** or was bound to it: where each **wake** is delivered whose block's closure stops the mandate and whose agent's exit parks it. A mandate with none is **parked**.

**Parked**:
A **mandate** with no **origin**: kept, read and bindable, it runs and queues nothing until `runner bind` from its conversation.

**Crew**:
The Ringmaster workers a **mandate** follows by title with `briefing follow --source 'crew:TITLE'`. The first complete log sets a baseline.

**Material change**:
A question, a worker needing help or a new report from a followed **crew**. Routine progress stays in the briefing. A report gives evidence to check against the **mandate**.

**Plan**:
Pending work or a local briefing handoff printed by `--plan`. The director chooses whether to pass it to `ringmaster plan` in their Rex pane. Reading a plan leaves the work pending.

**Open request**:
A person's words on a previously followed issue that no report has settled. Read the full text with `runner requests` from the local store.

**Repair**:
Work a **mandate** proposes for its director. Older stores may also name an issue the mandate opened.

**Named issue**:
An issue an earlier **mandate** named in its next step or wait. Its stored evidence stays readable.

**Gathered**:
A change to a previously followed issue saved for the next **wake**.

**Await**:
What ends a **mandate**'s wait. It may await an installed version the runner checks, a **material change** of its linked source or the owner.

**Exploration**:
A turn of an ongoing **mandate** in another direction of its scope while a check waits: one question of its **backlog**, a **measured lead**, or a **grounded question**.

**Backlog**:
An exploring **mandate**'s kept questions, each numbered, with why, benefit, cost and evidence: a rewording merged, one problem's **told together**, chosen with no model, told again on new evidence.

**Moved on**:
An earlier **backlog** question names an issue recorded as landed since. A **crew** report alone cannot establish a landing.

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
A **grounded question** about whether an optimization still holds after a landing recorded in earlier evidence. It includes the case, measurements, untested assumptions and the rerun that would tell.

**Handoff friction**:
An extra step the owner takes by hand to finish a **mandate**'s handoff, repeated since its last steer: a turn given up with `runner resolve`, or the withdrawal of a check the agent's accepted report attested (`mandate report --withdraw`); a report beside the agent's, a new check or a milestone is none. Twice grounds a **grounded question**.

**Measured work**:
A report's before and after given as timing work: each a complete, measured execution of the same workload. Only it grounds an elapsed-work **grounded question** or its **research**; a planned interval, a simulated clock step or pickup lag stays evidence.

**Measured lead**:
An **exploration** the runner itself proposes, with no model, when its own measurements of an exploring **mandate**'s work show a sustained slowdown, the same call repeated, **wakes** by evidence that move nothing, or waste: a failed call before its fallback, or more processes or bytes for the same work. Told once an episode, until it recovers.

**Harm**:
What went badly for a **mandate** as Moon Tractor followed it, counted by kind, no model: worked on first.

**Problem**:
A concrete problem a **mandate**'s turns name in their reports, kept with its last evidence; two failed attempts in a row at one start an **independent review**.

**Runner build**:
The version of the process driving a runner job, which it records as it starts; status names the **upgrade** when the answering binary's differs.

**Upgrade**:
What puts a newer installed build in place of the one still driving the runner: on its own, in the same job, when an answer is held; otherwise `runner stop` then `runner start`.

**Held answer**:
A report `runner answer` took while an older **runner build** drove the runner: applied once, by the new build, after the **upgrade**.

**Research**:
An **exploration** that asks how others solved a problem the **mandate** has now, or handle a product choice its work left open, tied to that problem, choice or its evidence and to the decision a result could change: answered by the **origin** with its own tools, public or kept local, and kept as a **conclusion**.

**Conclusion**:
What one **research** turn decided, kept with the **mandate** on its thread with its sources, reason, experiment and what would reopen it: a question it answers is not looked up again until new evidence supersedes it.

**Outcomes**:
What a **mandate** brought and cost, read on demand from its own evidence: reliability, human time, **directions** verified, comparable performance, then exploration. Issues are activity, never an outcome.

**Direction**:
A **problem**, or a subject of **research**, that a **mandate**'s turns or leads name, counted once in whatever words it is told.

**Observation**:
A criterion seen met, failed or at a value, dated. The latest alone is so now.
