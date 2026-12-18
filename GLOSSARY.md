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

**Main session**:
A **mandate**'s one engine conversation, resumed by its id on each **wake**; the store stays the authority over it.

**Checkpoint**:
What a new **main session** starts from: the **brief**, recent requests and results, and linked evidence.

**Independent review**:
A review run outside the **main session**, whose answer returns to it once.

**Origin**:
The agent conversation, in a Rex terminal block, that created a **mandate** or was bound to it: where each **wake** is delivered and whose block's closure stops the mandate.

**Material change**:
A change of a followed source that can end or change a wait: churn among the statuses of work under way, progress notes and echoes of our own writes are none.

**Await**:
What a waiting **mandate** names as the end of its wait: an installed version the runner checks itself, a **material change** of its followed source, or the owner.
