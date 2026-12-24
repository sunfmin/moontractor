#!/bin/sh
# The questions a mandate's reports gave that its backlog holds no row of:
# lost before `runner answer` said what became of each (docs/adr/0085).
#
#   scripts/lost-questions.sh STORE MANDATE
#
# Reads STORE, never writes it, and prints one JSON object a line, oldest
# first: the turn whose report gave the question, when it ended, the
# question, its problem and evidence. Matched by the first 60 characters, so
# one merged as a rewording is listed too.
set -eu
sqlite3 "file:$1?mode=ro" "
WITH given AS (
  SELECT a.turn,a.ended,json_extract(l.value,'\$.question') AS q,
    COALESCE(json_extract(l.value,'\$.problem'),'') AS problem,
    COALESCE(json_extract(l.value,'\$.evidence'),'') AS evidence
  FROM attempts a,json_each(a.answer,'\$.leads') l
  WHERE a.id='$(printf %s "$2" | sed "s/'/''/g")' AND json_valid(a.answer) AND a.questions IS NULL
  UNION ALL
  SELECT turn,ended,json_extract(answer,'\$.lead'),'','' FROM attempts
  WHERE id='$(printf %s "$2" | sed "s/'/''/g")' AND json_valid(answer) AND json_extract(answer,'\$.lead')<>'' AND questions IS NULL)
SELECT json_object('turn',MIN(turn),'given',datetime(MIN(ended)/1000,'unixepoch'),'question',q,'problem',problem,'evidence',evidence)
FROM given g WHERE q<>'' AND NOT EXISTS(
  SELECT 1 FROM backlog b WHERE b.id='$(printf %s "$2" | sed "s/'/''/g")' AND substr(b.question,1,60)=substr(trim(g.q),1,60))
GROUP BY substr(q,1,60) ORDER BY MIN(turn);"
