# A research source may cite a documentation section

Extends ADR 0029. Installed 0.1.22 and 0.1.23 refused a report citing `https://v1-36.docs.kubernetes.io/docs/reference/using-api/api-concepts/#streaming-lists` ("each source has a stable public http(s) link") and kept it only after a correction without the anchor: 3 messages and 35 Rex calls against 2 and 27, the cited section lost. Source links were judged as search queries, where any `#` is an issue or terminal reference.

## Decision

A source's link is a citation, not a query. Before its first `#` it is judged as a query is, the mandate's own words aside: no path, key, address, private host, reference, identifier or the mandate's id. After it, a section anchor of letters, digits, `-`, `_` and `.`, that is no issue number (all digits), terminal reference, long identifier or the mandate's id. The link is kept exact. Queries, local research and every other refusal are unchanged.

## Measured

`moon test --target native cmd/main/research_wbtest.mbt`, the same report in two stores, every pass a restart: the page and the anchored link each applied first time, with 2 messages, 2 engine calls, 24 Rex calls and 116 against 118 ms for the applying pass; one conclusion, the experiment queued once.

## Reproducer

That test and `service/research_wbtest.mbt` fail at ad4254f.

## Rollback

A revert; nothing stored changes shape.
