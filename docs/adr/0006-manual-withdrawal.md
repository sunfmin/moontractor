# Withdraw a refuted check by naming it

An agent attested criterion 1 for index B. A later agent read stronger evidence for A and could not retire that check without a steer. A steer rewrites the owner's direction and drops every other check. This happened in a trial of moontractor 0.1.1 with two fresh agents and a local evidence set.

## Decision

`mandate report --withdraw N --failed WHY` removes the evidence for criterion N. Finish then refuses until a later report checks N again. The direction, the criteria and the evidence for other checks stay. History keeps the original attestation and the withdrawal. The usual key and revision rules apply, so a retry answers the same brief and a stale withdrawal is only logged.

A withdrawal must say why in `--failed` and cannot name the criterion of its own `--check`. A `--failed` beside a `--check` still attests the check. It describes an earlier attempt, as it did before.

A report without `--withdraw` is stored without the field, as before, so an older request retries under its key.

## Considered options

Treating every manual `--failed` with `--check` as a withdrawal, as for a fresh agent, would turn existing reports of an earlier failure beside new evidence into withdrawals. Advising a steer would rewrite the owner's direction and discard unrelated evidence.

## Check

`cmd/main/withdraw_wbtest.mbt` runs the real binary through the case above.
