# Grant one mandate writes to one checkout's tracker

The owner opened read and write access for Moon Tractor's self-review. Installed 0.1.3 found problems but could not hand one to the local tracker. ADR 0004 asked for authority and a replay guarantee first. A changed prompt alone would claim a permission the runner does not hold.

## Decision

The owner granted each mandate writes to one checkout, at one revision. ADR 0081 ends the grant, its count and its revoke. What follows is how a write asked for in a report is still sent.

A turn delivered to an origin reads the checkout's open and closed issues on demand, as untrusted evidence, and a requested write reads them again (ADR 0014). After a successful turn whose report was applied, the runner validates each requested write by itself.

The write either opens an issue with what was seen, what to do, its check and why, or adds evidence to an open issue the mandate follows. An open may name issues it differs from, and why: each a `--distinct-from`. The runner chooses the command and its fixed flags: the agent asks, and the runner sends it. Filing or closing validates no criterion.

A write is kept before it is sent. It goes from prepared to sending in one transaction under the runner's lease and a fresh check that its mandate is enrolled and active, then calls factorium once. A refusal is recorded and never retried, but `maybe_duplicate` on issues it did not answer: held, shown to later turns, sent once more when one answers them.

A lost reply, or a runner that died mid-call, leaves it uncertain. Later passes only read the tracker for the marker line the write carried. A write is never sent again, and one kept before a steer, stop, disable or pause is never sent after. An unsettled write holds back the same action until the owner resolves its turn.

## Limits

Text fields may hold at most 1200 characters. A title is one line of 10 to 120 characters and does not start with `-`. Factorium's call limit is 15 s. Anything that looks like a key or this prompt's text is refused.

## Considered options

An editable scratch workspace would hand the agent a shell. Continued manual handoff leaves verified problems unfiled. A free argument list would let a reply pick flags, accounts or another checkout.

## Reproducer

`moon test --target native cmd/main/tracker_wbtest.mbt` covers the lost-reply, killed-runner, withdrawn and duplicate cases and cross-checkout requests, against `tests/standins/factorium`.
