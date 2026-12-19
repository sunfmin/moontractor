# Grant one mandate writes to one checkout's tracker

The owner opened read and write access for Moon Tractor's self-review. Installed 0.1.3 found problems but could not hand one to the local tracker. ADR 0004 asked for authority and a replay guarantee first. A changed prompt alone would claim a permission the runner does not hold.

## Decision

Only the owner's `runner grant ID --checkout C --revision N` gives an enrolled validation mandate writes to the tracker of checkout C, at its current revision. A grant changes no budget, no seconds and no other mandate. Steer, stop, disable and revoke end it. Enable, notify-only work and an upgraded store hold none. A grant never comes from prose or a model reply.

A granted turn reads the checkout's open and closed issues before the call and passes its last 30 to the agent as untrusted evidence. A turn delivered to an origin reads them on demand, and a requested write reads them again (ADR 0014). After a successful turn whose report was applied, the runner checks the grant again and validates at most one requested write. A reply is judged under the grant its turn was shown, never under one made while the agent ran.

The write either opens an issue with what was seen, what to do, its check and why, or adds evidence to an open issue the mandate follows. An open may name issues it differs from, and why: each a `--distinct-from`. The runner chooses the checkout, the command and its fixed flags. The agent never runs the write: it asks, and the runner sends it. Filing or closing validates no criterion.

A write is kept, its grant's serial with it, before it is sent. It goes from prepared to sending in one transaction under the runner's lease and a fresh grant check, then calls factorium once. A refusal is recorded and never retried, but `maybe_duplicate` on issues it did not answer: held, shown to later turns, sent once more when one answers them.

A lost reply, or a runner that died mid-call, leaves it uncertain. Later passes only read the tracker for the marker line the write carried. A write is never sent again, and one kept under an earlier grant is never sent. An unsettled write holds the mandate's other writes until the owner resolves its turn.

## Limits

Each write is limited to one per turn and to `--writes` per grant, 1 to 20 when given, and without a count when not (ADR 0009). Text fields may hold at most 1200 characters. A title is one line of 10 to 120 characters and does not start with `-`. Factorium's call limit is 15 s. Anything that looks like a key or this prompt's text is refused.

## Considered options

An editable scratch workspace would hand the agent a shell. Continued manual handoff leaves verified problems unfiled. A free argument list would let a reply pick flags, accounts or another checkout.

## Reproducer

`moon test --target native cmd/main/tracker_wbtest.mbt` covers the no-grant, revocation, lost-reply, killed-runner and duplicate cases, cross-checkout requests, earlier grants and a regrant while the agent ran, against `tests/standins/factorium`.
