# mash Quick Reference

What works in mash today, for readers who already know bash.

## Starting

Run `mash.ms` from `/usr`, e.g. `cd "/usr"; run "mash"`.  Type `exit` to quit.

## Commands

| Syntax | Meaning |
|---|---|
| `a; b` or newline | Run `a`, then `b` |
| `a && b` | Run `b` only if `a` succeeded (status 0) |
| `a \|\| b` | Run `b` only if `a` failed |
| `a \| b` | Pipe `a`'s output into `b` |
| `cmd <file` | Read stdin from `file` |
| `cmd >file` | Write stdout to `file` (created or truncated) |
| `cmd >>file` | Append stdout to `file` |
| `# comment` | Comment, at the start of a word |

- `&&` and `||` have equal precedence and group left to right.
- Redirections can appear anywhere in a command, and apply in order.
- A redirection belongs to its command: in `a >f | b`, `a`'s output goes to `f`, and `b` gets nothing.
- Pipeline stages run one after another, not concurrently.
- An unfinished line (open quote, trailing `\`, `|`, `&&`, `||`, or `>`) continues on the next line, with a `>` prompt.
- Nothing runs unless the whole input parses.

## Quoting

| Syntax | Meaning |
|---|---|
| `'...'` | Fully literal |
| `"..."` | Literal, except `$var`; `\` escapes only `$ " \` and newline |
| `\c` | Literal `c` (outside quotes) |
| `\` at end of line | Line continuation |

`""` is an empty argument.  Adjacent quoted and unquoted parts join into one word: `a"b c"'d'` is `ab cd`.

## Variables

- `$name`, `${name}`: shell variable.  An undefined variable is `""`.
- `$?`: status of the last command.
- `~` at the start of a word (alone or before `/`): `$HOME`, which is `/usr` by default.
- **No word splitting.**  `$x` is always exactly one argument, even when unquoted, whatever it contains (spaces, `;`, `*`, ...).
- Set variables with `set name value...`, not `name=value`.

## Globbing

`*`, `?`, `[abc]`, `[a-z]`, `[!abc]` (also `[^abc]`).

- Only unquoted, unescaped wildcards you type are expanded; wildcards from variables are always literal.
- Matches are sorted.  `*` and `?` don't match `/` (the path separator).  Hidden names (starting with `.`) match only if the pattern starts with `.`.
- **A pattern with no matches is an error** (`no matches found`), not passed through.  Quote a pattern to pass it to a command literally.
- No `**` (recursive matching).

## Built-in commands

| Command | Description |
|---|---|
| `cd [dir]` | Change directory (default `$HOME`) |
| `exit [n]` | Exit mash, with status `n` (default: last status) |
| `set` | List variables |
| `set name [value...]` | Set a variable (the words joined with spaces) |
| `unset name...` | Remove variables |
| `alias` | List aliases |
| `alias name='words...'` | Define an alias |
| `alias name` | Show an alias |
| `unalias name...` | Remove aliases |
| `which name...` | Show whether each name is an alias, a built-in, or a command file |

Aliases are limited to a simple list of words, with no operators.  They replace only the first word of a command, so they can rename a command and add arguments (`alias dir='ls -la'`).  An alias may use the command it shadows (`alias ls='ls -1'`) or another alias.  Quote or escape the name (`\ls`) to skip the alias.  Aliases are not yet saved between sessions.

## Other commands

| Command | Description |
|---|---|
| `echo [-n] args...` | Print arguments; `-n` omits the line break |
| `cat [file...]` | Print files, or stdin when no files (or `-`) are given |
| `ls [-la1] [path...]` | List files.  `-l` long format, `-a` show hidden files, `-1` one per line (the default when piped) |

Other commands are MiniScript files in the directories of `env.mashPaths` (by default `/usr/mash`, then `/sys/mash`).  A name containing `/` is run as a path, with `.ms` added if needed.  A command not found gives status 127.

## Writing a command

Create `/usr/mash/hello.ms`:

```miniscript
main = function(args, ctx)
	print "Hello, " + args.join(" ")
	return 0   // exit status (null also means 0)
end function
```

- `print` writes to the command's stdout (screen, pipe, or file), and `printErr` writes to its stderr.
- `ctx.stdin` is a list of input lines, or `null` when nothing is piped or redirected.
- `ctx.stdoutIsTerminal` is true when output goes straight to the screen.
- `ctx.shell` gives access to the shell's state.
- A runtime error in a command stops mash itself.

## Not supported (yet)

Command substitution `$(...)`, backticks, `${x:-y}` and other parameter forms, arithmetic, `if`/`for`/`while`/functions (use MiniScript), `&` and job control, subshells `( )` and grouping `{ }`, `2>` and other file-descriptor redirection, here-documents, brace expansion `{a,b}`, `name=value` assignment, history expansion `!`, and startup files.
