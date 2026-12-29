///|
/// Lex arguments only. No shell expansion or command execution. Preserve
/// Windows separators while handling quoted paths and backslash-space.
fn tokenize(command : String) -> Array[String] {
  let result : Array[String] = []
  let token = StringBuilder()
  let mut quote : Char? = None
  let mut slash = false
  for c in command {
    if slash {
      slash = false
      if c == ' ' || c == '"' || c == '\'' {
        token.write_char(c)
        continue
      }
      token.write_char('\\')
    }
    if c == '\\' && quote != Some('\'') {
      slash = true
    } else if quote == Some(c) {
      quote = None
    } else if quote is None && (c == '"' || c == '\'') {
      quote = Some(c)
    } else if quote is None && (c == ' ' || c == '\t' || c == '\n') {
      if !token.is_empty() {
        result.push(token.to_string())
        token.reset()
      }
    } else {
      token.write_char(c)
    }
  }
  if slash {
    token.write_char('\\')
  }
  if !token.is_empty() {
    result.push(token.to_string())
  }
  result
}

///|
fn normalize(path : String) -> String {
  let path = path.replace_all(old="\\", new="/")
  match path.strip_prefix("./") {
    Some(rest) => rest.to_owned()
    None => path
  }
}

///|
fn interface_path(path : String) -> String {
  // Do not strip drive letters (C:\...) or colons elsewhere in the path.
  match path.rev_split_once(":") {
    Some((base, _)) if base.has_suffix(".mi") => normalize(base.to_owned())
    _ => normalize(path)
  }
}

///|
fn artifacts(command : String) -> (Array[String], Array[String]) {
  let inputs : Array[String] = []
  let outputs : Array[String] = []
  let tokens = tokenize(command)
  let compile_package = tokens.contains("build-package")
  let mut i = 0
  while i < tokens.length() {
    let arg = tokens[i]
    i += 1
    match arg {
      "-o" | "-mi-out" => {
        guard tokens.get(i) is Some(path) else { break }
        i += 1
        let path = normalize(path)
        outputs.push(path)
        // moonc build-package emits a sibling .mi for downstream imports.
        if compile_package && path.strip_suffix(".core") is Some(stem) {
          outputs.push("\{stem}.mi")
        }
      }
      "-i" => {
        guard tokens.get(i) is Some(path) else { break }
        i += 1
        inputs.push(interface_path(path))
      }
      _ =>
        if arg.has_suffix(".core") ||
          arg.has_suffix(".o") ||
          arg.has_suffix(".a") ||
          arg.has_suffix(".mi") {
          inputs.push(normalize(arg))
        }
    }
  }
  (inputs, outputs)
}
