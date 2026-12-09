# Author-facing utilities. Strictly additive helpers that flavors/authors
# call to produce values they pass to builder params (body, manifest, …).
# The core library itself does not consume anything from this module.
lib:
let
  # Split a camelCase string at each lowercase→uppercase boundary.
  # "runcVersion" → [ "runc" "Version" ]
  # "cniPluginsVersion" → [ "cni" "Plugins" "Version" ]
  # "DEBUG" → [ "DEBUG" ]       (no lower→upper transitions)
  # "version" → [ "version" ]
  splitCamel =
    s:
    let
      chars = lib.stringToCharacters s;
      isUpperChar = c: lib.hasInfix c "ABCDEFGHIJKLMNOPQRSTUVWXYZ";
      step =
        acc: c:
        if acc == [ ] then
          [ c ]
        else
          let
            lastWord = lib.last acc;
            rest = lib.init acc;
            lastChar = lib.last (lib.stringToCharacters lastWord);
            # Don't split when the previous char was an underscore, the
            # string is already segmented by that underscore and a further
            # split would double it on re-join.
            isBoundary = isUpperChar c && !(isUpperChar lastChar) && lastChar != "_";
          in
          if isBoundary then
            rest
            ++ [
              lastWord
              c
            ]
          else
            rest ++ [ (lastWord + c) ];
    in
    builtins.foldl' step [ ] chars;

  camelToUpperSnake = s: lib.concatMapStringsSep "_" lib.toUpper (splitCamel s);

  # extractBlock: the lines between `@block:<name>` and its end marker in
  # `content`, joined with "\n" (no trailing newline). `label` names the
  # source in errors. See readBlock for the marker syntax.
  extractBlock =
    label: blockName: content:
    let
      lines = lib.splitString "\n" content;

      # A name runs to the first character outside [A-Za-z0-9_-], so
      # `@block:cd` does not open `@block:cdBack`.
      startName =
        line:
        let
          m = builtins.match ".*@block:[[:space:]]*([A-Za-z0-9_-]+)([^A-Za-z0-9_-].*)?" line;
        in
        if m == null then null else builtins.head m;

      # { name = null; } for a bare `@endblock`, { name = "x"; } for
      # `@endblock:x`, null for no end marker.
      endMarker =
        line:
        let
          m = builtins.match ".*@endblock(:[[:space:]]*([A-Za-z0-9_-]+))?([^A-Za-z0-9_:-].*)?" line;
        in
        if m == null then null else { name = builtins.elemAt m 1; };

      step =
        st: line:
        if st.phase == "before" then
          if startName line == blockName then st // { phase = "in"; } else st
        else if st.phase == "in" then
          let
            end = endMarker line;
          in
          if end != null && (end.name == null || end.name == blockName) then
            st // { phase = "done"; }
          # Markers of other blocks nested inside this one are dropped.
          else if end != null || startName line != null then
            st
          else
            st // { lines = [ line ] ++ st.lines; }
        else
          st;

      result = builtins.foldl' step {
        phase = "before";
        lines = [ ];
      } lines;
    in
    if result.phase == "before" then
      throw "${label}: block '${blockName}' not found"
    else if result.phase == "in" then
      throw "${label}: block '${blockName}' is not closed (missing @endblock)"
    else
      builtins.concatStringsSep "\n" (lib.reverseList result.lines);
in
{
  # buildTime: sentinel string replaced by the current UTC timestamp
  # (ISO 8601, `YYYY-MM-DDTHH:MM:SSZ`) when the content derivation
  # actually builds. The real time is stamped in by a sed pass over all
  # .yaml / .md files under $out/ at the end of each builder's runCommand.
  #
  # Use case: a real "updated at" field that reflects build time, not the
  # Nix-store-normalized 1970 epoch:
  #
  #   manifest = {
  #     name = "foo";
  #     title = "Foo";
  #     updatedAt = core.lib.buildTime;
  #   };
  #
  # The placeholder is a plain string, so it serializes fine into YAML /
  # frontmatter. Any occurrence of this exact token in the generated
  # output gets substituted, you can use it in `body` too if you want.
  buildTime = "__CONTENT_CORE_BUILD_TIME__";

  # readBlock: extract a named block from a file. Block markers are
  # `@block:<name>` and `@endblock` (or `@endblock:<name>`), typically
  # written inside comments (e.g., `# @block:install` / `// @block:install`).
  # The first matching block wins; the markers themselves are stripped, the
  # content in between is returned as-is (with a trailing newline).
  #
  # Blocks may overlap or nest: inside the requested block, only a bare
  # `@endblock` or `@endblock:<name>` closes it, and the markers of other
  # blocks are dropped from the result (as mdBook does with its anchors).
  #
  # Use case: embed named snippets from real scripts / configs into
  # markdown bodies without maintaining two copies.
  #
  #   # install.sh
  #   echo "hi"
  #   # @block:install
  #   curl -fsSL https://example.com/install.sh | sh
  #   # @endblock
  #   echo "bye"
  #
  #   body = ''
  #     Run this:
  #     ```bash
  #     ${core.lib.readBlock ./install.sh "install"}
  #     ```
  #   '';
  #
  # Throws if the block is not found or has no @endblock.
  readBlock =
    file: blockName:
    extractBlock "readBlock ${toString file}" blockName (builtins.readFile file) + "\n";

  inherit extractBlock;

  # toBuildArgs: convert a camelCase-keyed attrset into an UPPER_SNAKE-keyed
  # attrset, suitable for use as Docker Bake `args` (which feed Dockerfile
  # `ARG` values).
  #
  #   toBuildArgs { runcVersion = "v1.4.0"; cniPluginsVersion = "v1.9.0"; }
  #   # => { RUNC_VERSION = "v1.4.0"; CNI_PLUGINS_VERSION = "v1.9.0"; }
  #
  # Keys that are already upper-case or UPPER_SNAKE pass through
  # unchanged. Values are untouched.
  toBuildArgs = vars: lib.mapAttrs' (k: v: lib.nameValuePair (camelToUpperSnake k) v) vars;
}
