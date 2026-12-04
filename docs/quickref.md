# mash Quick Reference

What works in mash today, for readers who already know bash.

## Starting

Run `mash.ms` from `/usr`, e.g. `cd "/usr"; run "mash"`.  Type `exit` to quit.

Unless another shell is already set, mash makes itself Mini Micro's shell (`env.shell`), so that when a program you `run` ends, you come back to mash.

mash also works in command-line MiniScript: `miniscript path/to/mash.ms`.  It finds its commands in the `mash` folder next to `mash.ms`.  There, `edit`, `run`, `view`, and `$findFile` report that they need Mini Micro; colors are ignored; and `more` asks you to press Return (or type `q` and Return) instead of a single key.

### Settings

mash keeps its settings in `env.mash`, which it fills in with defaults the first time it runs.  Change them from MiniScript (e.g. in a startup script) to customize mash:

| Setting | Meaning |
|---|---|
| `env.mash.paths` | Directories searched for commands (default `["/usr/mash", "/sys/mash"]`; on the command line, the `mash` folder next to `mash.ms` and next to `miniscript`) |
| `env.mash.aliases` | Aliases, as a map from name to value (both strings); default `{"dir": "ls -la"}` |
| `env.mash.promptColor` | Color of the prompt |
| `env.mash.commandColor` | Color of the commands you type |

Since these live in `env`, they last until Mini Micro restarts, even if you quit and restart mash.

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
- `$findFile` (Mini Micro only): pops up the file dialog, and expands to the absolute path of the file you select, e.g. `view $findFile`.  Cancel stops the command, with status 1.  Each use pops up its own dialog, when that command runs (so `cp $findFile $findFile` asks twice).
- `$?` and `$findFile` are special variables: they can't be set, and `set` doesn't list them.
- `~` at the start of a word (alone or before `/`): `$HOME`, which is `/usr` by default.
- `$OLDPWD`: the previous directory, set by `cd`, `pushd`, and `popd` (and used by `cd -`).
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
| `cd -` | Go back to the previous directory (`$OLDPWD`), and print it |
| `pwd` | Print the current directory |
| `exit [n]` | Exit mash, with status `n` (default: last status) |
| `set` | List variables |
| `set name [value...]` | Set a variable (the words joined with spaces) |
| `unset name...` | Remove variables |
| `alias` | List aliases |
| `alias name='words...'` | Define an alias |
| `alias name` | Show an alias |
| `unalias name...` | Remove aliases |
| `which name...` | Show whether each name is an alias, a built-in, or a command file |

Aliases are limited to a simple list of words, with no operators.  They replace only the first word of a command, so they can rename a command and add arguments (`alias dir='ls -la'`).  An alias may use the command it shadows (`alias ls='ls -1'`) or another alias.  Quote or escape the name (`\ls`) to skip the alias.  Aliases are kept in `env.mash.aliases` (see Settings), so they survive quitting and restarting mash, but they are not saved to disk.  `dir` is defined (as `ls -la`) by default.

## Other commands

| Command | Description |
|---|---|
| `help [topic]` | With no topic (or `topics`), list the commands and other help topics.  With one, show help on that mash topic (`syntax`, `quoting`, `variables`, `globs`, `aliases`, `writing`), or command, or else Mini Micro's help on it (`help files`) |
| `echo [-n] args...` | Print arguments; `-n` omits the line break |
| `cat [file...]` | Print files, or stdin when no files (or `-`) are given |
| `head [-n count] [file...]` | Print the first 10 (or `count`) lines.  `-n -3` prints all but the last 3 |
| `tail [-n count] [file...]` | Print the last 10 (or `count`) lines.  `-n +3` prints from line 3 on |
| `sort [-fnru] [file...]` | Sort lines.  `-f` ignores case, `-n` compares leading numbers, `-r` reverses, `-u` drops repeated lines |
| `more [file...]` | Show text a screenful at a time, using Mini Micro's `pageThrough`: space or Return for the next screen, `q` or Esc to quit.  Long lines are cut off at the screen edge.  When piped or redirected, just copies its input |
| `wc [-lwc] [file...]` | Count lines, words, and characters (all three by default) |
| `grep [-cilnvx] [-o template] pattern [file...]` | Print lines matching a pattern (see below).  `-c` count, `-i` ignore case, `-l` file names only, `-n` line numbers, `-v` non-matching lines, `-x` whole lines only, `-o` print the filled-in template for each match |
| `replace [-1iwx] pattern template [file...]` | Replace each match with the filled-in template; other lines pass through.  `-1` first match per line only, `-w` write back to the files |
| `clear` | Clear the screen |
| `edit [file]` | Open the Mini Micro code editor on `file`, or on the current program |
| `run [file]` | Run `file`, or the current program.  It replaces mash; when it ends, you're back in mash (via `env.shell`) |
| `view file...` | View each file in turn: show a picture, page through text, or play a sound |
| `ls [-la1] [path...]` | List files.  `-l` long format, `-a` show hidden files, `-1` one per line (the default when piped) |
| `mkdir [-p] dir...` | Make directories.  `-p` makes missing parents too, and allows existing directories |
| `cp [-rn] src... dest` | Copy files.  `-r` copies directories recursively, `-n` never overwrites |
| `mv [-n] src... dest` | Move or rename files and directories.  `-n` never overwrites |
| `rm [-rf] path...` | Remove files.  `-r` removes directories recursively, `-f` ignores missing paths |
| `pushd [dir]` | Save the current directory on the directory stack, and change to `dir`.  With no `dir`, swap the current directory with the top of the stack |
| `popd` | Change to the directory on top of the stack, and remove it |
| `dirs` | Print the current directory, then the stack (most recent first) |
| `find [path...] [expression]` | List the files and directories under each path (default `.`) that match the expression (see below) |

Commands that read text take stdin when given no files, or a file named `-`.  `head -5` is short for `head -n 5` (likewise `tail -5` and `tail +5`).  With several files, `head` and `tail` put a `==> name <==` header before each, and `wc` adds a total.  `sort` compares by character code, so `B` sorts before `a` (as with `LC_ALL=C`).  `wc -c` counts a line break after every line.  `pushd` and `popd` print the stack afterwards, like `dirs`; the stack is kept in `env.dirStack`, so it survives quitting and restarting mash.

### Patterns (`grep` and `replace`)

`grep` and `replace` use field patterns instead of regular expressions: literal text with fields in braces (just like the `match` and `fill` methods from `stringUtil`).  A field matches any run of characters, possibly none.

- `{}` is an unnamed field; `{name}` captures its text under that name, for use in a template.
- A name used twice must match the same text both times, and then can't be empty: `grep '{w} {w}'` finds doubled words.
- `{{` and `}}` are a literal `{` and `}`.
- A pattern can match anywhere in a line (so `foo{}.txt` is like the glob `*foo*.txt*`), unless you use `-x`.  A pattern with no fields just finds that text.
- A field at the start of the pattern starts where the line does, if it can; one at the end runs to the end of the line; others match as little as they can.  So `{name}.{ext}` on `a.b.c` gives `a` and `b.c`.
- In a template, `{name}` becomes that field's text, `{{` and `}}` become `{` and `}`, and anything else is copied as it is.

For example, `grep -o '{v}: {n}' '{n} = {v}' f` prints each assignment in `f` backwards, and `replace -x '{last}, {first}' '{first} {last}' names` swaps names around.  Quote patterns, since mash globs unquoted `*`, `?`, and `[` and breaks arguments on spaces.  `grep` exits with 0 if it found a line, 1 if not, or 2 on an error.

### Finding files (`find`)

`find` walks each directory tree, visiting each directory before its contents and the entries of a directory in sorted order, and prints the path of every entry for which the expression is true.  The expression is made of:

| Primary | True when |
|---|---|
| `-name pattern` | The entry's name matches a glob pattern (`-iname` ignores case) |
| `-path pattern` | The path, as printed, matches a glob pattern (`-ipath` ignores case) |
| `-type f`, `-type d` | The entry is a file, or a directory |
| `-empty` | The entry is an empty file, or a directory with nothing in it |
| `-print` | Always: prints the path |
| `-prune` | Always: doesn't descend into this directory |

Combine them with `!` or `-not`, `-a` or `-and` (or just put them side by side), and `-o` or `-or`, from highest precedence to lowest; group them with `\(` and `\)` (escaped or quoted, as mash doesn't do subshells).  If there is no `-print`, each entry the whole expression selects is printed.  `-maxdepth n` and `-mindepth n` limit how many levels below the starting paths are shown, wherever they appear.  In find's glob patterns, `*` and `?` match `/` and a leading `.` too, and `\` escapes a character.  Quote patterns, or mash will expand them first.  For example, `find . -name .git -prune -o -name '*.ms' -print` lists scripts outside `.git` directories.  `find` exits with 1 if a path couldn't be read, or 2 for a bad expression.

### Other Details

`edit`, `run`, and `view` pass straight through to Mini Micro's functions of the same names (so `edit` and `run` add `.ms` to a file name as needed), and work only in Mini Micro.

With `cp` and `mv`, a `dest` that is an existing directory receives each `src` under its own name; with more than one `src`, it must be a directory.  An existing file at the destination is replaced without asking, unless you use `-n`: then anything already there is skipped silently (but `cp -rn` still copies new files into existing directories).  `rm` refuses to remove `.`, `..`, or a disk root such as `/usr`.

Other commands are MiniScript files in the directories of `env.mash.paths` (by default `/usr/mash`, then `/sys/mash`).  A name containing `/` is run as a path, with `.ms` added if needed.  A command not found gives status 127.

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
- `help mycmd` shows the comment lines (`//`) at the top of the file, so start it with a description and usage line.  Text in backticks there is shown in another color (as in Mini Micro's `help`), for things to type.  Or define a `help` function (no parameters), and `help mycmd` calls that instead.
- `parseOptions(args, spec, usage)` parses options getopt-style (see below).
- `mash/.fileUtil.ms` has shared helpers (`absPath`, `baseName`, `joinPath`, `isDir`, `isWithin`, `pathPrefixes`, `errorText`, and `inputLines` for reading a file operand or stdin).  To call them directly, put this line at the top of your command:
  `import ".fileUtil"; for kv in locals[".fileUtil"]; locals[kv.key] = @kv.value; end for`
- `mash/.pattern.ms` has field patterns: `Pattern.Make(text, ignoreCase, wholeLine)` (which returns an error message for a bad pattern), with methods `matches`, `find`, `findAll`, and `replace`; and `fill(template, fields)`.  Import it the same way.

### Options

```miniscript
main = function(args, ctx)
	opts = parseOptions(args, "rn:", "mycmd [-r] [-n count] file...")
	if opts == null then return 2   // error and usage already printed
	if opts.r then ...              // 0 if absent, 1 for -r, 2 for -rr...
	count = opts.n                  // a string, or null if not given
	for f in opts.args ...          // the operands
end function
```

- `spec` lists the option letters; a letter followed by `:` takes a value.
- `-r -n 5`, `-rn5`, and `-rn 5` all work.  Options and operands may be mixed (`mycmd a.txt -r`), and a repeated option's last value wins.  A repeated flag counts up, so `-vv` (or `-v -v`) makes `opts.v` 2.
- `--` ends the options, and a lone `-` is an operand.  Start `spec` with `+` to end the options at the first operand instead.
- Every letter in `spec` has an entry in the result, so `opts.r` is safe to test.  (Use `opts["1"]` for a digit.)
- On an unknown option, a missing value, or any `--long` option, it prints an error (prefixed with the command name) and the usage line to stderr, and returns `null`.
- A runtime error in a command stops mash itself.

## Not supported (yet)

Command substitution `$(...)`, backticks, `${x:-y}` and other parameter forms, arithmetic, `if`/`for`/`while`/functions (use MiniScript), `&` and job control, subshells `( )` and grouping `{ }`, `2>` and other file-descriptor redirection, here-documents, brace expansion `{a,b}`, `name=value` assignment, history expansion `!`, and startup files.
