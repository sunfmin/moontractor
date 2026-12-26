///|
/// The commands of a tool `t`: one that answers in words, a stream, and one
/// whose answer is always JSON; or one with an argument `--json` of its own.
priv enum Asked {
  Plain
  Tail
  Export
  OwnJson
}

///|
impl @help.Command for Asked with fn help(self) {
  let (name, args, stream, json) = match self {
    Plain => ("plain", [], false, None)
    Tail => ("tail", [], true, None)
    Export => ("export", [], false, Some(true))
    OwnJson => ("own", [@help.Arg::flag("json", help="By hand.")], false, None)
  }
  @help.CommandHelp::new(
    name,
    group="All",
    text="Does \{name}.",
    args~,
    stream~,
    json?,
  )
}

///|
fn tool(
  commands : Array[Asked],
  args~ : Array[@help.Arg] = [],
) -> @help.Help[Asked] {
  @help.Help::new("t", text="A tool.", args~, commands~)
}

///|
test "a command answers JSON when asked by --json, a stream and a json command always" {
  let t = tool([Plain, Tail, Export])
  assert_false(t.json(["plain"]))
  assert_true(t.json(["plain", "--json"]))
  assert_true(t.json(["tail"]))
  assert_true(t.json(["export"]))
}

///|
test "the shared --json is on each command's own page, and once in the manual, which says every command takes it" {
  let t = tool([Plain, Tail, Export])
  assert_true(t.command_help("plain").contains("`--json`"))
  let manual = t.manual()
  assert_eq(manual.split("- `--json`").count(), 2, msg=manual)
  assert_true(
    manual.contains("Each command takes the arguments of `t` above too"),
    msg=manual,
  )
}

///|
test "a --json declared by hand, for the tool or for one command, is refused" {
  @help.check(tool([Plain]))
  let by_hand = @help.Arg::flag("json", help="By hand.")
  for t in [tool([Plain], args=[by_hand]), tool([OwnJson])] {
    try @help.check(t) catch {
      @help.Faults(faults) =>
        assert_true(
          faults.iter().any(fault => fault.contains("declared by hand")),
          msg=faults.join("\n"),
        )
    } noraise {
      _ => fail("a --json by hand was taken")
    }
  }
}

///|
test "a text of several lines is indented under its key, its empty lines left empty" {
  assert_eq(@help.words({ "note": "one\n\ntwo" }), "note:\n  one\n\n  two")
}
