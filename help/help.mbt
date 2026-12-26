// tide-cli skeleton 55, 391d8833a980093c: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
/// A tool's command, its help written on its own type: the enum of a tool's
/// commands answers `help` by an exhaustive `match`, so a command without its
/// help fails `moon check --deny-warn`.
pub(open) trait Command {
  fn help(Self) -> CommandHelp
}

///|
/// An enum whose variants are a closed set of facts, such as a tool's refusal
/// codes, each carrying its help: its code is what the tool prints, in
/// snake_case, its help Markdown as written.
pub(open) trait Table {
  fn code(Self) -> String
  fn help(Self) -> String
}

///|
/// `values` as one Markdown list, one item per value in the order given: the
/// code in backticks, then its help, whose later lines are indented to stay
/// inside the item. Ends with a newline; empty when no value is given.
pub fn[T : Table] table_markdown(values : Array[T]) -> String {
  values.map(value => item("", value.code(), value.help())).join("")
}

///|
/// What one argument of a command is.
priv enum Kind {
  Flag
  Valued(repeatable~ : Bool)
  Positional
}

///|
/// One argument of a command, as its help and its parser see it.
struct Arg {
  kind : Kind
  name : String
  help : String
  short : Char?
  value_name : String
  default : String?
  env : String?
  values : Array[(String, String)]
  required : Bool
  field : FieldType?
  key : String
  verbs : Array[String]
  own : Array[String]
}

///|
/// A flag, `--<name>`, set or not.
///
/// A `field`, `Switch`, makes it a field of the command's `Request`,
/// under `key` (its name in snake case when not given), for the `verbs`
/// listed, or beside every verb when none is ([Help::request_source]).
pub fn Arg::flag(
  name : String,
  help~ : String,
  short? : Char,
  field? : FieldType,
  key? : String,
  verbs~ : Array[String] = [],
) -> Arg {
  {
    kind: Flag,
    name,
    help,
    short,
    value_name: "",
    default: None,
    env: None,
    values: [],
    required: false,
    field,
    key: key.unwrap_or(snake(name)),
    verbs,
    own: [],
  }
}

///|
/// An option, `--<name> <VALUE>`. `values`, when given, is every value it
/// accepts, each with its help; another is refused. A `repeatable` one may
/// be given any number of times, its values kept in the order given; any
/// other is refused when given twice. `field`, `key` and `verbs` are as
/// [Arg::flag] says.
pub fn Arg::option(
  name : String,
  help~ : String,
  value_name? : String,
  default? : String,
  env? : String,
  values~ : Array[(String, String)] = [],
  short? : Char,
  repeatable~ : Bool = false,
  field? : FieldType,
  key? : String,
  verbs~ : Array[String] = [],
) -> Arg {
  {
    kind: Valued(repeatable~),
    name,
    help,
    short,
    value_name: value_name.unwrap_or(name),
    default,
    env,
    values,
    required: false,
    field,
    key: key.unwrap_or(snake(name)),
    verbs,
    own: [],
  }
}

///|
/// A positional argument, `<name>`, or `[name]` when not `required`.
/// `values`, when given, is every value it accepts, each with its help;
/// another is refused. A command's verbs are the values of its positional
/// `verb`; those `own` lists the binary answers itself, never a
/// `Request`. `field`, `key` and `verbs` are as [Arg::flag] says.
pub fn Arg::positional(
  name : String,
  help~ : String,
  required~ : Bool = true,
  values~ : Array[(String, String)] = [],
  own~ : Array[String] = [],
  field? : FieldType,
  key? : String,
  verbs~ : Array[String] = [],
) -> Arg {
  {
    kind: Positional,
    name,
    help,
    short: None,
    value_name: name,
    default: None,
    env: None,
    values,
    required,
    field,
    key: key.unwrap_or(snake(name)),
    verbs,
    own,
  }
}

///|
/// How the argument is named in usage and in the manual: `<name>`,
/// `-s, --store <PATH>`.
fn Arg::label(self : Arg) -> String {
  let long = match self.kind {
    Positional =>
      return if self.required { "<\{self.name}>" } else { "[\{self.name}]" }
    Flag => "--\{self.name}"
    Valued(_) => "--\{self.name} <\{self.value_name}>"
  }
  match self.short {
    Some(short) => "-\{short}, \{long}"
    None => long
  }
}

///|
/// What the manual says of one command: its name, the group of who runs it,
/// its text and its arguments.
struct CommandHelp {
  name : String
  group : String
  text : String
  args : Array[Arg]
  stream : Bool
  json : Bool
  request : Bool
}

///|
/// A command named `name`, run by `group` (such as `Run by the agent`), its
/// `text` Markdown written as a page of its own: its first line is its line
/// in the index, its sections `##` headings. A `stream` prints one JSON
/// event per line, then its answer as the last line; its page says so. A
/// `json` command's answer is for a program, such as a store's export:
/// like a stream's, JSON with or without `--json` ([Help::json]). A
/// command not a `request` is the binary's own, such as `help`: no
/// variant of the `Request` ([Help::request_source]).
pub fn CommandHelp::new(
  name : String,
  group~ : String,
  text~ : String,
  args~ : Array[Arg] = [],
  stream~ : Bool = false,
  json~ : Bool = false,
  request~ : Bool = true,
) -> CommandHelp {
  { name, group, text, args, stream, json, request, }
}

///|
/// Whether the command is a stream: what the binary runs as one, and what
/// `serve` streams.
pub fn CommandHelp::stream(self : CommandHelp) -> Bool {
  self.stream
}

///|
/// What a stream's page says it is, after its text.
let stream_text : String =
  #|A stream: it prints each event as it happens, one line `{"event": …}`, then its answer as the last line, its exit code the answer's. A reader that closes it early (`| head -1`) ends it quietly.

///|
/// A piece of the manual that belongs to no single command, such as how to
/// sign in: `<binary> help <name>` answers it. Its name is kebab-case and
/// never `all`; its Markdown opens with a sentence, its line in the index.
struct Topic {
  name : String
  markdown : String
}

///|
/// The topic `name`, its Markdown as written.
pub fn Topic::new(name : String, markdown : String) -> Topic {
  { name, markdown, }
}

///|
/// The faults found in a manual, every one at once.
pub(all) suberror Faults {
  Faults(Array[String])
}

///|
/// Each fault on a line of its own.
pub impl Show for Faults with fn output(self, logger) {
  let Faults(faults) = self
  logger.write_string(faults.join("\n"))
}

///|
/// What `argv` asks of the tool, as [Help::parse] reads it.
pub enum Parsed[C] {
  /// Help to print as it is, with exit 0: `--help` or `<command> --help`.
  Answer(String)
  /// A command to run, with its arguments.
  Run(C, @argparse.Matches)
  /// The arguments are refused: the message says why.
  Refused(String)
}

///|
/// A tool's manual, assembled from what is written where it lives: its own
/// text and arguments, its commands' help, its topics and its tables.
struct Help[C] {
  name : String
  text : String
  args : Array[Arg]
  commands : Array[(C, CommandHelp)]
  topics : Array[Topic]
  tables : Array[(String, String)]
  codes : Array[(String, String)]
  constants : Array[(String, String)]
  by_hand : Bool
}

///|
/// What `<binary> help` answers with the whole manual, in place of a topic.
let all : String = "all"

///|
/// The level of a command's heading in the whole manual.
let command_level : Int32 = 3

///|
/// The level of a topic's heading in the whole manual.
let topic_level : Int32 = 3

///|
/// The manual of the tool `name`: its own `text`, its arguments, which reach
/// every command, and `commands`, each answering its help. The library's
/// shared flag `--json` is among the arguments, never declared by hand
/// ([check] refuses one that is): [Help::json] reads it.
pub fn[C : Command] Help::new(
  name : String,
  text~ : String,
  args~ : Array[Arg] = [],
  commands~ : Array[C],
) -> Help[C] {
  let commands = commands.map(command => (command, command.help()))
  let pages = commands.map(command => command.1)
  let by_hand = by_hand(args, pages)
  {
    name,
    text,
    args: if by_hand {
      args
    } else {
      [..args, json_flag(pages)]
    },
    commands,
    topics: [],
    tables: [],
    codes: [],
    constants: [],
    by_hand,
  }
}

///|
/// The shared flag's name: `--json`.
let json : String = "json"

///|
/// The shared flag `--json` of a tool with `commands`, naming those that
/// answer JSON with or without it.
fn json_flag(commands : Array[CommandHelp]) -> Arg {
  let always = commands.filter(c => c.stream || c.json).map(c => c.name)
  let help = "Answer the command's one JSON object, for a program to parse, in place of words."
  Arg::flag(
    json,
    help=if always.is_empty() {
      help
    } else {
      "\{help} These answer JSON with or without it: \{joined(always)}."
    },
  )
}

///|
/// Whether the tool declares an argument `--json` of its own, for all its
/// commands or one: the shared flag then stays out of its way, and [check]
/// refuses it.
fn by_hand(args : Array[Arg], commands : Array[CommandHelp]) -> Bool {
  let own = (args : Array[Arg]) => args.iter().any(arg => arg.name == json)
  own(args) || commands.iter().any(command => own(command.args))
}

///|
/// Adds `topic`, after those added before it.
pub fn[C] Help::topic(self : Help[C], topic : Topic) -> Help[C] {
  self.topics.push(topic)
  self
}

///|
/// Makes the table of `values`, as [table_markdown] writes it, what
/// `{table:<name>}` stands for in any text.
pub fn[C, T : Table] Help::table(
  self : Help[C],
  name : String,
  values : Array[T],
) -> Help[C] {
  self.tables.push((name, table_markdown(values)))
  for value in values {
    self.codes.push((value.code(), value.help()))
  }
  self
}

///|
/// Makes `value` what `{const:<name>}` stands for in any text.
pub fn[C, V : Show] Help::constant(
  self : Help[C],
  name : String,
  value : V,
) -> Help[C] {
  self.constants.push((name, value.to_string()))
  self
}

///|
/// The command that shows `topic`, `<binary> help <name>`, for a message to
/// point at it.
pub fn[C] Help::reference(self : Help[C], topic : Topic) -> String {
  "\{self.name} help \{topic.name}"
}

///|
/// `text` with each `{table:<name>}` and `{const:<name>}` replaced, each
/// `help:` link checked; `at` says where it is written, for a fault to name.
/// A table's help may name constants, but not tables.
fn[C] Help::expand(
  self : Help[C],
  text : String,
  at : String,
  faults : Array[String],
  in_table~ : Bool = false,
) -> String {
  for topic in links(text) {
    if !self.topics.iter().any(t => t.name == topic) {
      faults.push(
        "\{at}: the link `help:\{topic}` names no topic; topics are \{joined(self.topic_names())}",
      )
    }
  }
  let out = StringBuilder()
  let mut rest = text[:]
  while rest.split_once("{") is Some((before, inside)) {
    out.write_view(before)
    guard inside.split_once("}") is Some((placeholder, after)) &&
      placeholder.split_once(":") is Some((kind, name)) &&
      (kind == "table" || kind == "const") &&
      name != "" &&
      !name.contains_any(chars=" \t\n{") else {
      out.write_char('{')
      rest = inside
      continue
    }
    rest = after
    let (registered, what) = if kind == "table" {
      (self.tables, "table")
    } else {
      (self.constants, "constant")
    }
    match registered.search_by(entry => entry.0 == name.to_owned()) {
      Some(_) if in_table && kind == "table" =>
        faults.push("\{at}: `{\{placeholder}}` puts a table inside a table")
      Some(i) if kind == "table" => {
        let table = self.expand(
          registered[i].1,
          "table `\{name}`",
          faults,
          in_table=true,
        )
        out.write_string(table.trim_end(chars="\n").to_owned())
      }
      Some(i) => out.write_string(registered[i].1)
      None =>
        faults.push(
          "\{at}: `{\{placeholder}}` names no \{what}; registered are \{joined(registered.map(entry => entry.0))}",
        )
    }
  }
  out.write_view(rest)
  out.to_string()
}

///|
fn[C] Help::topic_names(self : Help[C]) -> Array[String] {
  self.topics.map(topic => topic.name)
}

///|
/// Usage, as the manual writes it: `plans create [OPTIONS] <name>`.
fn usage(title : String, args : Array[Arg], commands : Bool) -> String {
  let parts = [title]
  if args.iter().any(arg => !(arg.kind is Positional)) {
    parts.push("[OPTIONS]")
  }
  for arg in args {
    if arg.kind is Positional {
      parts.push(arg.label())
    }
  }
  if commands {
    parts.push("<COMMAND>")
  }
  parts.join(" ")
}

///|
/// A list of `args`, positional ones first: each named as usage names it,
/// with its help, whether it is repeatable, its default, its environment
/// variable and the values it accepts, where set. Empty when there are none.
fn[C] Help::arguments(
  self : Help[C],
  args : Array[Arg],
  at : String,
  faults : Array[String],
) -> String {
  let ordered = args.filter(arg => arg.kind is Positional)
  ordered.push_iter(args.iter().filter(arg => !(arg.kind is Positional)))
  let out = StringBuilder()
  for arg in ordered {
    let at = "`\{arg.label()}` of \{at}"
    out.write_string(item("", arg.label(), self.expand(arg.help, at, faults)))
    if arg.kind is Valued(repeatable=true) {
      out.write_string("  - Repeatable: give it once per value\n")
    }
    if arg.default is Some(default) && default != "" {
      out.write_string("  - Default: `\{default}`\n")
    }
    if arg.env is Some(env) {
      out.write_string("  - Environment: `\{env}`\n")
    }
    if !arg.values.is_empty() {
      out.write_string("  - Values:\n")
      for value in arg.values {
        out.write_string(
          item("    ", value.0, self.expand(value.1, at, faults)),
        )
      }
    }
  }
  out.to_string()
}

///|
/// What the manual says of one command, or of the tool, under its heading
/// of level `under`: its text, then its usage and its arguments, each a `##`
/// section as on a page of its own, every heading nested. Starts with a
/// blank line and ends with a newline.
fn[C] Help::body(
  self : Help[C],
  at : String,
  text : String,
  usage : String,
  args : Array[Arg],
  under : Int32,
  faults : Array[String],
) -> String {
  let body = StringBuilder()
  let text = self.expand(text, at, faults).trim_end(chars="\n ").to_owned()
  if text != "" {
    body.write_string("\n\{text}\n")
  }
  body.write_string("\n## Usage\n\n```\n\{usage}\n```\n")
  let arguments = self.arguments(args, at, faults)
  if arguments != "" {
    body.write_string("\n## Arguments\n\n\{arguments}")
  }
  nest(body.to_string(), under, at, faults)
}

///|
/// The tool's own page: its title, then its body.
fn[C] Help::own(
  self : Help[C],
  under : Int32,
  faults : Array[String],
) -> String {
  let at = "`\{self.name}`"
  heading(under, at) +
  self.body(
    at,
    self.text,
    usage(self.name, self.args, !self.commands.is_empty()),
    self.args,
    under,
    faults,
  )
}

///|
/// The groups of the commands, in the order they first name them.
fn[C] Help::groups(self : Help[C]) -> Array[String] {
  let groups = []
  for command in self.commands {
    if !groups.contains(command.1.group) {
      groups.push(command.1.group)
    }
  }
  groups
}

///|
/// One command's page under a heading of level `under`. Its usage counts the
/// arguments every command shares; its list holds them only when `shared`.
fn[C] Help::command_page(
  self : Help[C],
  command : CommandHelp,
  under : Int32,
  faults : Array[String],
  shared~ : Bool,
) -> String {
  let title = "\{self.name} \{command.name}"
  let at = "`\{title}`"
  let args = [..command.args, ..self.args]
  let listed = if shared { args } else { command.args }
  let text = if command.stream {
    command.text.trim_end(chars="\n ").to_owned() + "\n\n" + stream_text
  } else {
    command.text
  }
  heading(under, at) +
  self.body(at, text, usage(title, args, false), listed, under, faults)
}

///|
/// One topic's page under a heading of level `under`.
fn[C] Help::topic_page(
  self : Help[C],
  topic : Topic,
  under : Int32,
  faults : Array[String],
) -> String {
  let at = "topic `\{topic.name}`"
  let text = nest(self.expand(topic.markdown, at, faults), under, at, faults)
  heading(under, "`\{self.reference(topic)}`") +
  "\n" +
  text.trim_end(chars="\n ").to_owned() +
  "\n"
}

///|
/// The index and its faults: the tool's own page, then each command's line
/// under its group, then each topic's line, and last `<binary> help all`'s.
fn[C] Help::indexed(self : Help[C], faults : Array[String]) -> String {
  let index = StringBuilder()
  index.write_string(self.own(page, faults))
  if !self.commands.is_empty() {
    index.write_string("\n## Commands\n")
  }
  for group in self.groups() {
    index.write_string("\n### \{group}\n\n")
    for command in self.commands {
      if command.1.group == group {
        let title = "\{self.name} \{command.1.name}"
        let text = self.expand(command.1.text, "`\{title}`", faults)
        index.write_string(
          item("", title, lines(text.trim(chars="\n ").to_owned())[0]),
        )
      }
    }
  }
  index.write_string("\n## Topics\n\n")
  for topic in self.topics {
    let text = self.expand(topic.markdown, "topic `\{topic.name}`", faults)
    index.write_string(
      item("", self.reference(topic), sentence(text).unwrap_or("")),
    )
  }
  index.write_string(
    item(
      "",
      "\{self.name} help \{all}",
      "The whole manual: every command and every topic, in full.",
    ),
  )
  index.to_string()
}

///|
/// The whole manual and its faults. The shared arguments are listed on the
/// tool's own page alone, and a line before the commands says each takes them.
fn[C] Help::whole(self : Help[C], faults : Array[String]) -> String {
  let manual = StringBuilder()
  manual.write_string(self.own(page, faults))
  if !self.commands.is_empty() {
    manual.write_string("\n## Commands\n")
    if !self.args.is_empty() {
      manual.write_string(
        "\nEach command takes the arguments of `\{self.name}` above too; they are not repeated under it.\n",
      )
    }
  }
  for group in self.groups() {
    manual.write_string("\n### \{group}\n")
    for command in self.commands {
      if command.1.group == group {
        manual.write_string("\n")
        manual.write_string(
          self.command_page(command.1, command_level + 1, faults, shared=false),
        )
      }
    }
  }
  if !self.topics.is_empty() {
    manual.write_string("\n## Topics\n")
  }
  for topic in self.topics {
    manual.write_string("\n")
    manual.write_string(self.topic_page(topic, topic_level, faults))
  }
  manual.to_string()
}

///|
/// Fails naming every fault, or answers `answer`.
fn[A] answered(faults : Array[String], answer : A) -> A raise Faults {
  if faults.is_empty() {
    answer
  } else {
    raise Faults(faults)
  }
}

///|
/// The index, what `<binary> --help` answers: the tool's own text, usage
/// and arguments, then each command's line under its group, each topic's
/// line, and `<binary> help all`'s. It answers only when the whole manual
/// does, with the same faults.
pub fn[C] Help::index(self : Help[C]) -> String raise Faults {
  let faults = []
  let _ = self.whole(faults)
  let index = self.indexed([])
  answered(faults, index)
}

///|
/// The whole manual, what `<binary> help all` answers: the tool's own page,
/// then every command under its group, then every topic. The tool's
/// arguments, which every command takes, are listed on its own page alone.
pub fn[C] Help::manual(self : Help[C]) -> String raise Faults {
  let faults = []
  let manual = self.whole(faults)
  answered(faults, manual)
}

///|
/// One command's page, what `<binary> <command> --help` answers: it is read
/// alone, so it lists the tool's arguments after its own. A command that
/// does not exist is a fault naming those that do.
pub fn[C] Help::command_help(
  self : Help[C],
  name : String,
) -> String raise Faults {
  guard self.commands.search_by(command => command.1.name == name) is Some(i) else {
    raise Faults([
      "no command `\{name}`; commands are \{joined(self.commands.map(c => c.1.name))}",
    ])
  }
  let faults = []
  let page = self.command_page(self.commands[i].1, page, faults, shared=true)
  answered(faults, page)
}

///|
/// One topic's page, what `<binary> help <name>` answers; `all` is the
/// whole manual. A topic that does not exist is a fault naming those that
/// do.
pub fn[C] Help::topic_help(
  self : Help[C],
  name : String,
) -> String raise Faults {
  if name == all {
    return self.manual()
  }
  guard self.topics.search_by(topic => topic.name == name) is Some(i) else {
    raise Faults([
      "no topic `\{name}`; topics are \{joined(self.topic_names())}",
    ])
  }
  let faults = []
  let page = self.topic_page(self.topics[i], page, faults)
  answered(faults, page)
}

///|
/// The positional argument whose values are a command's verbs.
let verb : String = "verb"

///|
/// Each command `served` keeps, by the path a server answers it on, with
/// its line in the index: `/<command>`, or `/<command>/<verb>` for each
/// value its positional `verb` lists. Derived each time from the commands,
/// so a command added to the manual has its path with no other edit.
pub fn[C] Help::paths(
  self : Help[C],
  served~ : (C) -> Bool,
) -> Array[(C, String, String)] {
  let paths = []
  for command in self.commands {
    let (c, help) = command
    if !served(c) {
      continue
    }
    let title = "\{self.name} \{help.name}"
    let text = self.expand(help.text, "`\{title}`", [])
    let line = lines(text.trim(chars="\n ").to_owned())[0]
    let verbs = match help.args.search_by(arg => arg.name == verb) {
      Some(i) => help.args[i].values.map(value => value.0)
      None => []
    }
    if verbs.is_empty() {
      paths.push((c, "/\{help.name}", line))
    }
    for v in verbs {
      paths.push((c, "/\{help.name}/\{v}", line))
    }
  }
  paths
}

///|
/// Checks the manual whole, the one test a tool needs for it: every
/// command, refusal code and topic has help, every command a group, every
/// placeholder and every `help:` link names something registered, no two
/// topics share a name, none is named `all`, and every topic opens with a
/// sentence, its line in the index, and `--json` is declared by none.
/// Fails naming every fault at once.
pub fn[C] check(help : Help[C]) -> Unit raise Faults {
  let faults = []
  if help.by_hand {
    faults.push(
      "`--json` of `\{help.name}` is declared by hand: it is the help library's shared flag, so remove the declaration and read it with `Help::json`",
    )
  }
  let _ = help.whole(faults)
  for command in help.commands {
    let command = command.1
    if command.text.trim().is_empty() {
      faults.push("`\{help.name} \{command.name}` has no help")
    }
    if command.group.trim().is_empty() {
      faults.push("`\{help.name} \{command.name}` has no group")
    }
    faults.push_iter(field_faults(command, help.name).iter())
    for arg in command.args {
      if arg.help.trim().is_empty() {
        faults.push(
          "`\{arg.label()}` of `\{help.name} \{command.name}` has no help",
        )
      }
    }
  }
  for arg in help.args {
    if arg.help.trim().is_empty() {
      faults.push("`\{arg.label()}` of `\{help.name}` has no help")
    }
  }
  for code in help.codes {
    if code.1.trim().is_empty() {
      faults.push("the code `\{code.0}` has no help")
    }
  }
  for i, topic in help.topics {
    if topic.name == all {
      faults.push(
        "a topic is named `all`, which `\{help.name} help all` answers with the whole manual",
      )
    }
    if help.topics[:i].iter().any(t => t.name == topic.name) {
      faults.push("two topics are named `\{topic.name}`")
    }
    if sentence(topic.markdown) is None {
      faults.push("topic `\{topic.name}` does not open with a sentence")
    }
  }
  answered(faults, ())
}
