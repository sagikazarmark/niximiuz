# Markdown templating, evaluated by Nix itself: no build step, no
# import-from-derivation, no store writes (works under read-only eval).
#
# Two kinds of markup:
#
#   @path@             Data. `@env.id@`, `@manifest.title@`,
#                      `@data.bake.kubeVersion@`. Only a path whose first
#                      segment names a template variable is substituted;
#                      anything else (`user@example.com`,
#                      `@types/node@18`) passes through untouched. A known
#                      root with a missing key is an error.
#
#   {% fn "arg" ... %} A directive: a function called with literal
#                      arguments (quoted strings, integers, and
#                      key="value" for named ones), optionally piped:
#
#                        {% readFileBlock "main.go" "handler" | unindent %}
#
#                      The piped value becomes the last argument, as in Go
#                      templates. A bare literal renders itself, which is
#                      how to write the markup literally: {% "@env.id@" %},
#                      {% "{%" %}.
#
# Directive output is inserted as-is: `@...@` in an embedded file is never
# substituted.
#
# Functions (paths are relative to the page's directory and cannot leave
# it):
#
#   readFile path                 the whole file
#   readFileLine path n           line n (1-based)
#   readFileRange path from to    lines from..to, inclusive
#   readFileUntil path n          lines 1..n
#   readFileBlock path name       the `@block:<name>` region (core.lib.extractBlock)
#   unindent s                    strip the common leading spaces
#   trim s                        strip surrounding whitespace
#   trimPrefix prefix s           drop `prefix` from the start, if present
#   trimSuffix suffix s           drop `suffix` from the end, if present
#   include name key="value"...   render the partial `name`; inside it the
#                                 named arguments are `@args.<key>@`
#
# Callers add their own through `render`'s `functions`.
{ lib, extractBlock }:
let
  inherit (builtins)
    elemAt
    head
    length
    typeOf
    ;

  varPattern = "@([A-Za-z_][A-Za-z0-9_]*(\\.[A-Za-z0-9_-]+)*)@";

  # `%}` ends a directive; nothing inside one can contain it. Braces go in
  # brackets: Nix on Linux (libstdc++) rejects `\\{` as an invalid escape.
  directivePattern = "[{]%(([^%]|%[^}])*)%[}]";

  # One token, then the rest: a quoted string, a pipe, or a bare word.
  tokenPattern = "[[:space:]]*(\"([^\"\\\\]|\\\\.)*\"|\\||[^[:space:]|\"]+)(.*)";

  maxIncludeDepth = 16;

  toText =
    where: v:
    if builtins.isString v then
      v
    else if builtins.isInt v || builtins.isFloat v then
      toString v
    else if builtins.isBool v then
      lib.boolToString v
    else
      throw "${where}: renders a ${typeOf v}, which has no text form";

  # ---------- @path@ substitution ----------

  lookup =
    where: vars: segments:
    builtins.foldl' (
      v: s:
      if builtins.isAttrs v && v ? ${s} then
        v.${s}
      else
        throw "${where}: no value at '${s}' (available: ${
          if builtins.isAttrs v then lib.concatStringsSep ", " (builtins.attrNames v) else typeOf v
        })"
    ) vars segments;

  substitute =
    ctx: text:
    lib.concatMapStrings (
      part:
      if builtins.isString part then
        part
      else
        let
          path = head part;
          segments = lib.splitString "." path;
          where = "${ctx.file}: @${path}@";
        in
        if ctx.vars ? ${head segments} then toText where (lookup where ctx.vars segments) else "@${path}@"
    ) (builtins.split varPattern text);

  # ---------- directive parsing ----------

  unescape =
    s:
    lib.concatMapStrings (
      p:
      if builtins.isString p then
        p
      else if head p == "n" then
        "\n"
      else
        head p
    ) (builtins.split "\\\\(.)" s);

  classify =
    where: tok:
    if tok == "|" then
      { type = "pipe"; }
    else if lib.hasPrefix "\"" tok then
      {
        type = "literal";
        value = unescape (builtins.substring 1 (builtins.stringLength tok - 2) tok);
      }
    else if builtins.match "-?[0-9]+" tok != null then
      {
        type = "literal";
        value = lib.toIntBase10 tok;
      }
    else if builtins.match "[A-Za-z_][A-Za-z0-9_]*=" tok != null then
      {
        type = "key";
        name = lib.removeSuffix "=" tok;
      }
    else if builtins.match "[A-Za-z_][A-Za-z0-9_]*" tok != null then
      {
        type = "word";
        name = tok;
      }
    else
      throw "${where}: unexpected '${tok}' (strings need double quotes)";

  tokenize =
    where: body:
    let
      go =
        acc: s:
        if builtins.match "[[:space:]]*" s != null then
          acc
        else
          let
            m = builtins.match tokenPattern s;
          in
          if m == null then
            throw "${where}: cannot parse '${s}' (unterminated string?)"
          else
            go (acc ++ [ (classify where (head m)) ]) (elemAt m 2);
    in
    go [ ] (
      builtins.replaceStrings
        [
          "\n"
          "\r"
        ]
        [
          " "
          " "
        ]
        body
    );

  splitPipes =
    tokens:
    builtins.foldl' (
      acc: t: if t.type == "pipe" then acc ++ [ [ ] ] else lib.init acc ++ [ (lib.last acc ++ [ t ]) ]
    ) [ [ ] ] tokens;

  parseArgs =
    where: fn: tokens:
    let
      go =
        st: ts:
        if ts == [ ] then
          st
        else
          let
            t = head ts;
          in
          if t.type == "literal" then
            go (st // { args = st.args ++ [ t.value ]; }) (lib.tail ts)
          else if t.type == "key" then
            if length ts < 2 || (elemAt ts 1).type != "literal" then
              throw "${where}: ${t.name}= needs a value"
            else
              go (
                st
                // {
                  named = st.named // {
                    ${t.name} = (elemAt ts 1).value;
                  };
                }
              ) (lib.drop 2 ts)
          else
            throw "${where}: '${t.name}' is not an argument (missing '|' before it?)";
    in
    go {
      inherit fn;
      args = [ ];
      named = { };
    } tokens;

  parseStage =
    where: tokens:
    let
      first = head tokens;
    in
    if tokens == [ ] then
      throw "${where}: empty pipeline stage"
    else if first.type == "word" then
      parseArgs where first.name (lib.tail tokens)
    else if first.type == "literal" && length tokens == 1 then
      { literal = first.value; }
    else
      throw "${where}: a stage starts with a function name";

  # ---------- functions ----------

  safeRelPath =
    where: rel:
    if rel == "" || lib.hasPrefix "/" rel || builtins.elem ".." (lib.splitString "/" rel) then
      throw "${where}: \"${rel}\" must be a relative path that stays inside the page's directory"
    else
      rel;

  resolveIn =
    where: dir: what: rel:
    let
      p = dir + "/${safeRelPath where rel}";
    in
    if dir == null then
      throw "${where}: no ${what} to read \"${rel}\" from"
    else if builtins.pathExists p then
      p
    else
      throw "${where}: \"${rel}\" not found in ${toString dir}";

  # Lines of a file, without the empty element a final newline leaves.
  fileLines =
    path:
    let
      content = builtins.readFile path;
      lines = lib.splitString "\n" content;
    in
    if lib.hasSuffix "\n" content then lib.init lines else lines;

  lineRange =
    where: path: from: to:
    let
      lines = fileLines path;
      n = length lines;
    in
    if from < 1 || to < from || to > n then
      throw "${where}: lines ${toString from}..${toString to} are outside 1..${toString n}"
    else
      lib.concatStringsSep "\n" (lib.sublist (from - 1) (to - from + 1) lines);

  # unindent: strip the smallest run of leading spaces shared by the
  # non-blank lines.
  unindent =
    s:
    let
      lines = lib.splitString "\n" s;
      indentOf = l: builtins.stringLength (head (builtins.match "( *).*" l));
      nonBlank = builtins.filter (l: builtins.match " *" l == null) lines;
      shared = builtins.foldl' (
        m: l:
        let
          i = indentOf l;
        in
        if m == null || i < m then i else m
      ) null nonBlank;
    in
    if shared == null || shared == 0 then
      s
    else
      lib.concatMapStringsSep "\n" (
        l:
        if builtins.stringLength l >= shared then
          builtins.substring shared (builtins.stringLength l) l
        else
          l
      ) lines;

  # Callers' functions first, so a built-in can't be shadowed.
  functions =
    ctx: where:
    ctx.functions
    // {
      readFile = {
        params = [ "string" ];
        fn = a: builtins.readFile (resolveIn where ctx.dir "page directory" (head a));
      };
      readFileLine = {
        params = [
          "string"
          "int"
        ];
        fn =
          a: lineRange where (resolveIn where ctx.dir "page directory" (head a)) (elemAt a 1) (elemAt a 1);
      };
      readFileRange = {
        params = [
          "string"
          "int"
          "int"
        ];
        fn =
          a: lineRange where (resolveIn where ctx.dir "page directory" (head a)) (elemAt a 1) (elemAt a 2);
      };
      readFileUntil = {
        params = [
          "string"
          "int"
        ];
        fn = a: lineRange where (resolveIn where ctx.dir "page directory" (head a)) 1 (elemAt a 1);
      };
      readFileBlock = {
        params = [
          "string"
          "string"
        ];
        fn =
          a:
          extractBlock "${where}: ${head a}" (elemAt a 1) (
            builtins.readFile (resolveIn where ctx.dir "page directory" (head a))
          );
      };
      unindent = {
        params = [ "string" ];
        fn = a: unindent (head a);
      };
      trim = {
        params = [ "string" ];
        fn = a: lib.trim (head a);
      };
      trimPrefix = {
        params = [
          "string"
          "string"
        ];
        fn = a: lib.removePrefix (head a) (elemAt a 1);
      };
      trimSuffix = {
        params = [
          "string"
          "string"
        ];
        fn = a: lib.removeSuffix (head a) (elemAt a 1);
      };
      include = {
        params = [ "string" ];
        named = true;
        fn =
          a: named:
          let
            name = head a;
            partial =
              ctx.partials.${name}
                or (throw "${where}: no partial '${name}' (available: ${lib.concatStringsSep ", " (builtins.attrNames ctx.partials)})");
          in
          if ctx.depth >= maxIncludeDepth then
            throw "${where}: partials nest deeper than ${toString maxIncludeDepth} (recursive include?)"
          else
            # A partial file's final newline is not part of its text, so an
            # inline include stays inline.
            renderWith (
              ctx
              // {
                file = toString partial;
                depth = ctx.depth + 1;
                vars = ctx.vars // {
                  args = named;
                };
              }
            ) (lib.removeSuffix "\n" (builtins.readFile partial));
      };
    };

  call =
    ctx: where: stage: input:
    let
      fns = functions ctx where;
      spec =
        fns.${stage.fn}
          or (throw "${where}: unknown function '${stage.fn}' (available: ${lib.concatStringsSep ", " (builtins.attrNames fns)})");
      args = stage.args ++ lib.optional (input != null) input;
      arity = length spec.params;
      badType = lib.findFirst (i: typeOf (elemAt args i) != elemAt spec.params i) null (
        lib.range 0 (arity - 1)
      );
    in
    if length args != arity then
      throw "${where}: ${stage.fn} takes ${toString arity} argument(s), got ${toString (length args)}"
    else if badType != null then
      throw "${where}: ${stage.fn} argument ${toString (badType + 1)} must be a ${elemAt spec.params badType}, got ${typeOf (elemAt args badType)}"
    else if spec.named or false then
      spec.fn args stage.named
    else if stage.named != { } then
      throw "${where}: ${stage.fn} takes no named arguments"
    else
      spec.fn args;

  evalDirective =
    ctx: body:
    let
      where = "${ctx.file}: {%${body}%}";
      stages = map (parseStage where) (splitPipes (tokenize where body));
      run =
        input: stage:
        if stage ? literal then
          if input == null then stage.literal else throw "${where}: a literal cannot follow '|'"
        else
          call ctx where stage input;
    in
    toText where (builtins.foldl' run null stages);

  renderWith =
    ctx: text:
    lib.concatMapStrings (
      part: if builtins.isString part then substitute ctx part else evalDirective ctx (head part)
    ) (builtins.split directivePattern text);

  # partialsFrom: { <name> = <file>; } for every `<name>.md` in `dirs`.
  # Later directories override earlier ones (globals, then per-entry
  # templates/, then per-lesson templates/). Missing directories are
  # skipped.
  partialsFrom =
    dirs:
    builtins.foldl' (
      acc: dir:
      let
        entries = if builtins.pathExists dir then builtins.readDir dir else { };
        names = builtins.filter (n: entries.${n} != "directory" && lib.hasSuffix ".md" n) (
          builtins.attrNames entries
        );
      in
      acc
      // builtins.listToAttrs (
        map (n: {
          name = lib.removeSuffix ".md" n;
          value = dir + "/${n}";
        }) names
      )
    ) { } dirs;

  # render: render `text`.
  #
  #   file       label for error messages
  #   dir        directory that readFile* paths are relative to
  #   vars       { <root> = value; }, the roots `@path@` can name
  #   partials   { <name> = file; }, what `include` can render
  #   functions  { <name> = { params = [ "string" ... ]; fn = args: ...; }; },
  #              functions directives can call besides the built-in ones;
  #              `params` lists the argument types ("string", "int")
  render =
    {
      file ? "<template>",
      dir ? null,
      vars ? { },
      partials ? { },
      functions ? { },
    }:
    text:
    renderWith {
      inherit
        file
        dir
        partials
        functions
        ;
      # `args` is always a root, so `@args.x@` outside a partial is an
      # error rather than literal text.
      vars = {
        args = { };
      }
      // vars;
      depth = 0;
    } text;

  # renderFile: render a file, with readFile* paths relative to it.
  renderFile =
    args: path:
    render (
      {
        file = toString path;
        dir = dirOf path;
      }
      // args
    ) (builtins.readFile path);
in
{
  inherit
    render
    renderFile
    partialsFrom
    unindent
    ;
}
