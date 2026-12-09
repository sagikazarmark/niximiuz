{ content, ... }:
let
  inherit (content) template;

  fixtures = ../fixtures/template;

  render = template.render {
    file = "page.md";
    dir = fixtures + "/page";
    partials = template.partialsFrom [ (fixtures + "/partials") ];
    vars = {
      env.id = "dev";
      manifest = {
        title = "Etcd";
        machines = 3;
        public = true;
        tags = [ "k8s" ];
      };
      data.bake.kubeVersion = "v1.34.0";
    };
  };

  fails = text: !(builtins.tryEval (builtins.deepSeq (render text) null)).success;
in
{
  # ---------- @path@ ----------

  testTemplateVars = {
    expr = render "@manifest.title@ on @env.id@, k8s @data.bake.kubeVersion@";
    expected = "Etcd on dev, k8s v1.34.0";
  };

  testTemplateVarsNonStringScalars = {
    expr = render "@manifest.machines@ @manifest.public@";
    expected = "3 true";
  };

  # Only paths rooted at a template variable are substituted.
  testTemplateVarsUnknownRootPassesThrough = {
    expr = render "mail me@example.com, npm i @types/node@18, @nope@";
    expected = "mail me@example.com, npm i @types/node@18, @nope@";
  };

  testTemplateVarsMissingKeyFails = {
    expr = fails "@manifest.titel@";
    expected = true;
  };

  testTemplateVarsListFails = {
    expr = fails "@manifest.tags@";
    expected = true;
  };

  # Go-template and GitHub Actions syntax needs no escaping.
  testTemplateCurlyBracesPassThrough = {
    expr = render "image: {{ .Values.image }} ref: \${{ github.ref }}";
    expected = "image: {{ .Values.image }} ref: \${{ github.ref }}";
  };

  # ---------- caller functions ----------

  testTemplateCallerFunction = {
    expr = template.render {
      functions.shout = {
        params = [ "string" ];
        fn = a: "${builtins.head a}!";
      };
    } ''{% shout "hi" %} {% "x" | shout %}'';
    expected = "hi! x!";
  };

  testTemplateCallerFunctionChecksArgs = {
    expr =
      (builtins.tryEval (
        template.render {
          functions.shout = {
            params = [ "string" ];
            fn = a: builtins.head a;
          };
        } "{% shout 1 %}"
      )).success;
    expected = false;
  };

  # Built-ins can't be shadowed.
  testTemplateCallerFunctionCannotShadowBuiltins = {
    expr = template.render {
      functions.trim = {
        params = [ "string" ];
        fn = _: "shadowed";
      };
    } ''{% trim " x " %}'';
    expected = "x";
  };

  # ---------- literals ----------

  testTemplateLiteralEscapesMarkup = {
    expr = render ''{% "@env.id@" %} {% "{%" %} {% "say \"hi\"" %}'';
    expected = ''@env.id@ {% say "hi"'';
  };

  testTemplateLiteralCannotFollowPipe = {
    expr = fails ''{% "a" | "b" %}'';
    expected = true;
  };

  # ---------- files ----------

  testTemplateReadFileBlockAndUnindent = {
    expr = render ''{% readFileBlock "solution/install.sh" "download" | unindent %}'';
    expected = "curl -fsSLO https://example.com/tool.tar.gz\ntar xzf tool.tar.gz";
  };

  testTemplateReadFileBlockNested = {
    expr = render ''{% readFileBlock "solution/install.sh" "extract" | trim %}'';
    expected = "tar xzf tool.tar.gz";
  };

  # `cd` does not open `cdBack`, nor the other way round.
  testTemplateReadFileBlockNameBoundary = {
    expr = render ''{% readFileBlock "solution/install.sh" "cd" %}|{% readFileBlock "solution/install.sh" "cdBack" %}'';
    expected = "cd /tmp|cd -";
  };

  # Embedded file content is not substituted.
  testTemplateEmbeddedTextIsRaw = {
    expr = render ''{% readFileLine "solution/install.sh" 16 %}'';
    expected = "literal @env.id@ stays";
  };

  testTemplateReadFileRangeAndUntil = {
    expr = render ''{% readFileRange "solution/install.sh" 2 3 | unindent %}/{% readFileUntil "solution/install.sh" 1 %}'';
    expected = "main() {\n    # @block:download/#!/bin/sh";
  };

  testTemplateTrimFunctions = {
    expr = render ''{% readFileLine "solution/install.sh" 4 | trim | trimPrefix "curl " | trimSuffix " https://example.com/tool.tar.gz" %}'';
    expected = "-fsSLO";
  };

  testTemplateReadFileMissingBlockFails = {
    expr = fails ''{% readFileBlock "solution/install.sh" "nope" %}'';
    expected = true;
  };

  testTemplateReadFileOutsideDirFails = {
    expr = fails ''{% readFile "../partials/greet.md" %}'';
    expected = true;
  };

  testTemplateReadFileAbsoluteFails = {
    expr = fails ''{% readFile "/etc/passwd" %}'';
    expected = true;
  };

  testTemplateReadFileLineOutOfRangeFails = {
    expr = fails ''{% readFileLine "solution/install.sh" 99 %}'';
    expected = true;
  };

  # ---------- partials ----------

  testTemplateInclude = {
    expr = render ''{% include "greet" who="you" %}.'';
    expected = "Hi you on dev.";
  };

  testTemplateIncludeNested = {
    expr = render ''{% include "wrap" %}'';
    expected = "Hi the wrapper on dev!";
  };

  testTemplateIncludeRecursionFails = {
    expr = fails ''{% include "loop" %}'';
    expected = true;
  };

  testTemplateIncludeMissingFails = {
    expr = fails ''{% include "nope" %}'';
    expected = true;
  };

  # `@args.x@` outside a partial is an error, not literal text.
  testTemplateArgsOutsidePartialFails = {
    expr = fails "@args.who@";
    expected = true;
  };

  testTemplatePartialsLaterDirWins = {
    expr = template.render {
      partials = template.partialsFrom [
        (fixtures + "/partials")
        (fixtures + "/partials-override")
        (fixtures + "/does-not-exist")
      ];
    } ''{% include "greet" %}'';
    expected = "Overridden greeting";
  };

  # ---------- directive errors ----------

  testTemplateUnknownFunctionFails = {
    expr = fails "{% nope %}";
    expected = true;
  };

  testTemplateWrongArityFails = {
    expr = fails ''{% readFileLine "solution/install.sh" %}'';
    expected = true;
  };

  testTemplateWrongTypeFails = {
    expr = fails ''{% readFileLine "solution/install.sh" "4" %}'';
    expected = true;
  };

  testTemplateUnterminatedStringFails = {
    expr = fails ''{% readFile "solution/install.sh %}'';
    expected = true;
  };

  testTemplateUnquotedArgFails = {
    expr = fails "{% readFile solution/install.sh %}";
    expected = true;
  };

  testTemplateNamedArgsOnlyForIncludeFails = {
    expr = fails ''{% trim x="y" %}'';
    expected = true;
  };

  # ---------- unindent (labx's unindentSmart) ----------

  testTemplateUnindentKeepsRelativeIndent = {
    expr = template.unindent "    a\n      b\n\n    c";
    expected = "a\n  b\n\nc";
  };

  testTemplateUnindentNoCommonIndent = {
    expr = template.unindent "a\n  b";
    expected = "a\n  b";
  };
}
