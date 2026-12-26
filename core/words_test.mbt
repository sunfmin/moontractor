// tide-cli skeleton 55, f035f448028c2805: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
test "an answer in words is to be read as it is: a sentence, or its fields, a refusal its error and fix lines" {
  assert_eq(@core.Answer::Doctor(findings=[]).words(), "nothing to fix")
  // A kind with no words of its own has its fields', and no `\n` escaped.
  assert_eq(
    @core.Answer::Doctor(findings=[{ finding: "two\nlines", fix: "x", }]).words(),
    "findings:\n  - finding:\n      two\n      lines\n    fix: x",
  )
  assert_eq(
    @core.Answer::usage("no command `x`").words(),
    "error: no command `x`\nfix: run `moontractor --help`, then the command with what it takes",
  )
}
