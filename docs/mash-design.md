# mash: Shell Parser Design

**Target:** Mini Micro / MiniScript  
**Status:** Proposed design

## 1. Goals and scope

`mash` is a lightweight, Bash-inspired command shell for Mini Micro. It should provide familiar interactive filesystem and command workflows without attempting to reproduce the full Bash programming language. MiniScript already provides a capable language for programming; mash should concentrate on composing and invoking commands.

Design goals:

- Familiar quoting, escaping, pipelines, redirection, and command chaining.
- Predictable argument expansion, including filenames containing spaces.
- A small, testable parser implemented naturally in MiniScript.
- Useful diagnostics, multiline input, and eventual tab completion.
- Explicit, documented differences from Bash rather than accidental incompatibilities.

## 2. Processing architecture

```text
Source text
    |
    v
Lexer -----> tokens with source spans and quote metadata
    |
    v
Parser ----> abstract syntax tree (AST)
    |
    v
Executor --> expand words for each command when needed
    |        resolve redirections and configure streams
    v
Command implementation (argv, context) --> exit status
```

Lexing, parsing, expansion, and execution are separate responsibilities. Expansion is invoked by the executor rather than performed globally before execution: `cd /usr; echo *.ms` must expand the glob in the new working directory, and `false && echo $(expensive)` must not evaluate the skipped substitution.

Never reinterpret expanded text as shell syntax. A variable containing `;`, `|`, or `>` supplies data, not a new operator.

## 3. Lexer

Use a cursor-based scanner with three primary quoting states: unquoted, single-quoted, and double-quoted. Recognize escapes in the appropriate states. If command substitution is implemented, use a nested scanning context for its contents rather than searching for the first closing parenthesis.

Outside quotes, whitespace separates words, and operators delimit words even without surrounding spaces. Recognize multi-character operators before their prefixes (`>>` before `>`, `||` before `|`). A `#` at the beginning of an unquoted word starts a comment through the next newline; embedded `#` is literal.

### 3.1 Quoting and escaping

| Source | Result or behavior |
|---|---|
| `foo bar` | Two words |
| `"foo bar"` | One word |
| `'foo bar'` | One literal word |
| `foo\ bar` | One word containing a space |
| `"hello $USER"` | Variable expansion, preserving one argument |
| `'hello $USER'` | Literal dollar sign and text |
| `foo" bar"baz` | One word: `foo barbaz` |
| `""` | One empty argument |
| `foo\\\|bar` | Literal `foo\|bar` |
| `\*.ms` | Literal `*.ms`, not a glob |
| `foo#bar` | Literal `foo#bar` |

Recommended escape rules follow Bash's common cases:

- Unquoted backslash escapes the next character; backslash-newline is a continuation and contributes no character.
- Single quotes preserve everything until the next single quote. Backslash has no special meaning inside them.
- Inside double quotes, backslash escapes `$`, `"`, `\`, and newline (and backtick only if legacy substitution is supported). Before other characters it remains literal.
- Do not interpret `\n` as a newline in ordinary shell words. Commands such as `printf` may implement their own escape conventions.

### 3.2 Token representation

The following examples use MiniScript-style maps and lists, with omitted fields where appropriate. Source spans are zero-based, half-open character offsets `[start, end)` into the original input. A separate line-start index can translate offsets into line/column diagnostics.

```miniscript
{"kind": "word", "start": 0, "end": 4, "parts": [
    {"kind": "text", "quote": "bare", "text": "echo", "start": 0, "end": 4}
]}
{"kind": "op", "text": ">>", "start": 5, "end": 7}
{"kind": "eof", "start": 7, "end": 7}
```

Token kinds: `word`, `op`, `newline`, and `eof`. Whitespace and comments need not appear as tokens, but source offsets must include their positions. An optional trivia channel could support editor tooling later.

In the actual code, we will use a small class hierarchy (Token, Text, Var, etc.) rather than plain maps with a "kind" field.

### 3.3 A word is a list of parts

Do not flatten a word into a string during lexing. A single word may contain multiple literal, quoted, escaped, and expandable parts.

For `prefix"$name"'*.txt'`, a normalized representation is:

```miniscript
{"kind": "word", "parts": [
    {"kind": "text", "quote": "bare", "text": "prefix"},
    {"kind": "var", "quote": "double", "name": "name"},
    {"kind": "text", "quote": "single", "text": "*.txt"}
]}
```

For `foo\*.txt`:

```miniscript
{"kind": "word", "parts": [
    {"kind": "text", "quote": "bare", "text": "foo"},
    {"kind": "text", "quote": "escaped", "text": "*"},
    {"kind": "text", "quote": "bare", "text": ".txt"}
]}
```

Suggested part types:

| Kind | Payload | Notes |
|---|---|---|
| `text` | `text` | Literal text, including explicit empty quoted text |
| `var` | `name` | `$name`, `${name}`, or special variable such as `$?` |
| `substitution` | `ast` | Nested command AST, when supported |
| `tilde` | none | Leading unquoted `~`, when followed by `/` or end of word |

Each part should also carry its source span and `quote` (`bare`, `single`, `double`, or `escaped`). Keep explicit empty quotes: `""` must not disappear. The lexer may emit a raw substitution body for the parser to parse recursively, rather than introducing a dependency on the parser itself.

## 4. Grammar and parser

Use recursive descent with a token cursor, one-token lookahead, and small functions corresponding to grammar productions. The initial grammar is intentionally much smaller than Bash's.

```ebnf
input       ::= newline* [sequence] EOF
sequence    ::= conditional (separator conditional)* separator?
separator   ::= ";" newline* | newline+
conditional ::= pipeline (("&&" | "||") newline* pipeline)*
pipeline    ::= command ("|" newline* command)*
command     ::= (word | redirect)+
redirect    ::= (">" | ">>" | "<") word
```

A sequence parser should consume trailing separators without requiring another command at EOF. Blank lines and comment-only input are valid. This grammar permits redirection-only commands; define them to perform their redirections and return a status without invoking a command.

Precedence, highest to lowest:

1. Simple command and its redirections.
2. Pipeline (`|`).
3. Conditional chain (`&&`, `||`), equal precedence and left associative.
4. Sequential execution (`;` or newline).

For example, `a && b || c` means `(a && b) || c`, not `a && (b || c)`. Redirections may appear anywhere within a simple command, including before its name.

Initially recognize but reject unsupported operators such as `&`, `(`, and `)` outside quotes, with a clear diagnostic. Reserve other Bash-like constructs only where doing so does not conflict with ordinary useful filename syntax.

## 5. Abstract syntax tree

Use plain MiniScript maps and lists. Keep AST nodes independent of runtime state and store source spans for diagnostics. The examples below abbreviate word and span data for readability; production ASTs retain full word objects.

| Node | Fields |
|---|---|
| `sequence` | `items`: ordered list of conditional nodes |
| `conditional` | `first`, `rest`: list of `{op, node}` pairs |
| `pipeline` | `commands`: ordered list of command nodes |
| `command` | `words`, `redirects`: ordered lists |
| `redirect` | `op`, `target`: unexpanded word |

Single-child sequence, conditional, and pipeline wrappers may be omitted as a normalization step, provided the executor accepts the resulting node types consistently.

For `cat <in.txt | sort >out.txt && echo done`, an abbreviated tree is:

```miniscript
{
    "kind": "conditional",
    "first": {
        "kind": "pipeline",
        "commands": [
            {"kind": "command", "words": ["cat"], "redirects": [
                {"op": "<", "target": "in.txt"}
            ]},
            {"kind": "command", "words": ["sort"], "redirects": [
                {"op": ">", "target": "out.txt"}
            ]}
        ]
    },
    "rest": [
        {"op": "&&", "node": {
            "kind": "command", "words": ["echo", "done"], "redirects": []
        }}
    ]
}
```

Keep redirections in source order; multiple redirections can have observable side effects even when a later one supersedes an earlier one. Word order and redirection order are independently preserved. Source spans allow reconstructing their original interleaving if needed.

## 6. Word expansion

Expansion takes a word and a runtime context and returns a list of zero or more strings (or an error). A redirection target uses the same machinery but must resolve to exactly one filename.

Suggested initial expansion order:

1. Resolve eligible leading `~` to the configured home directory.
2. Resolve variable references and, eventually, command substitutions.
3. Combine adjacent parts into candidate fields, preserving wildcard eligibility.
4. Expand eligible glob patterns relative to the current working directory.
5. Return plain argument strings, dropping internal quote metadata.

Unlike Bash, omit implicit whitespace splitting. Quote removal is effectively the final conversion to plain strings; quote and escape syntax has already been recorded structurally by the lexer.

### 6.1 Variables

Support `$name`, `${name}`, and `$?`. Use a simple identifier rule such as `[A-Za-z_][A-Za-z0-9_]*`; braces delimit names when adjacent to other text. A bare `$` not starting a supported expansion can remain literal. Malformed `${...}` should produce a diagnostic.

Maintain a shell variable map separate from MiniScript globals unless explicit sharing is desired. Define how values are assigned through commands (e.g. `set`) rather than adding Bash assignment syntax immediately. Convert scalar values to strings consistently. An undefined variable expands to an empty string by default; a strict mode could report an error.

Recommended behavior (intentionally different from Bash):

```bash
# Suppose files contains the string "a.txt b.txt".
cat $files
cat "$files"
```

Both commands receive one filename argument, `a.txt b.txt`. An empty scalar also produces one empty argument. This is easier to reason about and avoids accidental argument splitting.

Consider an explicit list-splicing syntax later, for example `${@files}` (provisional mash-specific syntax). Restrict splicing initially to a whole unquoted word, so a list becomes zero or more arguments without ambiguous concatenation rules. Ordinary expansion of a list should report a type error until a documented conversion is provided.

### 6.2 Globbing

Support `*`, `?`, and optionally bracket classes such as `[abc]` and `[a-z]`. Match path components using Mini Micro's filesystem APIs, not a host operating system shell.

Preserve wildcard eligibility through expansion. A possible intermediate field representation is:

```miniscript
{"chunks": [
    {"text": "dir/", "glob": false},
    {"text": "*.ms", "glob": true}
]}
```

Unquoted, unescaped source wildcards are eligible. Quoted and escaped wildcards are not. For mash, recommend treating wildcard characters introduced by variable or command substitution as literal too; explicit globbing can be added if useful. This is another deliberate Bash difference.

Thus `echo *.ms "*.ms" \*.ms` expands only its first pattern.

Specify deterministic ordering (e.g. lexicographic sorting), case sensitivity consistent with the virtual filesystem, leading-dot handling (exclude hidden names unless the component explicitly begins with `.`), and whether `/` is a component separator (`*` should not cross it). Defer recursive `**` matching.

Recommend an unmatched glob be an error by default, rather than silently passing a probable typo to a command. An optional literal-pass-through mode can provide Bash-like behavior. Explicit quoting always permits passing a pattern literally.

### 6.3 Command substitution (later)

`$(command)` parses a nested command sequence and captures its standard output. Remove trailing newlines, preserve internal newlines, and insert the result as one scalar string. Do not re-lex the result, split it on whitespace, or glob wildcard characters introduced by it.

Support nested substitutions and quotes within the nested command. Decide whether execution uses a copied shell context (recommended to prevent a nested `cd` or assignment from mutating the parent). External filesystem effects are not rolled back. Define how substitution failures propagate; a reasonable mash default is to fail the enclosing command's expansion on a nonzero status.

## 7. Execution interface

Each command receives an already-expanded list of string arguments and a context. The shell does not interpret flags such as `-la`, `--ignore-case`, or `--`; a shared option parser can be used by individual command implementations.

A conceptual MiniScript command contract:

```miniscript
// argv contains arguments after the command name.
// ctx provides cwd, variables, stdin, stdout, stderr, etc.
command = function(argv, ctx)
    // Perform operation using ctx streams.
    return 0
end function
```

Use integer exit statuses: zero for success and nonzero for failure. `$?` tracks the most recently executed command or pipeline status. A skipped conditional branch must not expand words or modify status. A pipeline's status is the last command's status by default; an optional pipefail-like mode can be added later.

The executor resolves the command name through built-ins and any configured script search path. Commands such as `cd` and variable assignment need access to persistent shell state when invoked directly.

### 7.1 Streams and redirection

Provide abstract stream interfaces rather than making commands directly print to the terminal. Standard input, standard output, and standard error should be separate channels even if stderr redirection is not initially supported. Define text encoding and line-ending behavior consistently with Mini Micro's file APIs.

- `<file` supplies standard input.
- `>file` creates or truncates a file for standard output.
- `>>file` creates or appends to a file for standard output.
- `|` connects the left command's standard output to the right command's standard input.

Configure pipeline connections first and apply explicit redirections in source order afterward, so explicit redirections override pipeline endpoints. Expand and validate a command's words and redirection targets before opening its files where practical; if an open fails, skip invocation and report a nonzero status. Earlier successful redirections may already have modified files.

Mini Micro need not emulate Unix processes. An initial pipeline implementation can execute stages sequentially, buffering each stage's output and passing it as the next stage's input. This handles ordinary finite filters, but not infinite producers, concurrent interactive stages, or early consumer termination. Document the limitation and impose reasonable buffer limits; migrate to cooperative streaming if warranted.

For consistency, isolate shell-state changes in pipeline stages, while allowing ordinary filesystem effects. Direct commands outside pipelines retain their state changes.

## 8. Diagnostics and interactive input

Return a structured parse result rather than throwing undifferentiated errors:

```miniscript
{"status": "complete", "ast": null}
{"status": "incomplete", "expected": ["word"], "start": 4, "end": 4}
{"status": "invalid", "message": "unexpected operator", "start": 5, "end": 6}
```

A complete result with a null AST represents empty or comment-only input. Incomplete input indicates a construct that additional input can reasonably finish. Invalid input requires correction.

| Input | Result |
|---|---|
| `echo "hello` | Incomplete: open quote |
| `ls \|` | Incomplete: missing pipeline stage |
| `echo foo \` | Incomplete: trailing escape |
| `ls >` | Incomplete: missing target, under mash's proposed REPL continuation rule |
| `ls \| \| cat` | Invalid: consecutive pipe operators |

For an incomplete result, show a secondary prompt and reparse the accumulated input. Preserve newlines in quoted text and remove escaped newlines. If supporting continuation after a bare redirection operator, allow the corresponding newline(s) before its target in the interactive grammar; this is a mash convenience rather than a promise of Bash compatibility. At final EOF, report incomplete constructs as syntax errors.

Diagnostics should include an explanatory message, source line, and caret/range. Do not execute any part of a submitted input until the entire input parses successfully. Expansion and runtime failures are separate from syntax errors and can occur after earlier commands have executed.

Source spans and lexer state also support completion: identify the word at the cursor, its quote context, and whether a command name, filename, variable, or option is expected. Completion insertion must escape or quote characters appropriately.

## 9. What to leave out of Bash

The guiding principle is to retain useful command composition while leaving general programming to MiniScript.

| Feature | Recommendation | Rationale |
|---|---|---|
| Implicit word splitting / `IFS` | Omit | Surprising behavior; explicit list splicing is clearer |
| Globbing expansion-generated wildcards | Omit | Avoid accidental interpretation of data as patterns |
| `if`, `for`, `while`, `case`, functions | Omit initially | MiniScript already provides programming constructs |
| Arithmetic expansion `$((...))` | Omit | Duplicates MiniScript expressions |
| Complex parameter expansion `${x:-y}`, `${x%...}`, etc. | Omit | Adds a second expression language |
| Bash arrays and associative arrays | Omit | Use native MiniScript values and explicit splicing |
| Brace expansion `{a,b,c}` / `{1..10}` | Defer | Convenient but not essential; introduces ordering and expansion-size concerns |
| Backtick command substitution | Omit | `$(...)` is more readable and nestable |
| Background jobs, `&`, `fg`, `bg`, job control | Defer | Requires a meaningful scheduling and terminal model |
| Subshells and grouping | Defer | Requires context and I/O scoping semantics |
| Arbitrary file descriptor manipulation (`2>&1`, etc.) | Defer | Prefer a small stream model; add stderr redirection if needed |
| Here-documents and here-strings | Defer | Multiline lexing and redirection complexity |
| Process substitution `<(...)` | Omit | Depends on Unix-like process and stream facilities |
| Aliases | Defer | Textual rewriting complicates parsing; command wrappers may suffice |
| `eval` and history expansion (`!`) | Omit | Reinterpreting data as source is surprising and potentially unsafe |
| Shell assignment prefixes (`X=y cmd`) | Defer | Introduces context-sensitive grammar and variable scoping |
| Login shells, export inheritance, traps | Omit initially | Unix process-management conventions are not core to mash |

The distinction between omitted and deferred is intentional: deferred features may become worthwhile based on real usage; omitted features are generally a poor fit for the shell's design goals.

Unsupported syntax should produce clear errors where identifiable without breaking ordinary words. A Bash construct that overlaps with normal mash text (such as braces in a filename) may simply remain literal; document such cases.

## 10. Implementation roadmap

| Phase | Deliverables |
|---|---|
| 1: Basic commands | Lexer, segmented words, quoting, escaping, spans, AST, command dispatch, diagnostics |
| 2: Composition | Sequences, conditionals, finite buffered pipelines, ordered file redirections, exit status |
| 3: Expansion | Variables, tilde, globbing, explicit policies for missing values and matches |
| 4: Interactive polish | Multiline input, command history, context-sensitive completion, option parser utility |
| 5: Selective extensions | Nested command substitution, explicit list splicing, improved streaming if needed |

Design the word and AST representations for later phases from the start, but keep unsupported features out of the execution path until their semantics and tests are ready.

## 11. Regression testing

Test the lexer, parser, expander, and executor independently. Use fake commands and an in-memory or fixture filesystem where possible. Avoid testing only printed output: inspect exact argument lists, AST structure, stream contents, statuses, and filesystem effects.

### Word and expansion tests

| Input | Expected arguments (excluding `echo`) |
|---|---|
| `echo ""` | `[""]` |
| `echo a""b` | `["ab"]` |
| `echo "a'b" 'a"b'` | `["a'b", "a\"b"]` |
| `echo a\ b` | `["a b"]` |
| `echo a\;b` | `["a;b"]` |
| `echo "#" # comment` | `["#"]` |
| `echo foo#bar` | `["foo#bar"]` |
| `echo *.ms "*.ms"` | Sorted matching filenames, then literal `*.ms` |
| `echo "$undefined"` | `[""]` (default policy) |
| `echo $files` | One string, even if `files` contains spaces |
| `echo $operator` | One string, even if the value is `;` |

### Composition and runtime tests

```bash
echo hello>out.txt
cat <in.txt | sort >out.txt
foo && bar || baz
false && echo $undefined
cd /usr; echo *.ms
echo one >a.txt >b.txt
cat <missing.txt
```

Verify precedence, short-circuiting (including absence of expansion side effects), runtime working-directory lookup, ordered redirection effects, and failure statuses. Use a fake substitution or expansion callback to prove skipped branches are not evaluated.

### Error and boundary tests

Test unmatched quotes, trailing escapes, missing redirection targets, consecutive operators, blank input, comment-only input, adjacent quoted segments, Unicode filenames, very long arguments, and deeply nested substitutions when implemented. Bound nesting depth, expansion size, glob results, and pipeline buffers to avoid exhausting Mini Micro resources.

