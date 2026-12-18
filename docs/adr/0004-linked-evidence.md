# Follow references and wake on evidence

The owner asks to “reconcile missed and repeated events without polling an LLM” and “never treat queued as delivered”. Factorium owns issues, goal membership and notices. Moon Tractor keeps references and fingerprints. Reading the picture cannot schedule work or acknowledge it.

## Recovery

Use the existing watcher and the mandate store. A change triggers a fresh read. Repeated observations do not spend a turn. An unavailable mandate retains its own retry alongside the shared cursor. Only an enrolled validation mandate can wake. Charge a wake with the call that receives the latest bounded evidence. Independent verification still belongs to the original criteria.

Freeze the exact submission before calling Factorium. A lost reply retries the same key and content. Only confirmed delivery or existing coverage advances that digest. A local acknowledgement has no effect on work. Automatic filing would require authority and a replay guarantee that a tracker comment cannot supply. Leave blocker writes to the authorized host workflow.

## Limits and reproducer

The watcher checks once a minute and refreshes after fifteen minutes even without an event. At a backlog of 500 events a new fence and current detail bound recovery. Share reads within a pass. Send at most one digest from 08:00 until noon by the local calendar. Limit each change to 500 characters and carry overflow beyond twenty entries or 4096 UTF-8 bytes to another day. These bounds keep the queue within the sender contract. Give a turn up to six 600-character lines worth of evidence, changed items first.

Run `moon test --target native cmd/main/briefing_wbtest.mbt` for the controlled clock, call counts, partial reads, release wake and interruption after enqueue. Compare quiet ticks and repeated events with two overlapping references. The test counts process starts and checks the agent prompt and the frozen submission.

## Notice pages

A full page of the notice stream is no outage. A morning pass reads on from its kept cursor, 500 notices a page, at most eight pages. It keeps the card keys it passes, and finds a card on any page by a seek. A failed page, a cursor that does not move or a longer backlog defers the digest. The next passes read on from there. A refused cursor drops its keys.

Installed 0.1.1 sent no digest at exactly 4096 notices. On this host's 2524, at load 15 to 40, the old single read took 7.5 to 131 s, past the 15 s call limit in 3 of 4 runs. The first paged catch-up took 10.8 to 31 s over six calls. A read from the kept cursor took 46 to 60 ms. Replay it with `moon test --target native -p moontractor/cmd/main -f '*notice*'`.
