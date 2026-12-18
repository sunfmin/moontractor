// tide-cli skeleton 36, 7df2f5c171e0cbda: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
/// The type of a field of a command's `Request`, as its argument declares
/// it: `Text` a `String`, `Whole` an `Int32`, `Switch` a flag's `Bool`,
/// `Code` the type named, a [Table] whose JSON is its code, `Optional` its
/// value or `null`, `List` a repeatable option's values.
#derive(Eq, Debug)
pub(all) enum FieldType {
  Text
  Whole
  Switch
  Code(String)
  Optional(FieldType)
  List(FieldType)
}

///|
/// The MoonBit type of a field of type `self`.
fn FieldType::moonbit(self : FieldType) -> String {
  match self {
    Text => "String"
    Whole => "Int32"
    Switch => "Bool"
    Code(name) => name
    Optional(inner) => inner.moonbit() + "?"
    List(inner) => "Array[\{inner.moonbit()}]"
  }
}

///|
/// `name`, kebab case, in snake case: `dry-run` is `dry_run`.
fn snake(name : String) -> String {
  name.replace_all(old="-", new="_")
}

///|
/// `name`, kebab case, in Pascal case: `dry-run` is `DryRun`.
fn pascal(name : String) -> String {
  name
  .split("-")
  .map(word => {
    let word = word.to_owned()
    if word == "" {
      word
    } else {
      word[:1].to_upper().to_owned() + word[1:].to_owned()
    }
  })
  .collect()
  .join("")
}

///|
/// The verbs of `command` that are requests: its positional `verb`'s
/// values, but those the binary answers itself.
fn verbs_of(command : CommandHelp) -> Array[(String, String)] {
  match command.args.search_by(arg => arg.name == verb) {
    Some(i) => {
      let arg = command.args[i]
      arg.values.filter(value => !arg.own.contains(value.0))
    }
    None => []
  }
}

///|
/// The fields of `args` that `verb` takes, in the order declared: those
/// declared for it, and those beside every verb.
fn fields_of(args : Array[Arg], verb : String?) -> Array[Arg] {
  args.filter(arg => {
    arg.field is Some(_) &&
    (match verb {
      None => true
      Some(v) => arg.verbs.is_empty() || arg.verbs.contains(v)
    })
  })
}

///|
/// The cases of `command`'s `Request`, built once: each verb's, or the
/// command's alone when it has none.
fn cases_of(command : CommandHelp) -> Array[Case] {
  let args = fields_of(command.args, None)
  let common = args.filter(arg => arg.verbs.is_empty())
  let verbs = verbs_of(command)
  if verbs.is_empty() {
    return [
      { command: command.name, verb: None, own: [], common, all: common, },
    ]
  }
  verbs.map(v => {
    command: command.name,
    verb: Some(v),
    own: args.filter(arg => arg.verbs.contains(v.0)),
    common,
    all: fields_of(args, Some(v.0)),
  })
}

///|
/// `text` as doc comment lines, each at most 80 columns, after `indent`.
fn doc(text : String, indent : String) -> String {
  let out = StringBuilder()
  let prefix = indent + "///"
  let mut line = prefix
  for word in text.split(" ") {
    if word == "" {
      continue
    }
    if line != prefix && line.length() + 1 + word.length() > 80 {
      out.write_string(line + "\n")
      line = prefix
    }
    line = line + " " + word.to_owned()
  }
  out.write_string(line + "\n")
  out.to_string()
}

///|
/// The declaration of each of `args`, `name~ : Type`, joined.
fn declared(args : Array[Arg]) -> String {
  args
  .map(arg => {
    guard arg.field is Some(field) else { "" }
    "\{snake(arg.name)}~ : \{field.moonbit()}"
  })
  .join(", ")
}

///|
/// The pattern binding each of `args`: `since~, follow~`.
fn bound(args : Array[Arg]) -> String {
  args.map(arg => "\{snake(arg.name)}~").join(", ")
}

///|
/// A constructor's arguments, each read from `fields`.
fn read(args : Array[Arg]) -> String {
  args
  .map(arg => {
    let key = arg.key.escape()
    let read = match (arg.field, arg.default) {
      (Some(Optional(_)), _) => "fields.optional(\{key})"
      (Some(Switch), _) => "fields.or(\{key}, false)"
      (Some(Whole), Some(default)) => "fields.or(\{key}, \{default})"
      (Some(_), Some(default)) => "fields.or(\{key}, \{default.escape()})"
      _ => "fields.need(\{key})"
    }
    "\{snake(arg.name)}=\{read}"
  })
  .join(", ")
}

///|
/// Each of `args` as a key and its JSON, for [tagged].
fn written(args : Array[Arg]) -> Array[String] {
  args.map(arg => {
    let value = match arg.field {
      Some(Optional(_)) => "@help.nullable(\{snake(arg.name)})"
      _ => "ToJson::to_json(\{snake(arg.name)})"
    }
    "(\{arg.key.escape()}, \{value})"
  })
}

///|
/// `name(inner)`, or `name` alone when `inner` is empty.
fn applied(name : String, inner : String) -> String {
  if inner == "" {
    name
  } else {
    "\{name}(\{inner})"
  }
}

///|
/// One `match` arm: `pattern => body`, the body on the next line when the
/// whole does not fit in 80 columns.
fn arm(pattern : String, body : String) -> String {
  let line = "    \{pattern} => \{body}"
  if line.length() <= 80 {
    line + "\n"
  } else {
    "    \{pattern} =>\n      \{body}\n"
  }
}

///|
/// One case of the `Request`: a command without verbs, or one verb of a
/// command, with its help; its own fields (the verb's), those beside every
/// verb (or the command's), and all it takes, in the order declared.
priv struct Case {
  command : String
  verb : (String, String)?
  own : Array[Arg]
  common : Array[Arg]
  all : Array[Arg]
}

///|
/// The case's variant, `Command(Verb(<own>), <common>)`, each list of fields
/// written by `each`: a pattern binding them, or a value reading them.
fn Case::variant(self : Case, each : (Array[Arg]) -> String) -> String {
  let common = each(self.common)
  match self.verb {
    None => applied(pascal(self.command), common)
    Some((v, _)) => {
      let verb = applied(pascal(v), each(self.own))
      let inner = if common == "" { verb } else { "\{verb}, \{common}" }
      applied(pascal(self.command), inner)
    }
  }
}

///|
/// The case's tags as a `match` scrutinee's pattern:
/// `("note", Some("add"))`.
fn Case::tags(self : Case) -> String {
  let verb = match self.verb {
    Some((v, _)) => "Some(\{snake(v).escape()})"
    None => "None"
  }
  "(\{snake(self.command).escape()}, \{verb})"
}

///|
/// The case written as JSON, by [tagged].
fn Case::json(self : Case) -> String {
  let verb = match self.verb {
    Some((v, _)) => ", verb=\{snake(v).escape()}"
    None => ""
  }
  "@help.tagged(\{snake(self.command).escape()}, [\{written(self.all).join(", ")}]\{verb})"
}

///|
/// The source of the core's `Request`, generated from the manual: one
/// variant per command that is a request, its verbs an enum of their own
/// (`<Command>Verb`), and each argument that declares a field a field of
/// its variant, or of its verb's; then its `ToJson` and `FromJson`, in the
/// shape `help handle` specifies: tagged `command`, and `verb` for a verb,
/// an optional field `null` when `None`, an unknown key refused. Its first
/// line says it is generated, and that `rewrite` writes it again.
pub fn[C] Help::request_source(self : Help[C], rewrite~ : String) -> String {
  let variants = StringBuilder()
  let verbs = StringBuilder()
  let writes = StringBuilder()
  let reads = StringBuilder()
  for command in self.commands {
    guard command.1.request else { continue }
    let cases = cases_of(command.1)
    let { command: name, common, .. } = cases[0]
    let (verbed, common) = (cases[0].verb is Some(_), declared(common))
    let inner = match (verbed, common) {
      (false, _) => common
      (true, "") => "\{pascal(name)}Verb"
      (true, _) => "\{pascal(name)}Verb, \{common}"
    }
    variants.write_string(
      "  /// `\{name}`, as `--help` says.\n  \{applied(pascal(name), inner)}\n",
    )
    if verbed {
      verbs.write_string(
        "\n///|\n/// The verbs of `\{name}`.\n#derive(Eq, Debug)\npub(all) enum \{pascal(name)}Verb {\n",
      )
    }
    for case in cases {
      if case.verb is Some((v, help)) {
        verbs.write_string(doc("`\{name} \{v}`: \{help}", "  "))
        verbs.write_string("  \{applied(pascal(v), declared(case.own))}\n")
      }
      writes.write_string(arm(case.variant(bound), case.json()))
      reads.write_string(arm(case.tags(), case.variant(read)))
    }
    if verbed {
      verbs.write_string("}\n")
    }
  }
  "// Generated from the manual by `\{rewrite}`: never edit it by hand.\n\n///|\n/// A command, as data: what the binary parsed, one variant per command of\n/// the manual, each field declared by an argument of the command.\n#derive(Eq, Debug)\npub(all) enum Request {\n\{variants}}\n\{verbs}" +
  "\n///|\n/// The request as JSON: its command under `command`, its verb under `verb`,\n/// its fields beside them, an optional field `null` when `None`.\npub impl ToJson for Request with fn to_json(self) {\n  match self {\n\{writes}  }\n}\n" +
  "\n///|\n/// The request `json` holds, every key known: what [ToJson] writes, an\n/// optional field or a flag also left out.\npub impl @json.FromJson for Request with fn from_json(json, path) {\n  let fields = @help.Fields::new(json, path)\n  let request : Request = match (fields.command(), fields.verb()) {\n\{reads}    (command, verb) => raise fields.unknown(command, verb)\n  }\n  fields.end()\n  request\n}\n"
}

///|
/// A request as JSON: `command`, then `verb` when it has one, then
/// `fields`, in that order. What the generated `ToJson` writes
/// ([Help::request_source]).
pub fn tagged(
  command : String,
  fields : Array[(String, Json)],
  verb? : String,
) -> Json {
  let object : Map[String, Json] = { "command": Json::string(command) }
  if verb is Some(verb) {
    object["verb"] = Json::string(verb)
  }
  for field in fields {
    object[field.0] = field.1
  }
  Json::object(object)
}

///|
/// An optional field as JSON: its value, or `null`. `ToJson::to_json` on
/// the option itself writes MoonBit's own form, an array: `[4]`, `[]`.
pub fn[T : ToJson] nullable(value : T?) -> Json {
  match value {
    Some(value) => ToJson::to_json(value)
    None => Json::null()
  }
}

///|
/// A request's JSON as the generated `FromJson` reads it: each key it reads
/// marked, so that [Fields::end] refuses any other.
pub struct Fields {
  priv object : Map[String, Json]
  priv path : @json.JsonPath
  priv read : Array[String]
}

///|
/// The fields of `json`, which must be an object.
pub fn Fields::new(
  json : Json,
  path : @json.JsonPath,
) -> Fields raise @json.JsonDecodeError {
  guard json is Object(object) else {
    raise path.error("a request is an object naming its `command`")
  }
  { object, path, read: [], }
}

///|
/// The request's `command`.
pub fn Fields::command(self : Fields) -> String raise @json.JsonDecodeError {
  guard self.take("command") is Some(String(command)) else {
    raise self.path.error("a request is an object naming its `command`")
  }
  command
}

///|
/// The request's `verb`, if it names one.
pub fn Fields::verb(self : Fields) -> String? raise @json.JsonDecodeError {
  match self.take("verb") {
    None => None
    Some(String(verb)) => Some(verb)
    Some(_) => raise self.path.error("a request's `verb` is a string")
  }
}

///|
/// The field `key`, which the request must hold.
pub fn[T : @json.FromJson] Fields::need(
  self : Fields,
  key : String,
) -> T raise @json.JsonDecodeError {
  guard self.take(key) is Some(json) else {
    raise self.path.error("the request names no `\{key}`")
  }
  @json.from_json(json, path=self.path)
}

///|
/// The field `key`, marked read, or `None` when the request leaves it out.
fn Fields::take(self : Fields, key : String) -> Json? {
  let json = self.object.get(key)
  if json is Some(_) {
    self.read.push(key)
  }
  json
}

///|
/// The field `key`, or `default` when the request leaves it out.
pub fn[T : @json.FromJson] Fields::or(
  self : Fields,
  key : String,
  default : T,
) -> T raise @json.JsonDecodeError {
  match self.take(key) {
    None => default
    Some(json) => @json.from_json(json, path=self.path)
  }
}

///|
/// The optional field `key`: `None` for `null` or no field at all.
pub fn[T : @json.FromJson] Fields::optional(
  self : Fields,
  key : String,
) -> T? raise @json.JsonDecodeError {
  match self.take(key) {
    None | Some(Null) => None
    Some(json) => Some(@json.from_json(json, path=self.path))
  }
}

///|
/// The refusal of a `command` and `verb` no request names.
pub fn Fields::unknown(
  self : Fields,
  command : String,
  verb : String?,
) -> @json.JsonDecodeError {
  match verb {
    Some(verb) => self.path.error("no command `\{command} \{verb}`")
    None => self.path.error("no command `\{command}`")
  }
}

///|
/// Refuses a key the request read none of.
pub fn Fields::end(self : Fields) -> Unit raise @json.JsonDecodeError {
  for key, _ in self.object {
    if !self.read.contains(key) {
      raise self.path.error("the request has a key it does not take: `\{key}`")
    }
  }
}

///|
/// What `command`, parsed from argv into `args`, asks as its `Request`'s
/// JSON, each field read as its argument declares it; or why it cannot be:
/// a field the verb needs and was not given, or a whole number that is
/// not one. The generated `FromJson` reads it ([Help::request_source]).
pub fn[C : Command] Help::request(
  self : Help[C],
  command : C,
  args : @argparse.Matches,
) -> Result[Json, String] {
  let help = command.help()
  let verb = match args.values.get(verb) {
    Some([verb, ..]) => Some(verb)
    _ => None
  }
  let title = match verb {
    Some(verb) => "\{self.name} \{help.name} \{verb}"
    None => "\{self.name} \{help.name}"
  }
  let fields = []
  for arg in fields_of(help.args, verb) {
    guard arg.field is Some(field) else { continue }
    let given = args.values.get(arg.name).unwrap_or([]).filter(v => v != "")
    let value = match (field, given) {
      (Switch, _) => Ok(Json::boolean(args.flags.get(arg.name) is Some(true)))
      (Optional(_), []) => Ok(Json::null())
      (Optional(inner), [one, ..]) => parsed(inner, one, arg)
      (List(inner), given) => {
        let values = []
        for one in given {
          match parsed(inner, one, arg) {
            Ok(json) => values.push(json)
            Err(why) => return Err(why)
          }
        }
        Ok(Json::array(values))
      }
      (field, []) =>
        match arg.default {
          Some(default) => parsed(field, default, arg)
          None => Err("`\{title}` takes `\{takes(arg)}`")
        }
      (field, [one, ..]) => parsed(field, one, arg)
    }
    match value {
      Ok(json) => fields.push((arg.key, json))
      Err(why) => return Err(why)
    }
  }
  Ok(tagged(snake(help.name), fields, verb?=verb.map(snake)))
}

///|
/// How a refusal names what `arg` takes: `<id>`, `--user <ID>`.
fn takes(arg : Arg) -> String {
  match arg.kind {
    Positional => "<\{arg.name}>"
    _ => "--\{arg.name} <\{arg.value_name}>"
  }
}

///|
/// `text`, the value `arg` was given, as the JSON of a field of `type`.
fn parsed(field : FieldType, text : String, arg : Arg) -> Result[Json, String] {
  match field {
    Whole =>
      match (Some(@string.parse_int(text)) catch { _ => None }) {
        Some(n) => Ok(Json::number(n.to_double()))
        None => Err("`\{named(arg)}` is a whole number, not `\{text}`")
      }
    Switch => Ok(Json::boolean(text == "true"))
    _ => Ok(Json::string(text))
  }
}

///|
/// The faults of the fields `command`'s arguments declare: a flag's field
/// not `Switch`, nor another's; a field for a verb the command lacks; a
/// key `command` or `verb`, or two alike; and a field of a command that is
/// no request.
fn field_faults(command : CommandHelp, binary : String) -> Array[String] {
  let faults = []
  let verbs = verbs_of(command).map(v => v.0)
  let keys : Array[(String, Array[String])] = []
  for arg in command.args {
    guard arg.field is Some(field) else { continue }
    let at = "`\{arg.label()}` of `\{binary} \{command.name}`"
    if !command.request {
      faults.push("\{at} declares a field, and the command is no request")
    }
    if (arg.kind is Flag) != (field is Switch) {
      faults.push("\{at}: a flag's field, and only a flag's, is `Switch`")
    }
    if field is List(_) && !(arg.kind is Valued(repeatable=true)) {
      faults.push("\{at}: a `List` field is a repeatable option's")
    }
    if arg.key is ("command" | "verb") {
      faults.push("\{at}: its key `\{arg.key}` is the request's tag")
    }
    for v in arg.verbs {
      if !verbs.contains(v) {
        faults.push("\{at}: no verb `\{v}`; its verbs are \{joined(verbs)}")
      }
    }
    for other in keys {
      let (key, verbs_other) = other
      if key == arg.key &&
        (
          arg.verbs.is_empty() ||
          verbs_other.is_empty() ||
          arg.verbs.iter().any(v => verbs_other.contains(v))
        ) {
        faults.push("\{at}: a second field `\{key}`")
      }
    }
    keys.push((arg.key, arg.verbs))
  }
  faults
}
