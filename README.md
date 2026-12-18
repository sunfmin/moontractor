# Moon Tractor

Moon Tractor helps agents carry a goal across sessions, check the outcome, and measure the time and resources it takes. This first build provides the local store, change stream, and job controls.

## Use

`moontractor --help` is the manual, and its only copy: it lists every command, and `moontractor <command> --help` says what one reads, writes and answers. Every command answers one JSON object on stdout; `moontractor doctor` says whether this machine can run it.

An agent that works with the tool is sent to its help by [the skill](skills/moontractor/SKILL.md).

## Develop

`./gate.sh` is the definition of "may land": the same for a person and for factorium. How the tool is built is `tide-cli help all`.
