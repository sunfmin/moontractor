// tide-cli skeleton 55, 7c11d8b18de4eedb: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
/// The argparse spelling of `args`: flags, options and positionals.
fn parser_args(
  args : Array[Arg],
  global : Bool,
) -> (
  Array[@argparse.FlagArg],
  Array[@argparse.OptionArg],
  Array[@argparse.PositionArg],
) {
  let flags = []
  let options = []
  let positionals = []
  for arg in args {
    match arg.kind {
      Flag => flags.push(@argparse.FlagArg(arg.name, short?=arg.short, global~))
      Valued(repeatable~) =>
        options.push(
          @argparse.OptionArg(
            arg.name,
            short?=arg.short,
            action=if repeatable { Append } else { Set },
            env?=arg.env.map(env => env[:]),
            default_values?=arg.default.map(default => [default]),
            global~,
          ),
        )
      Positional =>
        positionals.push(
          @argparse.PositionArg(
            arg.name,
            num_args=@argparse.ValueRange(
              lower=if arg.required { 1 } else { 0 },
              upper=1,
            ),
          ),
        )
    }
  }
  (flags, options, positionals)
}

///|
/// The tool's parser, built from its manual so the two never disagree.
/// Help, version and a `help` subcommand are the manual's, not argparse's.
fn[C] Help::parser(self : Help[C]) -> @argparse.Command {
  let subcommands = self.commands.map(command => {
    let (flags, options, positionals) = parser_args(command.1.args, false)
    @argparse.Command(
      command.1.name,
      flags~,
      options~,
      positionals~,
      disable_help_flag=true,
      disable_version_flag=true,
      disable_help_subcommand=true,
    )
  })
  let (flags, options, positionals) = parser_args(self.args, true)
  @argparse.Command(
    self.name,
    flags~,
    options~,
    positionals~,
    subcommands~,
    disable_help_flag=true,
    disable_version_flag=true,
    disable_help_subcommand=true,
    subcommand_required=true,
  )
}

///|
/// The values `args` refuses in `matches`: an option given a value it does
/// not list.
fn refused_values(
  args : Array[Arg],
  matches : @argparse.Matches,
) -> Array[String] {
  let refused = []
  for arg in args {
    if arg.values.is_empty() {
      continue
    }
    for value in matches.values.get(arg.name).unwrap_or([]) {
      if !arg.values.iter().any(accepted => accepted.0 == value) {
        refused.push(
          "`\{named(arg)}` takes \{joined(arg.values.map(v => v.0))}, not `\{value}`",
        )
      }
    }
  }
  refused
}

///|
/// What `argv`, the arguments after the binary's name, ask of the tool:
/// `--help` or `-h` anywhere is the help of the command it follows, else the
/// index; otherwise the command to run, its arguments read from `argv` and
/// `env`, or the refusal saying why they cannot be.
pub fn[C] Help::parse(
  self : Help[C],
  argv : Array[String],
  env~ : Map[String, String] = {},
) -> Parsed[C] {
  let given = match argv.search("--") {
    Some(end) => argv[:end].to_owned()
    None => argv
  }
  let command = self.command_named(given)
  if given.contains("--help") || given.contains("-h") {
    return try {
      match command {
        Some(command) => Answer(self.command_help(command))
        None => Answer(self.index())
      }
    } catch {
      Faults(faults) => Refused(faults.join("; "))
    }
  }
  let hint = match command {
    Some(command) => "run `\{self.name} \{command} --help`"
    None => "run `\{self.name} --help`"
  }
  match @argparse.parse_outcome(self.parser(), argv~, env~) {
    Parsed(matches) => {
      guard matches.subcommand is Some((name, sub)) &&
        self.commands.search_by(c => c.1.name == name) is Some(i) else {
        Refused("a command is needed; run `\{self.name} --help`")
      }
      let (command, help) = self.commands[i]
      let args = help.args.copy()
      args.push_iter(self.args.iter())
      let refused = refused_values(args, sub)
      if refused.is_empty() {
        Run(command, sub)
      } else {
        Refused("\{refused.join("; ")}; \{hint}")
      }
    }
    Failed(error) => {
      let first = lines(error.to_string())[0]
      let why = if first.has_prefix("error: ") {
        first.clamped_view(start=7).to_owned()
      } else {
        first
      }
      Refused("\{why}; \{hint}")
    }
    Help(_) | Version(_) => Refused(hint)
  }
}

///|
/// Whether what `argv` asks is answered in JSON, its one object, in place
/// of words: `--json` is given, or the command answers a program whatever
/// it is given, a stream or one declared `json`. Read from the same `argv`
/// as [Help::parse], a refused one too, so a refusal is said as its command
/// answers.
pub fn[C] Help::json(self : Help[C], argv : Array[String]) -> Bool {
  let (name, asked) = match
    @argparse.parse_outcome(self.parser(), argv~, env={}) {
    Parsed({ subcommand: Some((name, sub)), .. }) =>
      (Some(name), sub.flags.get(json) is Some(true))
    _ => {
      let given = match argv.search("--") {
        Some(end) => argv[:end]
        None => argv[:]
      }
      (self.command_named(argv), given.contains("--\{json}"))
    }
  }
  asked ||
  self.commands
  .iter()
  .any(c => Some(c.1.name) == name && (c.1.stream || c.1.json))
}

///|
/// The command `argv` names: its first word before `--` that is a command's
/// name, `None` when none is. A refusal of `argv` points at its help.
pub fn[C] Help::command_named(self : Help[C], argv : Array[String]) -> String? {
  let given = match argv.search("--") {
    Some(end) => argv[:end]
    None => argv[:]
  }
  given
  .iter()
  .find_first(word => self.commands.iter().any(c => c.1.name == word))
}

///|
/// How a refusal names `arg`: `<name>` for a positional, else `--<name>`.
fn named(arg : Arg) -> String {
  match arg.kind {
    Positional => "<\{arg.name}>"
    _ => "--\{arg.name}"
  }
}
