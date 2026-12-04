// Show help on mash commands and other topics.
// Usage: `help [topic]`
// With no topic, lists the available commands (built-in and external),
// and the other topics: those about mash, and Mini Micro's own help
// topics.  With a topic, shows:
//   - the same list, for `help topics` (Mini Micro's name for its list);
//   - the help for that mash topic (e.g. `help syntax`), if it is one;
//   - otherwise, if it names a command, that command's help: what its
//     `help` function prints, if it has one, or else the comment lines
//     at the top of its file;
//   - otherwise, Mini Micro's help on that topic (e.g. `help files`).

import "ls"	// for columnize

USAGE = "help [topic]"
INDENT = "   "
SYS_TOPICS_PATH = "/sys/help/topics.txt"

// Help on the mash shell itself, by topic name.  Text in backticks is
// something you would type, shown in another color (see printMarked).
// Lines should fit in 67 columns (the Mini Micro screen is 68 wide),
// not counting the backticks.
topics = {}
topics.syntax = [
	"Running commands:",
	"  `a; b`        run a, then b (a line break works too)",
	"  `a && b`      run b only if a succeeds (exit status 0)",
	"  `a || b`      run b only if a fails",
	"  `a | b`       pipe the output of a into b",
	"  `cmd <file`   read stdin from file",
	"  `cmd >file`   write stdout to file (created or replaced)",
	"  `cmd >>file`  append stdout to file",
	"  `# comment`   a comment, at the start of a word",
	"`&&` and `||` have equal precedence, and group left to right.",
	"Pipeline stages run one after another, not at the same time.",
	"A line left unfinished (in an open quote, or ending with `\`, `|`, `&&`,",
	"`||`, or `>`) continues on the next line, with a `>` prompt.",
	"See also: `help quoting`, `help variables`, `help globs`"]
topics.quoting = [
	"Quoting:",
	"  `'...'`   fully literal",
	"  `""...""`   literal, except `$var`; `\` escapes only `$ "" \` and newline",
	"  `\c`      a literal c (outside quotes)",
	"`""""` is an empty argument.  Quoted and unquoted parts next to each",
	"other join into one word: `a""b c""'d'` is the single word ab cd.",
	"Quote (or escape) spaces, and any of these characters, to use them",
	"literally:  `; & | < > $ * ? [ # ' "" \ ~`"]
topics.variables = [
	"Variables:",
	"  `$name`, `${name}`  a shell variable ("""" if it isn't set)",
	"  `$?`              the exit status of the last command",
	"  `$OLDPWD`         the previous directory (used by `cd -`)",
	"  `$findFile`       pops up the file dialog, and gives the path of",
	"                  the file you pick (Mini Micro only)",
	"  `~`               $HOME, at the start of a word (/usr by default)",
	"Set a variable with `set name value...` (not name=value).  List",
	"them with `set`, and remove them with `unset`.",
	"`$x` is always exactly one argument, even when unquoted, whatever",
	"it contains: mash does no word splitting."]
topics.globs = [
	"Wildcards (globbing):",
	"  `*`       any run of characters (except /)",
	"  `?`       any one character (except /)",
	"  `[abc]`   any one of the listed characters; also ranges like",
	"          `[a-z]`, and `[!abc]` (or `[^abc]`) for any character but these",
	"A word with wildcards becomes the sorted list of matching paths.",
	"Names starting with . match only if the pattern starts with . too.",
	"A pattern that matches nothing is an error; quote it to pass it to",
	"a command as it is.  Wildcards from variables are never expanded."]
topics.aliases = [
	"Aliases:",
	"  `alias`               list all aliases",
	"  `alias name='words'`  define an alias",
	"  `alias name`          show an alias",
	"  `unalias name...`     remove aliases",
	"An alias replaces the first word of a command, so it can rename a",
	"command and add arguments: after `alias dir='ls -la'`, the command",
	"`dir /usr` runs `ls -la /usr`.  Its value must be a simple list of",
	"words (no `|`, `;`, and so on).  An alias may use the command it",
	"shadows (`alias ls='ls -1'`).  Quote or escape the name (`\ls`) to",
	"skip the alias.  Aliases are not saved between sessions."]
topics.writing = [
	"Writing a command:",
	"Each external command is a MiniScript file named after it, in one",
	"of the directories in `env.mash.paths` (by default /usr/mash, then",
	"/sys/mash).  For example, /usr/mash/hello.ms could be:",
	"",
	"   `main = function(args, ctx)`",
	"   `    print ""Hello, "" + args.join("" "")`",
	"   `    return 0   // exit status (null also means 0)`",
	"   `end function`",
	"",
	"`print` writes to the command's output (screen, pipe, or file), and",
	"`printErr` to its error output.  `ctx.stdin` is the list of input",
	"lines, or null when nothing is piped or redirected in.  To parse",
	"options, use `parseOptions(args, spec, usage)`; see mash.ms.",
	"For help, start the file with comment lines (`//`) describing the",
	"command, which `help` will show; or, define a `help` function, and",
	"`help` will call that instead.  Comment lines can use backticks to",
	"mark things to type, as Mini Micro's help does."]

// Help on the built-in commands, by name.
builtinHelp = {}
builtinHelp.cd = [
	"Usage: `cd [dir]`",
	"Change the current directory to dir (default: $HOME).",
	"`cd -` goes back to the previous directory ($OLDPWD), and prints it."]
builtinHelp.pwd = [
	"Usage: `pwd`",
	"Print the current directory."]
builtinHelp.exit = [
	"Usage: `exit [status]`",
	"Exit mash, with the given status (default: the last command's)."]
builtinHelp.set = [
	"Usage: `set [name [value ...]]`",
	"With no arguments, list the shell variables.  Otherwise, set the",
	"variable name to the values, joined with spaces.",
	"See also: `help variables`"]
builtinHelp.unset = [
	"Usage: `unset name ...`",
	"Remove the given shell variables."]
builtinHelp.alias = [
	"Usage: `alias [name[=value] ...]`",
	"With no arguments, list all aliases.  `name=value` defines an",
	"alias, and a name alone shows that alias.  See: `help aliases`"]
builtinHelp.unalias = [
	"Usage: `unalias name ...`",
	"Remove the given aliases."]
builtinHelp.which = [
	"Usage: `which name ...`",
	"Show what each command name refers to: an alias, a built-in, or",
	"the path of a command file."]

printMarked = function(ctx, line)
	"Print a line, showing text in backticks in another color on the Mini Micro screen; elsewhere, just drop the backticks."
	if ctx.stdoutIsTerminal and globals.hasIndex("_printMark") then
		globals._printMark line
	else
		ctx.print line.replace("`", "")
	end if
end function

printAllMarked = function(ctx, lines)
	"Print the given lines with printMarked."
	for line in lines
		printMarked ctx, line
	end for
end function

builtinNames = function(shell)
	"Return the names of the shell's built-in commands."
	if shell.hasIndex("builtins") and shell.builtins isa map then return shell.builtins.indexes
	return builtinHelp.indexes
end function

commandNames = function(shell)
	"Return the sorted names of all commands: built-ins, and scripts in env.mash.paths."
	found = {}
	for name in builtinNames(shell)
		found[name] = true
	end for
	if env.hasIndex("mash") and env.mash isa map and env.mash.hasIndex("paths") then
		for dir in env.mash.paths
			names = shell.children(dir)
			if names == null then continue
			for name in names
				if name.len > 3 and name[-3:] == ".ms" and name[0] != "." then found[name[:-3]] = true
			end for
		end for
	end if
	result = found.indexes
	result.sort
	return result
end function

indented = function(lines)
	"Return the given lines, each with INDENT before it."
	result = []
	for line in lines
		result.push INDENT + line
	end for
	return result
end function

overviewLines = function(shell)
	"Return the lines to show for help with no topic."
	width = ls.MAX_LINE_LEN - INDENT.len
	lines = ["Available commands:"]
	lines += indented(ls.columnize(commandNames(shell), width))
	lines.push "Other topics:"
	names = topics.indexes
	names.sort
	lines += indented(ls.columnize(names, width))
	sysLines = shell.readLines(SYS_TOPICS_PATH)
	if sysLines then
		for line in sysLines
			if line[:INDENT.len] == INDENT then lines.push line
		end for
	end if
	lines.push ""
	lines.push "For more, enter `help` and a command or topic, e.g.: `help ls`"
	return lines
end function

headerComment = function(lines)
	"Return the comment lines (//) at the start of the given file lines, without the //."
	result = []
	for line in lines
		if line[:2] != "//" then break
		line = line[2:]
		if line and line[0] == " " then line = line[1:]
		result.push line
	end for
	return result
end function

// Word wrapping, for comment headers written wider than the screen.
// Widths don't count backticks (which printMarked doesn't show).

indentOf = function(line)
	"Return the number of spaces at the start of line."
	i = 0
	while i < line.len and line[i] == " "
		i += 1
	end while
	return i
end function

trimRight = function(s)
	"Return s without any spaces at the end."
	i = s.len
	while i > 0 and s[i-1] == " "
		i -= 1
	end while
	return s[:i]
end function

visibleLen = function(s)
	"Return the length of s, not counting backticks."
	return s.replace("`", "").len
end function

wrapText = function(s, width, indent=0, hang=0)
	"Word-wrap s into lines no wider than width (if possible), the first starting with indent spaces, and the rest with hang spaces."
	result = []
	prefix = " " * indent
	while true
		avail = width - prefix.len
		if visibleLen(s) <= avail then break
		// Break at the last space that leaves at most avail visible
		// characters before it; or failing that, the first space.
		breakAt = null
		vis = 0
		for i in s.indexes
			c = s[i]
			if c == "`" then continue
			if c == " " and i > 0 then
				if vis <= avail or breakAt == null then breakAt = i
				if vis > avail then break
			end if
			vis += 1
		end for
		if breakAt == null then break
		head = trimRight(s[:breakAt])
		rest = s[breakAt + indentOf(s[breakAt:]):]
		if head.split("`").len % 2 == 0 then	// inside a marked span: close it, and reopen it
			head += "`"
			rest = "`" + rest
		end if
		result.push prefix + head
		s = rest
		prefix = " " * hang
	end while
	result.push prefix + s
	return result
end function

isUsageLine = function(line)
	"Return whether line is a usage line (which stays on a line of its own)."
	return line[indentOf(line):].indexOf("Usage:") == 0
end function

hangFor = function(line)
	"Return the indent for continuing an indented item: after the bullet of a - or * item; where its description starts, after a gap of 2 or more spaces; or else 4 more than the item."
	ind = indentOf(line)
	if ["- ", "* "].indexOf(line[ind:ind+2]) != null then return ind + 2
	gap = line.indexOf("  ", ind)
	if gap != null then
		col = gap + indentOf(line[gap:])
		if col < line.len then return col
	end if
	return ind + 4
end function

wrapHeader = function(lines, width)
	"Rewrap the blocks of the given help lines that are wider than width."
	result = []
	i = 0
	while i < lines.len
		line = lines[i]
		ind = indentOf(line)
		j = i + 1
		// A block is an indented item, with any lines indented more; or a
		// paragraph of unindented lines; or a blank or usage line alone.
		if ind == line.len or isUsageLine(line) then
			// (alone)
		else if ind > 0 then
			while j < lines.len and indentOf(lines[j]) > ind and indentOf(lines[j]) < lines[j].len
				j += 1
			end while
		else
			while j < lines.len and indentOf(lines[j]) == 0 and lines[j] and not isUsageLine(lines[j])
				j += 1
			end while
		end if
		block = lines[i:j]
		tooWide = false
		for b in block
			if visibleLen(b) > width then tooWide = true
		end for
		if not tooWide then
			result += block
		else
			if block.len > 1 then hang = indentOf(block[1]) else hang = hangFor(line)
			if ind == 0 and not isUsageLine(line) then hang = 0
			if isUsageLine(line) then hang = ind + 4
			text = trimRight(line)
			for b in block[1:]
				if text[-1] == "." then text += "  " else text += " "
				text += trimRight(b[indentOf(b):])
			end for
			result += wrapText(text[ind:], width, ind, hang)
		end if
		i = j
	end while
	return result
end function

commandHelp = function(name, path, ctx)
	"Show the help for the command script at path; return the exit status."
	module = ctx.shell.loadCommand(path)
	if module isa map and module.hasIndex("help") and @module.help isa funcRef then
		module.print = @ctx.print
		module.printErr = @ctx.printErr
		module.parseOptions = @ctx.parseOptions
		module.help
		return 0
	end if
	lines = ctx.shell.readLines(path)
	if lines then lines = wrapHeader(headerComment(lines), ls.MAX_LINE_LEN)
	if not lines then
		ctx.printErr "help: no help available for " + name
		return 1
	end if
	printAllMarked ctx, lines
	return 0
end function

showHelp = function(topic, ctx)
	"Show the help for the given topic or command name; return the exit status."
	if topics.hasIndex(topic) then
		printAllMarked ctx, topics[topic]
		return 0
	end if
	if builtinNames(ctx.shell).indexOf(topic) != null then
		if builtinHelp.hasIndex(topic) then
			printAllMarked ctx, builtinHelp[topic]
		else
			ctx.print topic + ": mash built-in"
		end if
		return 0
	end if
	if topic.indexOf("/") == null then
		path = ctx.shell.findCommand(topic)
		if path != null then return commandHelp(topic, path, ctx)
	end if
	if not globals.hasIndex("help") or not @globals.help isa funcRef then
		ctx.printErr "help: no help available for " + topic
		return 1
	end if
	globals.help topic	// (Mini Micro's help, which prints to the screen)
	return 0
end function

main = function(args, ctx)
	"Show help on a command or topic, or list them all."
	if args.len > 1 then
		ctx.printErr "help: too many arguments"
		ctx.printErr "usage: " + USAGE
		return 2
	end if
	if not args or args[0] == "topics" then
		printAllMarked ctx, overviewLines(ctx.shell)
		return 0
	end if
	return showHelp(args[0], ctx)
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: help"

	errorCount = 0
	assertEqual = function(actual, expected, note="")
		"Report a test failure if actual does not equal expected."
		if actual != expected then
			if note then note = " (" + note + ")"
			print "Unit test failure" + note + ": expected " + expected + ", got " + actual
			outer.errorCount = errorCount + 1
		end if
	end function

	// Topic text should fit on the Mini Micro screen.
	for kv in topics + builtinHelp
		for line in kv.value
			line = line.replace("`", "")
			if line.len > 67 then assertEqual line.len, 67, "line too long in " + kv.key + ": " + line
		end for
	end for

	assertEqual headerComment(["// Do it.", "// Usage: x", "//", "//   -a: all", "", "// not this"]),
		["Do it.", "Usage: x", "", "  -a: all"]
	assertEqual headerComment(["main = 1"]), []

	// word wrapping
	assertEqual wrapText("one two three four", 9), ["one two", "three", "four"]
	assertEqual wrapText("one two three", 13), ["one two three"]
	assertEqual wrapText("one  two.  Three", 8, 2, 4), ["  one", "    two.", "    Three"]
	assertEqual wrapText("a `b c` d", 3), ["a `b`", "`c` d"], "marked spans are closed and reopened"
	assertEqual wrapText("`abc` `def`", 3), ["`abc`", "`def`"], "backticks don't count"
	assertEqual wrapText("abcdefgh ij", 4), ["abcdefgh", "ij"], "a long word"
	assertEqual wrapText("abcdefgh", 4), ["abcdefgh"]
	hdr = ["Do things.", "Usage: x [-ab]", "  -a: an option", "  -b: one that", "      wraps", "Some text that", "goes on.", "", "  -c   a b c"]
	assertEqual wrapHeader(hdr, 20), hdr, "narrow enough"
	assertEqual wrapHeader(hdr, 12), ["Do things.", "Usage: x", "    [-ab]",
		"  -a: an", "      option", "  -b: one", "      that", "      wraps",
		"Some text", "that goes", "on.", "", "  -c   a b c"]
	assertEqual wrapHeader(["  -c   a b c d"], 12), ["  -c   a b c", "       d"], "hang at the description"
	assertEqual wrapHeader(["  - one two three"], 12), ["  - one two", "    three"], "a bullet"
	assertEqual wrapHeader(["Ends. Here", "next"], 9), ["Ends.", "Here next"]
	assertEqual wrapHeader(["Ends here.", "Next one and more yes"], 20), ["Ends here.  Next one", "and more yes"], "two spaces after a period"

	// a fake shell, with commands in /m1 and /m2, and a Mini Micro topics file
	shell = {}
	shell.builtins = {"cd": 1, "zap": 1}
	shell.files = {}
	shell.files["/m1/foo.ms"] = ["// Foo things.", "// Usage: foo", "", "main = 0"]
	shell.files["/m1/bare.ms"] = ["main = 0"]
	shell.files["/m2/foo.ms"] = ["// shadowed"]
	shell.files["/m2/bar.ms"] = ["// Bar."]
	shell.files[SYS_TOPICS_PATH] = ["Available topics:", "   files     coding", "", "(see)"]
	shell.children = function(dir)
		if dir == "/m1" then return ["foo.ms", "bare.ms", ".util.ms", "notes.txt"]
		if dir == "/m2" then return ["foo.ms", "bar.ms"]
		return null
	end function
	shell.readLines = function(path)
		if self.files.hasIndex(path) then return self.files[path]
	end function
	shell.findCommand = function(name)
		for dir in env.mash.paths
			path = dir + "/" + name + ".ms"
			if self.files.hasIndex(path) then return path
		end for
	end function
	shell.modules = {}
	shell.loadCommand = function(path)
		if self.modules.hasIndex(path) then return self.modules[path]
		return {}
	end function
	withHelp = {}
	withHelp.help = function
		self.print "Help for bar."	// (a real command's help can just use print)
	end function
	shell.modules["/m2/bar.ms"] = withHelp

	out = []
	err = []
	ctx = {"shell": shell}
	ctx.print = function(s=""); out.push s; end function
	ctx.printErr = function(s=""); err.push s; end function
	ctx.parseOptions = null
	ctx.stdoutIsTerminal = false
	run = function(args)
		outer.out = []
		outer.err = []
		status = main(args, ctx)
		return [status, out, err]
	end function

	savedMash = null
	if env.hasIndex("mash") then savedMash = env.mash
	env.mash = {"paths": ["/m1", "/m2", "/nowhere"]}

	assertEqual commandNames(shell), ["bar", "bare", "cd", "foo", "zap"]
	r = run([])
	assertEqual r[0], 0
	assertEqual r[1][0], "Available commands:"
	assertEqual r[1][1], "   bar   bare  cd    foo   zap"
	assertEqual r[1][2], "Other topics:"
	assertEqual r[1][4], "   files     coding", "Mini Micro topics follow ours"
	assertEqual r[1].len, 7
	assertEqual r[2], []

	assertEqual run(["topics"]), r, "same as no topic"
	unmarked = function(lines)
		result = []
		for line in lines
			result.push line.replace("`", "")
		end for
		return result
	end function
	assertEqual run(["globs"]), [0, unmarked(topics.globs), []]
	assertEqual run(["cd"]), [0, unmarked(builtinHelp.cd), []]
	assertEqual run(["cd"])[1][0], "Usage: cd [dir]", "backticks dropped"
	assertEqual run(["zap"]), [0, ["zap: mash built-in"], []]
	assertEqual run(["foo"]), [0, ["Foo things.", "Usage: foo"], []], "the first foo found"
	assertEqual run(["bar"]), [0, ["Help for bar."], []], "a help function"
	assertEqual run(["bare"]), [1, [], ["help: no help available for bare"]]
	assertEqual run(["a", "b"])[0], 2

	// anything else goes to the global help function
	hadHelp = globals.hasIndex("help")
	if hadHelp then savedHelp = @globals.help
	globals.help = function(topic); out.push "global help: " + topic; end function
	assertEqual run(["files"]), [0, ["global help: files"], []]
	assertEqual run(["/m1/foo"]), [0, ["global help: /m1/foo"], []], "not a path"

	// on the Mini Micro screen, lines go to _printMark, backticks and all
	hadMark = globals.hasIndex("_printMark")
	if hadMark then savedMark = @globals._printMark
	globals._printMark = function(s); out.push "marked: " + s; end function
	assertEqual run(["cd"])[1][0], "Usage: cd [dir]", "not the screen"
	ctx.stdoutIsTerminal = true
	assertEqual run(["cd"])[1][0], "marked: Usage: `cd [dir]`"
	assertEqual run(["foo"])[1], ["marked: Foo things.", "marked: Usage: foo"]
	ctx.stdoutIsTerminal = false
	if hadMark then globals._printMark = @savedMark else globals.remove "_printMark"
	globals.remove "help"
	assertEqual run(["files"]), [1, [], ["help: no help available for files"]]
	if hadHelp then globals.help = @savedHelp

	if savedMash == null then env.remove "mash" else env.mash = savedMash

	if errorCount == 0 then
		print "All tests passed."
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then runUnitTests
