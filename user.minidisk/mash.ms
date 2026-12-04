// Main program for the mash shell.
// It provides the command parser/interpreter, and launches little
// programs in the search path to do most of the work.
//
// Run this file to start the shell.  To run the unit tests instead:
//   import "mash"; mash.runUnitTests
//
// Each external command is a MiniScript file named after the command
// (e.g. echo.ms) in one of the directories in env.mash.paths.  It must
// define a main function, which mash calls with the (expanded) arguments
// after the command name, and a Context:
//
//   main = function(args, ctx)
//       print "Hello from " + ctx.name
//       return 0    // exit status; null also means 0
//   end function
//
// Before calling main, mash replaces the module's print function with one
// that writes to the command's stdout, and adds a printErr function that
// writes to its stderr, and a parseOptions function for parsing command-
// line options (see parseOptionsCore below):
//
//   opts = parseOptions(args, "rn:", "mycmd [-r] [-n count] file ...")
//   if opts == null then return 2   // (error and usage already reported)
//   if opts.r then ...              // and opts.n, opts.args (the operands)
//
// (These are also available as ctx.print, ctx.printErr, and
// ctx.parseOptions, e.g. for use by helper libraries.)  ctx.stdin is a list
// of input lines, or null when input is not redirected or piped.
// ctx.stdoutIsTerminal is true when output goes directly to the screen
// (rather than to a pipe or file), e.g. to choose between columns and
// one item per line.
//
// Streams are line-oriented: stdin and buffered output are lists of
// strings, one per line, without line terminators.  Pipeline stages run
// one after another, each one's buffered output becoming the next one's
// stdin.

import "mash_parser"
// Use the parser's own copy of the lexer module (each import loads a
// separate copy, and the parser's tokens are instances of its classes).
mash_lexer = mash_parser.mash_lexer

LF = char(10)
CR = char(13)
realPrint = @print

if version.hostName != "Mini Micro" then
	// Stub out the handful of Mini Micro-isms that this code uses,
	// so that it can work on command-line or other environments too.
	color = {}
	color.white = "#FFFFFF"
	color.black = "#000000"
	color.red = "#FF0000"
	color.lerp = function(a,b); return a; end function
	text = {}
	text.color = color.white
	text.backColor = color.black
	_sourceFile = ""
end if

// Start by setting up mash options, if not already set.
if not env.hasIndex("mash") or not env.mash isa map then env.mash = {}
if not env.mash.hasIndex("paths") then
	if version.hostName == "Mini Micro" then
		env.mash.paths = ["/usr/mash", "/sys/mash"]
	else
		env.mash.paths = [file.child(env.MS_SCRIPT_DIR, "mash"),
		  file.child(env.MS_EXE_DIR, "mash")]
		env.MS_IMPORT_PATH = join(env.mash.paths, ":") + ":" + env.MS_IMPORT_PATH
	end if
end if
if not env.mash.hasIndex("promptColor") then
	env.mash.promptColor = color.lerp(text.color, text.backColor)
end if
if not env.mash.hasIndex("commandColor") then
	env.mash.commandColor = color.lerp(text.color, color.white)
end if
if not env.mash.hasIndex("aliases") then env.mash.aliases = {"dir":"ls -la"}

// And then set mash as the shell, if no shell is already set.
if not env.hasIndex("shell") or not env.shell then env.shell = _sourceFile

//----------------------------------------------------------------------
// Output streams.  Each has write(s, delimiter), which works like print,
// and close, which finishes any partial line (and returns an error
// message, or null on success).
OutStream = {}
OutStream.write = function(s="", delimiter=null)
end function
OutStream.close = function
end function

// TerminalOut: prints directly to the screen.
TerminalOut = new OutStream
TerminalOut.write = function(s="", delimiter=null)
	if delimiter == null then realPrint s else realPrint s, delimiter
end function

// TerminalErr: prints directly to the screen, in red where possible.
TerminalErr = new TerminalOut
TerminalErr.write = function(s="", delimiter=null)
	if not globals.hasIndex("text") then return super.write(s, delimiter)
	saved = text.color
	text.color = color.red
	super.write s, delimiter
	text.color = saved
end function

// BufferOut: collects output as a list of lines.
BufferOut = new OutStream
BufferOut.lines = null
BufferOut.partial = ""	// text written since the last line break
BufferOut.Make = function
	noob = new self
	noob.lines = []
	return noob
end function
BufferOut.write = function(s="", delimiter=null)
	"Append s and delimiter (default: line break) to our output."
	if delimiter == null then delimiter = LF
	text = self.partial + str(s) + delimiter
	text = text.replace(CR + LF, LF).replace(CR, LF)
	segs = text.split(LF)
	for i in range(0, segs.len - 2, 1)
		self.lines.push segs[i]
	end for
	self.partial = segs[-1]
end function
BufferOut.close = function
	"Finish any partial line."
	if self.partial != "" then self.lines.push self.partial
	self.partial = ""
end function

// FileOut: collects output, then appends it to a file when closed.
// (For > redirection, the file is truncated when the redirection is
// processed, so appending at close works for both > and >>.)
FileOut = new BufferOut
FileOut.Make = function(shell, path)
	noob = super.Make
	noob.shell = shell
	noob.path = path
	return noob
end function
FileOut.close = function
	"Write our output to the file; return an error message, or null."
	super.close
	return self.shell.appendLines(self.path, self.lines)
end function

//----------------------------------------------------------------------
// IO: the standard streams for executing a command or other node.
// stdin is a list of lines (or null for none); stdout and stderr are
// OutStreams.
IO = {}
IO.Make = function(stdin, stdout, stderr)
	noob = new IO
	noob.stdin = stdin
	noob.stdout = stdout
	noob.stderr = stderr
	return noob
end function

makePrinter = function(stream)
	"Return a print-like function that writes to the given OutStream."
	f = function(s="", delimiter=null)
		stream.write s, delimiter
	end function
	return @f
end function

//----------------------------------------------------------------------
// Option parsing, getopt-style.  The spec lists the option letters a
// command accepts; a letter followed by ":" takes a value.  For example,
// with spec "rfn:", these are all equivalent:
//   -r -f -n 5 x      -rf -n5 x      x -rfn 5      -fr x -n 5
// Options and operands may be mixed (GNU-style); "--" ends the options,
// and a lone "-" is an operand.  If the spec starts with "+", options end
// at the first operand instead (e.g. for a command that passes the rest
// of its arguments on to another program).
//
// The result is a map with an entry for every letter in the spec.  For a
// flag, it's the number of times the flag was given: 0 (false) if absent,
// 1 (true) if given once, and more for e.g. -vv.  For an option that takes
// a value, it's the value (a string), or null if absent; if given more
// than once, the last value wins.
// The operands are in the result's "args" entry, as a list.

parseOptionsCore = function(args, spec)
	"Parse args according to a getopt-style spec; return an options map, or an error string."
	stopAtOperand = (spec != "" and spec[0] == "+")
	if stopAtOperand then spec = spec[1:]
	opts = {"args": []}
	takesValue = {}
	i = 0
	while i < spec.len
		c = spec[i]
		if i + 1 < spec.len and spec[i+1] == ":" then
			takesValue[c] = true
			opts[c] = null
			i += 2
		else
			opts[c] = 0
			i += 1
		end if
	end while

	i = 0
	while i < args.len
		arg = args[i]
		i += 1
		if arg == "--" then
			opts.args += args[i:]
			break
		end if
		if arg.len < 2 or arg[0] != "-" then
			if stopAtOperand then
				opts.args += args[i-1:]
				break
			end if
			opts.args.push arg
			continue
		end if
		if arg[1] == "-" then return "unrecognized option '" + arg + "'"
		j = 1
		while j < arg.len
			c = arg[j]
			if not opts.hasIndex(c) then return "invalid option -- '" + c + "'"
			if takesValue.hasIndex(c) then
				// the value is the rest of this argument, or else the next one
				if j + 1 < arg.len then
					opts[c] = arg[j+1:]
				else if i < args.len then
					opts[c] = args[i]
					i += 1
				else
					return "option requires an argument -- '" + c + "'"
				end if
				break
			end if
			opts[c] += 1
			j += 1
		end while
	end while
	return opts
end function

makeOptionParser = function(ctx)
	"Return a parseOptions function for the given command Context."
	core = @parseOptionsCore
	f = function(args, spec, usage=null)
		// Return an options map; or report an error and return null.
		result = core(args, spec)
		if result isa map then return result
		ctx.printErr ctx.name + ": " + result
		if usage then ctx.printErr "usage: " + usage
		return null
	end function
	return @f
end function

// Context: passed to each command (as ctx), giving it access to its
// streams and to the shell.
Context = {}
Context.Make = function(shell, name, args, io)
	noob = new Context
	noob.shell = shell
	noob.name = name
	noob.args = args
	noob.stdin = io.stdin
	noob.stdout = io.stdout
	noob.stderr = io.stderr
	noob.stdoutIsTerminal = io.stdout isa TerminalOut
	noob.print = makePrinter(io.stdout)
	noob.printErr = makePrinter(io.stderr)
	noob.parseOptions = makeOptionParser(noob)
	return noob
end function

// ExpandError: returned by Shell.expandWord when a word can't be expanded.
ExpandError = {}
ExpandError.message = ""
ExpandError.Make = function(message)
	noob = new ExpandError
	noob.message = message
	return noob
end function

//----------------------------------------------------------------------
// Glob patterns.  A pattern component (the text between slashes) is
// compiled into a list of tokens: maps whose kind is "lit" (a literal
// character ch), "?" (any one character), "*" (any run of characters),
// or "[]" (a character class: ranges of [low, high] character codes,
// optionally negated).  Only characters at "eligible" positions (those
// that were unquoted and unescaped in the source) act as wildcards.

parseGlobClass = function(text, eligible, start)
	"Parse a [...] class starting at index start; return a token, or null if unclosed."
	k = start + 1
	negate = false
	if k < text.len and (text[k] == "!" or text[k] == "^") then
		negate = true
		k += 1
	end if
	first = k
	// find the closing ] (which can't be the first member)
	while k < text.len
		if text[k] == "]" and k > first and eligible.hasIndex(k) then break
		k += 1
	end while
	if k >= text.len then return null
	members = text[first:k]
	ranges = []
	j = 0
	while j < members.len
		if j + 2 < members.len and members[j+1] == "-" then
			ranges.push [members[j].code, members[j+2].code]
			j += 3
		else
			ranges.push [members[j].code, members[j].code]
			j += 1
		end if
	end while
	return {"kind": "[]", "negate": negate, "ranges": ranges, "endPos": k}
end function

compileGlob = function(text, eligible)
	"Compile a pattern component into a list of glob tokens."
	tokens = []
	i = 0
	while i < text.len
		c = text[i]
		if not eligible.hasIndex(i) then
			tokens.push {"kind": "lit", "ch": c}
		else if c == "*" then
			if not tokens or tokens[-1].kind != "*" then tokens.push {"kind": "*"}
		else if c == "?" then
			tokens.push {"kind": "?"}
		else if c == "[" then
			cls = parseGlobClass(text, eligible, i)
			if cls == null then
				tokens.push {"kind": "lit", "ch": c}
			else
				tokens.push cls
				i = cls.endPos
			end if
		else
			tokens.push {"kind": "lit", "ch": c}
		end if
		i += 1
	end while
	return tokens
end function

isWildPattern = function(tokens)
	"Return whether the given glob tokens include any wildcard."
	for tok in tokens
		if tok.kind != "lit" then return true
	end for
	return false
end function

globTokenMatches = function(tok, c)
	"Return whether a single-character glob token (not *) matches character c."
	if tok.kind == "lit" then return c == tok.ch
	if tok.kind == "?" then return true
	code = c.code
	found = false
	for r in tok.ranges
		if code >= r[0] and code <= r[1] then
			found = true
			break
		end if
	end for
	return found != tok.negate
end function

globMatch = function(name, tokens)
	"Return whether name matches the given list of glob tokens."
	n = 0			// position in name
	t = 0			// position in tokens
	starT = -1		// token index of the most recent *, if any
	starN = 0		// position in name where that * resumes matching
	while n < name.len
		if t < tokens.len and tokens[t].kind == "*" then
			starT = t
			starN = n
			t += 1
		else if t < tokens.len and globTokenMatches(tokens[t], name[n]) then
			n += 1
			t += 1
		else if starT >= 0 then
			// backtrack: let the last * absorb one more character
			starN += 1
			n = starN
			t = starT + 1
		else
			return false
		end if
	end while
	while t < tokens.len and tokens[t].kind == "*"
		t += 1
	end while
	return t == tokens.len
end function

joinPath = function(prefix, name)
	"Join a directory path prefix (possibly empty) and a name."
	if prefix == "" then return name
	if prefix[-1] == "/" then return prefix + name
	return prefix + "/" + name
end function

//----------------------------------------------------------------------
// Built-in commands: those that need to change the shell's own state.
// Each is called as f(shell, args, ctx), and returns an exit status.
builtins = {}

// cd - goes back to the previous directory ($OLDPWD), and prints it.
builtins.cd = function(shell, args, ctx)
	"Change the current directory (default: $HOME; - for the previous one)."
	if args.len > 1 then
		ctx.printErr "cd: too many arguments"
		return 1
	end if
	back = args and args[0] == "-"
	if back then
		dir = shell.getVar("OLDPWD")
		if not dir then
			ctx.printErr "cd: OLDPWD not set"
			return 1
		end if
	else if args then
		dir = args[0]
	else
		dir = shell.getVar("HOME")
	end if
	err = shell.changeDir(dir)
	if err then
		ctx.printErr "cd: " + err
		return 1
	end if
	if back then ctx.print shell.curDir
	return 0
end function

builtins.pwd = function(shell, args, ctx)
	"Print the current working directory."
	ctx.print shell.curDir
	return 0
end function

builtins.exit = function(shell, args, ctx)
	"Exit the shell, with the given status (default: that of the last command)."
	status = shell.lastStatus
	if args then status = val(args[0])
	shell.done = true
	shell.exitStatus = status
	return status
end function

isValidVarName = function(name)
	"Return whether name is a valid variable name, like [A-Za-z_][A-Za-z0-9_]*."
	if not name or not mash_lexer.isIdentStart(name[0]) then return false
	for c in name
		if not mash_lexer.isIdentChar(c) then return false
	end for
	return true
end function

builtins.set = function(shell, args, ctx)
	"With no arguments, list variables; otherwise set a variable: set name [value ...]"
	if not args then
		names = shell.vars.indexes
		names.sort
		for name in names
			ctx.print name + "=" + shell.vars[name]
		end for
		return 0
	end if
	if not isValidVarName(args[0]) then
		ctx.printErr "set: invalid variable name: " + args[0]
		return 1
	end if
	if specialVars.hasIndex(args[0]) then
		ctx.printErr "set: " + args[0] + ": read-only variable"
		return 1
	end if
	shell.vars[args[0]] = args[1:].join(" ")
	return 0
end function

builtins.unset = function(shell, args, ctx)
	"Remove the given variable(s)."
	for name in args
		shell.vars.remove name
	end for
	return 0
end function

// Aliases are deliberately limited: an alias value must be a simple list
// of words (no operators), which replaces the first word of a command
// when that word is plain unquoted text matching the alias name.  For
// example, `alias dir='ls -la'` makes `dir /usr` run `ls -la /usr`.  The
// value's words are expanded (variables, globs) when the command runs.

quoteForDisplay = function(s)
	"Return s in single quotes, as it could be typed (e.g. it's -> 'it'\''s')."
	return "'" + s.replace("'", "'\''") + "'"
end function

builtins.alias = function(shell, args, ctx)
	"Define aliases (alias name=value ...), show them (alias name ...), or list all (alias)."
	if not args then
		names = env.mash.aliases.indexes
		names.sort
		for name in names
			ctx.print "alias " + name + "=" + quoteForDisplay(env.mash.aliases[name])
		end for
		return 0
	end if
	status = 0
	for arg in args
		eq = arg.indexOf("=")
		if eq == null then
			if env.mash.aliases.hasIndex(arg) then
				ctx.print "alias " + arg + "=" + quoteForDisplay(env.mash.aliases[arg])
			else
				ctx.printErr "alias: " + arg + ": not found"
				status = 1
			end if
			continue
		end if
		name = arg[:eq]
		value = arg[eq+1:]
		err = setAlias(name, value)
		if err then
			ctx.printErr "alias: " + err
			status = 1
		end if
	end for
	return status
end function

builtins.unalias = function(shell, args, ctx)
	"Remove the given alias(es)."
	status = 0
	for name in args
		if env.mash.aliases.hasIndex(name) then
			env.mash.aliases.remove name
		else
			ctx.printErr "unalias: " + name + ": not found"
			status = 1
		end if
	end for
	return status
end function

builtins.which = function(shell, args, ctx)
	"Show what each given command name refers to: an alias, built-in, or file."
	status = 0
	for name in args
		if env.mash.aliases.hasIndex(name) then
			ctx.print name + ": aliased to " + quoteForDisplay(env.mash.aliases[name])
		else if builtins.hasIndex(name) then
			ctx.print name + ": mash built-in"
		else
			path = shell.findCommand(name)
			if path == null then
				ctx.printErr "which: " + name + ": not found"
				status = 1
			else
				ctx.print path
			end if
		end if
	end for
	return status
end function

//----------------------------------------------------------------------
// Shell: the shell state and executor.
Shell = {}
Shell.vars = null		// shell variables (name -> value)
Shell.lastStatus = 0	// status of the most recent command, i.e. $?
Shell.done = false		// set to true by the exit command
Shell.exitStatus = 0
Shell.builtins = builtins	// built-in commands (name -> function), e.g. for help

Shell.Make = function
	noob = new self
	noob.vars = {"HOME": "/usr"}
	return noob
end function

// Aliases.  These are stored in env.mash.aliases as a simple map from
// name to value (both strings), and the value is lexed into words each
// time the alias is applied.

aliasWords = function(name, value)
	"Lex an alias value into a list of Words; return that, or an error message."
	if not value isa string then return name + ": alias value must be a string"
	words = []
	for tok in mash_lexer.lex(value)
		if tok isa mash_lexer.Word then
			words.push tok
		else if tok isa mash_lexer.LexError then
			return name + ": " + tok.message
		else if not tok isa mash_lexer.EOF then
			return name + ": alias value must be a simple command (no operators)"
		end if
	end for
	if not words then return name + ": alias value is empty"
	return words
end function

setAlias = function(name, value)
	"Define an alias; return an error message, or null on success."
	if not name or name.indexOf("/") != null or name.indexOf(" ") != null then
		return "invalid alias name: " + name
	end if
	words = aliasWords(name, value)
	if words isa string then return words
	env.mash.aliases[name] = value
	return null
end function

plainWordText = function(word)
	"Return the text of a word that is a single unquoted text part, or null."
	if word.parts.len != 1 then return null
	p = word.parts[0]
	if not p isa mash_lexer.Text or p.quote != mash_lexer.Quote.BARE then return null
	return p.text
end function

// Replace the first word with its alias value, repeatedly (so one alias
// can refer to another), but using each alias at most once, so that an
// alias can refer to a command of the same name, e.g. alias ls='ls -l'.
// Since env.mash.aliases can be changed directly, a value may be invalid;
// in that case, return an error message (string) instead.
applyAliases = function(words)
	"Return the given list of words with any alias expanded, or an error message."
	used = {}
	while words
		name = plainWordText(words[0])
		if name == null or not env.mash.aliases.hasIndex(name) or used.hasIndex(name) then break
		used[name] = true
		aw = aliasWords(name, env.mash.aliases[name])
		if aw isa string then return "alias " + aw
		words = aw + words[1:]
	end while
	return words
end function

// File system access (overridden in unit tests).

Shell.readLines = function(path)
	"Return the lines of the given file, or null if it can't be read."
	lines = file.readLines(path)
	if lines isa list then return lines
	return null
end function

Shell.writeFileLines = function(path, lines, mode)
	"Write lines to a file opened with the given mode; return an error message or null."
	f = file.open(path, mode)
	if not f isa map then return "cannot open file"
	for line in lines
		f.writeLine line
	end for
	f.close
	return null
end function

Shell.writeLines = function(path, lines)
	"Create or replace a file with the given lines; return an error message or null."
	return self.writeFileLines(path, lines, "w")
end function

Shell.appendLines = function(path, lines)
	"Append lines to a file, creating it if needed; return an error message or null."
	return self.writeFileLines(path, lines, "a")
end function

Shell.fileExists = function(path)
	"Return whether path refers to an existing (non-directory) file."
	info = file.info(path)
	return info isa map and not info.isDirectory
end function

Shell.isDir = function(path)
	"Return whether path refers to an existing directory."
	info = file.info(path)
	return info isa map and info.isDirectory
end function

Shell.curDir = function
	"Return the current working directory."
	return file.curdir
end function

Shell.setDir = function(path)
	"Change the current working directory."
	file.setdir path
end function

// Commands that change directory (cd, pushd, popd) should use this, so
// that cd - can go back.
Shell.changeDir = function(dir)
	"Change to the given directory, saving the old one in $OLDPWD; return an error message, or null on success."
	if not self.isDir(dir) then return dir + ": No such directory"
	old = self.curDir
	self.setDir dir
	self.vars.OLDPWD = old
	return null
end function

Shell.exists = function(path)
	"Return whether path refers to an existing file or directory."
	return file.info(path) isa map
end function

Shell.children = function(dir)
	"Return the names of the entries in the given directory, or null."
	names = file.children(dir)
	if names isa list then return names
	return null
end function

// Variables and expansion.

// Special variables are computed each time they're expanded, and can't
// be set.  Each is a function(shell) that returns the value (a string),
// or an ExpandError to stop the command.
specialVars = {}
specialVars["?"] = function(shell)
	return str(shell.lastStatus)
end function
// $findFile pops up Mini Micro's file dialog, and expands to the absolute
// path of the selected file, e.g. view $findFile.  Cancel skips the command.
specialVars.findFile = function(shell)
	if not globals.hasIndex("findFile") then return ExpandError.Make("$findFile: requires Mini Micro")
	path = globals.findFile
	if not path then return ExpandError.Make("$findFile: cancelled")
	return path
end function

Shell.getVar = function(name)
	"Return the value of the given variable (a string if it's a scalar), or an ExpandError."
	if specialVars.hasIndex(name) then
		f = @specialVars[name]
		return f(self)
	end if
	if not self.vars.hasIndex(name) then return ""
	value = self.vars[name]
	if value isa list or value isa map then return value
	return str(value)
end function

// Expand a lexer Word into a list of argument strings, or return an
// ExpandError.  This handles text, variables, tilde, and globbing; command
// substitution is not yet supported.  (Unlike Bash, there is no word
// splitting.)  Only unquoted, unescaped wildcards in the source are
// eligible for globbing; wildcard characters from variables are literal.
Shell.expandWord = function(word)
	"Expand a Word into a list of argument strings, or return an ExpandError."
	s = ""
	eligible = {}	// positions in s of potential wildcard characters
	for p in word.parts
		if p isa mash_lexer.Var then
			value = self.getVar(p.text)
			if value isa ExpandError then return value
			if not value isa string then
				return ExpandError.Make("$" + p.text + ": cannot expand a list or map")
			end if
			s += value
		else if p isa mash_lexer.Tilde then
			s += self.getVar("HOME")
		else if p isa mash_lexer.Substitution then
			return ExpandError.Make("command substitution $(...) is not yet supported")
		else
			if p.quote == mash_lexer.Quote.BARE then
				for i in range(0, p.text.len - 1, 1)
					if "*?[]".indexOf(p.text[i]) != null then eligible[s.len + i] = true
				end for
			end if
			s += p.text
		end if
	end for
	if not eligible then return [s]
	return self.glob(s, eligible)
end function

// Expand a glob pattern into a sorted list of matching paths, or return an
// ExpandError if nothing matches.  Each component (between slashes) that
// contains wildcards is matched against directory entries, so * and ?
// never match a slash.  Hidden names (starting with ".") match only if
// the component starts with a literal ".".  If the pattern contains no
// actual wildcards (e.g. an unclosed [), it is returned as-is.
Shell.glob = function(pattern, eligible)
	"Return a sorted list of paths matching pattern, or an ExpandError."
	// Split into components, each with its own tokens
	comps = []
	text = ""
	elig = {}
	for i in range(0, pattern.len - 1, 1)
		c = pattern[i]
		if c == "/" then
			comps.push {"text": text, "tokens": compileGlob(text, elig)}
			text = ""
			elig = {}
		else
			if eligible.hasIndex(i) then elig[text.len] = true
			text += c
		end if
	end for
	comps.push {"text": text, "tokens": compileGlob(text, elig)}
	anyWild = false
	for comp in comps
		if isWildPattern(comp.tokens) then anyWild = true
	end for
	if not anyWild then return [pattern]

	// Match one component at a time, starting from the root or current dir
	if comps[0].text == "" then
		paths = ["/"]
		comps = comps[1:]
	else
		paths = [""]
	end if
	sawWild = false
	needCheck = false	// whether results must be checked for existence
	for ci in comps.indexes
		comp = comps[ci]
		newPaths = []
		if not isWildPattern(comp.tokens) then
			// literal component: just append it (checking existence later)
			for p in paths
				if comp.text == "" and sawWild and not self.isDir(p) then continue
				newPaths.push joinPath(p, comp.text)
			end for
			if sawWild and comp.text != "" then needCheck = true
		else
			sawWild = true
			needCheck = false
			isLast = (ci == comps.len - 1)
			hiddenOK = (comp.text[0] == ".")
			for p in paths
				dir = p
				if dir == "" then dir = "."
				names = self.children(dir)
				if names == null then continue
				for name in names
					if not name or (name[0] == "." and not hiddenOK) then continue
					if not globMatch(name, comp.tokens) then continue
					path = joinPath(p, name)
					if not isLast and not self.isDir(path) then continue
					newPaths.push path
				end for
			end for
		end if
		paths = newPaths
		if not paths then break
	end for
	if needCheck then
		found = []
		for p in paths
			if self.exists(p) then found.push p
		end for
		paths = found
	end if
	if not paths then return ExpandError.Make("no matches found: " + pattern)
	paths.sort
	return paths
end function

// Command lookup and loading (overridden in unit tests).

Shell.findCommand = function(name)
	"Return the path of the script for the given command, or null if not found."
	if name.indexOf("/") != null then
		path = name
		if path[-3:] != ".ms" then path += ".ms"
		if self.fileExists(path) then return path
		return null
	end if
	for dir in env.mash.paths
		path = file.child(dir, name + ".ms")
		if self.fileExists(path) then return path
	end for
	return null
end function

importModule = function(_modName)
	"Import the module with the given name, and return it."
	import _modName
	return locals[_modName]
end function

Shell.loadCommand = function(path)
	"Import the command script at the given path, and return its module map."
	dir = file.parent(path)
	modName = path.split("/")[-1]
	if modName[-3:] == ".ms" then modName = modName[:-3]
	oldPaths = null
	if env.hasIndex("importPaths") then oldPaths = env.importPaths
	if oldPaths == null then env.importPaths = [dir] else env.importPaths = [dir] + oldPaths
	module = importModule(modName)
	if oldPaths == null then env.remove "importPaths" else env.importPaths = oldPaths
	return module
end function

// Execution.

Shell.execute = function(node, io)
	"Execute an AST node with the given IO, and return its exit status."
	if node isa mash_parser.Sequence then
		status = 0
		for item in node.items
			status = self.execute(item, io)
			if self.done then break
		end for
		return status
	else if node isa mash_parser.Conditional then
		status = self.execute(node.first, io)
		for step in node.rest
			if self.done then break
			// && runs the next node on success; || runs it on failure.
			// Skipped nodes are not expanded, and don't change the status.
			if (step.op == "&&") == (status == 0) then status = self.execute(step.node, io)
		end for
		return status
	else if node isa mash_parser.Pipeline then
		return self.executePipeline(node, io)
	else if node isa mash_parser.Command then
		return self.runCommand(node, io)
	end if
	io.stderr.write "mash: internal error: unknown node type"
	return 1
end function

// Run the commands of a pipeline in order, each one's output becoming
// the next one's input.  The status is that of the last command.
Shell.executePipeline = function(node, io)
	"Execute a Pipeline node, returning the status of its last command."
	data = io.stdin
	lastIdx = node.commands.len - 1
	for i in range(0, lastIdx)
		if i == lastIdx then out = io.stdout else out = BufferOut.Make
		status = self.runCommand(node.commands[i], IO.Make(data, out, io.stderr))
		if i < lastIdx then
			out.close
			data = out.lines
		end if
	end for
	return status
end function

Shell.fail = function(io, message, status=1)
	"Report an error on stderr, and return the given status."
	io.stderr.write "mash: " + message
	return status
end function

Shell.runCommand = function(cmd, io)
	"Execute a Command node, set $?, and return its exit status."
	status = self.runCommandInner(cmd, io)
	self.lastStatus = status
	return status
end function

// Expand the command's words, apply its redirections in source order,
// and invoke it.  Any redirection failure skips the invocation.
Shell.runCommandInner = function(cmd, io)
	"Expand, redirect, and invoke a Command node, returning its exit status."
	words = applyAliases(cmd.words)
	if words isa string then return self.fail(io, words)
	args = []
	for w in words
		r = self.expandWord(w)
		if r isa ExpandError then return self.fail(io, r.message)
		args += r
	end for
	stdin = io.stdin
	stdout = io.stdout
	opened = []	// FileOuts to close when done
	for rd in cmd.redirects
		r = self.expandWord(rd.target)
		if r isa ExpandError then return self.fail(io, r.message)
		if r.len != 1 then return self.fail(io, rd.target.toSource + ": ambiguous redirect")
		path = r[0]
		if rd.op == "<" then
			stdin = self.readLines(path)
			if stdin == null then return self.fail(io, path + ": No such file")
		else
			// create (and for >, truncate) the file now, to report errors early
			if rd.op == ">" then err = self.writeLines(path, []) else err = self.appendLines(path, [])
			if err then return self.fail(io, path + ": " + err)
			stdout = FileOut.Make(self, path)
			opened.push stdout
		end if
	end for
	if args then
		status = self.invoke(args[0], args[1:], IO.Make(stdin, stdout, io.stderr))
	else
		status = 0	// redirection-only command
	end if
	for f in opened
		err = f.close
		if err then status = self.fail(io, f.path + ": " + err)
	end for
	return status
end function

Shell.invoke = function(name, args, io)
	"Invoke the named built-in or external command, returning its exit status."
	ctx = Context.Make(self, name, args, io)
	if builtins.hasIndex(name) then
		f = @builtins[name]
		status = f(self, args, ctx)
	else
		path = self.findCommand(name)
		if path == null then return self.fail(io, name + ": command not found", 127)
		module = self.loadCommand(path)
		if not module isa map or not module.hasIndex("main") then
			return self.fail(io, name + ": no main function in " + path, 126)
		end if
		module.print = @ctx.print
		module.printErr = @ctx.printErr
		module.parseOptions = @ctx.parseOptions
		status = module.main(args, ctx)
	end if
	if status == null then status = 0
	return status
end function

// Interactive loop.

Shell.prompt = function
	"Return the prompt to show for a new command."
	return self.curDir + "$ "
end function

// Read commands and execute them until exit.  Incomplete input (e.g. an
// open quote, or a trailing |) continues on additional lines; no part of
// the input is executed unless all of it parses.
Shell.repl = function
	"Run the interactive read-execute loop until the exit command."
	io = IO.Make(null, new TerminalOut, new TerminalErr)
	while not self.done
		tc = text.color
		text.color = env.mash.promptColor
		print self.prompt, ""
		text.color = env.mash.commandColor
		src = input
		text.color = tc
		result = mash_parser.parse(src)
		while result.status == mash_parser.ParseResult.INCOMPLETE
			src += LF + input("> ")
			result = mash_parser.parse(src)
		end while
		if result.status != mash_parser.ParseResult.COMPLETE then
			io.stderr.write result.diagnostic(src)
			self.lastStatus = 2
			continue
		end if
		if result.ast then self.execute result.ast, io
	end while
end function

//----------------------------------------------------------------------
// Unit tests (run via: import "mash"; mash.runUnitTests).
// These use fake commands and an in-memory file system.
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: mash"

	// Nested functions below can see our locals, but not module-level
	// names (when this module is imported), so copy the ones they need.
	mash_parser = outer.mash_parser
	BufferOut = outer.BufferOut
	IO = outer.IO
	TerminalOut = outer.TerminalOut
	compileGlob = @outer.compileGlob
	parseOptionsCore = @outer.parseOptionsCore
	ExpandError = outer.ExpandError
	LF = outer.LF

	errorCount = 0
	assertEqual = function(actual, expected, note="")
		"Report a test failure if actual does not equal expected."
		if actual != expected then
			if note then note = " (" + note + ")"
			print "Unit test failure" + note + ": expected " + expected + ", got " + actual
			outer.errorCount = errorCount + 1
		end if
	end function

	// Output streams
	b = BufferOut.Make
	b.write "a"
	b.write "b", ""
	b.write "c"
	b.write "x" + CR + LF + "y" + CR + "z", ""
	b.write 42
	b.write
	b.write "end", ""
	b.close
	assertEqual b.lines, ["a", "bc", "x", "y", "z42", "", "end"]

	// Fake commands, keyed by name.  Each is a module-like map with a main
	// function; they use ctx.print and ctx.printErr for output.
	commands = {}
	invoked = []	// names of fake commands invoked, in order
	addCommand = function(name, mainFunc)
		m = {}
		m.main = @mainFunc
		commands[name] = m
	end function
	f = function(args, ctx)
		invoked.push "echo"
		ctx.print args.join(" ")
	end function
	addCommand "echo", @f
	f = function(args, ctx)
		// print each argument on its own line
		invoked.push "args"
		for a in args
			ctx.print a
		end for
	end function
	addCommand "args", @f
	f = function(args, ctx)
		invoked.push "cat"
		if ctx.stdin == null then return 0
		for line in ctx.stdin
			ctx.print line
		end for
	end function
	addCommand "cat", @f
	f = function(args, ctx)
		invoked.push "sort"
		lines = ctx.stdin[:]
		lines.sort
		for line in lines
			ctx.print line
		end for
	end function
	addCommand "sort", @f
	f = function(args, ctx)
		invoked.push "status"
		return val(args[0])
	end function
	addCommand "status", @f
	f = function(args, ctx); invoked.push "true"; return 0; end function
	addCommand "true", @f
	f = function(args, ctx); invoked.push "false"; return 1; end function
	addCommand "false", @f
	f = function(args, ctx)
		invoked.push "partial"
		ctx.print "a", ""
		ctx.print "b"
		ctx.print "c" + LF + "d"
	end function
	addCommand "partial", @f
	f = function(args, ctx)
		invoked.push "err"
		ctx.printErr "oops"
		return 2
	end function
	addCommand "err", @f
	f = function(args, ctx)
		// uses the print function injected into its module
		invoked.push "modprint"
		self.print "via module"
		self.printErr "error via module"
	end function
	addCommand "modprint", @f
	f = function(args, ctx)
		invoked.push "tty"
		return ctx.stdoutIsTerminal
	end function
	addCommand "tty", @f
	f = function(args, ctx)
		// uses the parseOptions function injected into its module
		invoked.push "opts"
		opts = self.parseOptions(args, "ab:", "opts [-a] [-b val] arg ...")
		if opts == null then return 2
		ctx.print [opts.a, opts.b, opts.args]
	end function
	addCommand "opts", @f
	commands.nomain = {}

	// A Shell with fake commands and an in-memory file system
	TestShell = new Shell
	TestShell.findCommand = function(name)
		if commands.hasIndex(name) then return "/fake/" + name + ".ms"
		return null
	end function
	TestShell.loadCommand = function(path)
		return commands[path[6:-3]]
	end function
	TestShell.readLines = function(path)
		if self.files.hasIndex(path) then return self.files[path][:]
		return null
	end function
	TestShell.writeLines = function(path, lines)
		if path.indexOf("/bad/") == 0 then return "cannot open file"
		self.files[path] = lines[:]
	end function
	TestShell.appendLines = function(path, lines)
		if path.indexOf("/bad/") == 0 then return "cannot open file"
		if not self.files.hasIndex(path) then self.files[path] = []
		self.files[path] = self.files[path] + lines
	end function
	TestShell.isDir = function(path)
		return self.dirs.hasIndex(path)
	end function
	TestShell.children = function(dir)
		if self.dirs.hasIndex(dir) then return self.dirs[dir][:]
		return null
	end function
	TestShell.exists = function(path)
		if self.dirs.hasIndex(path) or self.files.hasIndex(path) then return true
		parts = path.split("/")
		parent = parts[:-1].join("/")
		if parent == "" and path[0] == "/" then parent = "/"
		if parent == "" then parent = "."
		return self.dirs.hasIndex(parent) and self.dirs[parent].indexOf(parts[-1]) != null
	end function
	TestShell.setDir = function(path)
		self.cwd = path
	end function
	TestShell.curDir = function
		return self.cwd
	end function

	sh = null
	savedAliases = env.mash.aliases	// (restored at the end)
	reset = function
		outer.sh = TestShell.Make
		env.mash.aliases = {}
		sh.files = {}
		sh.dirs = {}	// directory path -> list of entry names
		sh.dirs["/"] = ["usr", "sys"]
		sh.dirs["/usr"] = ["u.ms", ".hid.ms"]
		sh.dirs["/sys"] = []
		sh.dirs["."] = ["a.ms", "b.ms", "c.txt", "Ab.ms", "sub", "data", ".hidden", "x[1].txt"]
		sh.dirs["sub"] = ["one.ms", "two.txt", ".h.ms"]
		sh.dirs["data"] = ["z.ms"]
		sh.cwd = "/"
		while invoked; invoked.pop; end while	// (clear in place)
	end function
	run = function(src)
		"Parse and execute src; return a map with status, out, and err."
		r = mash_parser.parse(src)
		if r.status != "complete" then return {"status": "parse " + r.status}
		out = BufferOut.Make
		err = BufferOut.Make
		status = 0
		if r.ast then status = sh.execute(r.ast, IO.Make(null, out, err))
		out.close
		err.close
		return {"status": status, "out": out.lines, "err": err.lines}
	end function
	argsOf = function(src)
		"Return the arguments a command receives, i.e. the output of `args ...`."
		return run("args " + src).out
	end function

	// Word expansion (cf. the table in docs/mash-design.md, section 11)
	reset
	assertEqual argsOf(""""""), [""]
	assertEqual argsOf("a""""b"), ["ab"]
	assertEqual argsOf("""a'b"" 'a""b'"), ["a'b", "a""b"]
	assertEqual argsOf("a\ b"), ["a b"]
	assertEqual argsOf("a\;b"), ["a;b"]
	assertEqual argsOf("""#"" # comment"), ["#"]
	assertEqual argsOf("foo#bar"), ["foo#bar"]
	assertEqual argsOf("""$undefined"" $undefined"), ["", ""]
	sh.vars.files = "a.txt b.txt"
	sh.vars.operator = ";"
	sh.vars.n = 42
	assertEqual argsOf("$files ""$files"" $operator"), ["a.txt b.txt", "a.txt b.txt", ";"]
	assertEqual argsOf("pre${n}post ""[$n]"" '$n' \$n"), ["pre42post", "[42]", "$n", "$n"]
	assertEqual argsOf("~ ~/x ""~"" a~"), ["/usr", "/usr/x", "~", "a~"]
	sh.vars.HOME = "/home"
	assertEqual argsOf("~/x"), ["/home/x"]
	sh.vars.lst = [1, 2]
	invokedCount = invoked.len
	r = run("args $lst")
	assertEqual r.status, 1
	assertEqual r.err, ["mash: $lst: cannot expand a list or map"]
	assertEqual invoked.len, invokedCount
	r = run("args $(ls)")
	assertEqual r.status, 1
	assertEqual r.err, ["mash: command substitution $(...) is not yet supported"]

	// Glob matching
	toks = compileGlob("a*b?[x-z][!0-9]", {1:1, 3:1, 4:1, 8:1, 9:1, 14:1})
	assertEqual toks.len, 6
	assertEqual globMatch("aQQb1y-", toks), true
	assertEqual globMatch("ab1y-", toks), true
	assertEqual globMatch("ab1y5", toks), false
	assertEqual globMatch("ab1w-", toks), false
	assertEqual globMatch("abb1z-", toks), true
	all = function(text)
		"Compile text with every character eligible to be a wildcard."
		elig = {}
		for i in range(0, text.len - 1, 1)
			elig[i] = true
		end for
		return compileGlob(text, elig)
	end function
	assertEqual globMatch("anything", all("*")), true
	assertEqual globMatch("", all("*")), true
	assertEqual globMatch("abc", all("a**c")), true
	assertEqual globMatch("abcbd", all("*b*d")), true
	assertEqual globMatch("abcbe", all("*b*d")), false
	assertEqual globMatch("x]", all("x[]]")), true
	assertEqual globMatch("x-", all("x[a-]")), true
	assertEqual globMatch("x[", all("x[")), true	// unclosed [ is literal
	assertEqual isWildPattern(all("x[")), false
	assertEqual globMatch("a*", compileGlob("a*", {})), true	// not eligible
	assertEqual globMatch("ab", compileGlob("a*", {})), false

	// Globbing (sorted results; quoted, escaped, or variable wildcards are literal)
	reset
	assertEqual argsOf("*.ms"), ["Ab.ms", "a.ms", "b.ms"]
	assertEqual argsOf("""*.ms"" '*.ms' \*.ms *"".ms"""), ["*.ms", "*.ms", "*.ms", "Ab.ms", "a.ms", "b.ms"]
	assertEqual argsOf("?.ms [ab].ms"), ["a.ms", "b.ms", "a.ms", "b.ms"]
	assertEqual argsOf("[!a].ms"), ["b.ms"]
	assertEqual argsOf("[a-c].*"), ["a.ms", "b.ms", "c.txt"]
	assertEqual argsOf("*"), ["Ab.ms", "a.ms", "b.ms", "c.txt", "data", "sub", "x[1].txt"]
	assertEqual argsOf(".h*"), [".hidden"]
	assertEqual argsOf("sub/*.ms */*.ms"), ["sub/one.ms", "data/z.ms", "sub/one.ms"]
	assertEqual argsOf("sub/.*"), ["sub/.h.ms"]
	assertEqual argsOf("*/"), ["data/", "sub/"]
	assertEqual argsOf("*/one.ms"), ["sub/one.ms"]
	assertEqual argsOf("/*"), ["/sys", "/usr"]
	assertEqual argsOf("/usr/*"), ["/usr/u.ms"]
	assertEqual argsOf("/*/*.ms"), ["/usr/u.ms"]
	assertEqual argsOf("~/*"), ["/usr/u.ms"]
	assertEqual argsOf("x\[1].txt ""x[1].txt"" x[ a]"), ["x[1].txt", "x[1].txt", "x[", "a]"]
	sh.vars.pat = "*.ms"
	assertEqual argsOf("$pat ""$pat"""), ["*.ms", "*.ms"]
	assertEqual argsOf("${pat}x a*"), ["*.msx", "a.ms"]
	r = run("args nomatch*")
	assertEqual [r.status, r.out, r.err], [1, [], ["mash: no matches found: nomatch*"]]
	r = run("args x[1].txt")	// the [1] is a class, matching only x1.txt
	assertEqual [r.status, r.err], [1, ["mash: no matches found: x[1].txt"]]
	assertEqual run("args */nope.ms").err, ["mash: no matches found: */nope.ms"]
	assertEqual run("args nodir/*").err, ["mash: no matches found: nodir/*"]
	assertEqual run("false && args nomatch*").err, []
	run "echo hi >c*"
	assertEqual sh.files["c.txt"], ["hi"]
	assertEqual run("echo hi >*.ms").err, ["mash: *.ms: ambiguous redirect"]

	// Exit status and $?
	reset
	assertEqual run("true").status, 0
	assertEqual run("false").status, 1
	assertEqual run("status 7").status, 7
	assertEqual sh.lastStatus, 7
	assertEqual run("false; args $?").out, ["1"]
	assertEqual run("true; args $?").out, ["0"]
	assertEqual run("status 3" + LF + "echo $?").out, ["3"]

	// Conditionals: short-circuiting, with no expansion of skipped commands
	reset
	assertEqual run("true && echo yes || echo no").out, ["yes"]
	assertEqual run("false && echo yes || echo no").out, ["no"]
	r = run("false && echo $(boom) $lst")
	assertEqual [r.status, r.out, r.err], [1, [], []]
	reset
	assertEqual run("false || false && echo x").status, 1
	assertEqual invoked, ["false", "false"]
	reset
	r = run("true || echo skipped && echo z")
	assertEqual [r.status, r.out], [0, ["z"]]
	assertEqual invoked, ["true", "echo"]
	run "status 5 && true"
	assertEqual sh.lastStatus, 5

	// Sequences
	reset
	assertEqual run("echo a; echo b" + LF + "echo c").out, ["a", "b", "c"]
	assertEqual run("false; true").status, 0

	// Pipelines
	reset
	sh.files["in.txt"] = ["b", "c", "a"]
	assertEqual run("args c a b | sort").out, ["a", "b", "c"]
	assertEqual run("args x y | cat | cat").out, ["x", "y"]
	assertEqual run("echo x | status 4").status, 4
	assertEqual run("status 4 | echo x").status, 0
	assertEqual run("partial | sort").out, ["ab", "c", "d"]

	// Redirection
	reset
	r = run("echo hello>out.txt")
	assertEqual [r.status, r.out], [0, []]
	assertEqual sh.files["out.txt"], ["hello"]
	run "echo one >a.txt >b.txt"
	assertEqual sh.files["a.txt"], []
	assertEqual sh.files["b.txt"], ["one"]
	run "echo x >>log; echo y >>log"
	assertEqual sh.files["log"], ["x", "y"]
	run "echo new >log"
	assertEqual sh.files["log"], ["new"]
	sh.files["in.txt"] = ["b", "a"]
	run "cat <in.txt | sort >out.txt"
	assertEqual sh.files["out.txt"], ["a", "b"]
	assertEqual run("<in.txt cat").out, ["b", "a"]
	r = run(">empty.txt")
	assertEqual [r.status, sh.files["empty.txt"]], [0, []]
	r = run("echo x >f.txt | cat")	// explicit redirection overrides the pipe
	assertEqual [r.out, sh.files["f.txt"]], [[], ["x"]]
	sh.vars.dest = "my file.txt"
	run "echo spaces >$dest"
	assertEqual sh.files["my file.txt"], ["spaces"]
	reset
	r = run("cat <missing.txt")
	assertEqual [r.status, r.out, r.err], [1, [], ["mash: missing.txt: No such file"]]
	assertEqual invoked, []
	r = run("echo hi >/bad/x.txt")
	assertEqual [r.status, r.err], [1, ["mash: /bad/x.txt: cannot open file"]]
	assertEqual invoked, []
	sh.vars.lst = [1, 2]
	r = run("echo hi >$lst")
	assertEqual [r.status, r.err], [1, ["mash: $lst: cannot expand a list or map"]]

	// Output and errors from commands
	reset
	assertEqual run("partial").out, ["ab", "c", "d"]
	r = run("err")
	assertEqual [r.status, r.out, r.err], [2, [], ["oops"]]
	r = run("err >out.txt")
	assertEqual [r.out, r.err, sh.files["out.txt"]], [[], ["oops"], []]
	r = run("modprint")
	assertEqual [r.out, r.err], [["via module"], ["error via module"]]
	r = run("nope a b")
	assertEqual [r.status, r.err], [127, ["mash: nope: command not found"]]
	assertEqual run("tty").status, false
	termRun = function(src)
		"Execute src with stdout to a TerminalOut, returning the status."
		return sh.execute(mash_parser.parse(src).ast, IO.Make(null, new TerminalOut, BufferOut.Make))
	end function
	assertEqual termRun("tty"), true
	assertEqual termRun("tty | tty"), true
	assertEqual termRun("tty >out.txt"), false
	assertEqual termRun("tty | cat; tty >out.txt | tty"), true
	r = run("nomain")
	assertEqual [r.status, r.err], [126, ["mash: nomain: no main function in /fake/nomain.ms"]]

	// Option parsing
	p = function(args, spec)
		"Return the parsed options as [flags/values sorted by key..., operands], or the error."
		r = parseOptionsCore(args, spec)
		if r isa string then return r
		keys = r.indexes
		keys.sort
		result = []
		for k in keys
			if k == "args" then continue
			if r[k] == null then result.push k + "=null" else result.push k + "=" + r[k]
		end for
		result.push r.args
		return result
	end function
	assertEqual p([], ""), [[]]
	assertEqual p(["x", "y"], ""), [["x", "y"]]
	assertEqual p([], "rfn:"), ["f=0", "n=null", "r=0", []]
	assertEqual p(["-r", "-f", "-n", "5", "x"], "rfn:"), ["f=1", "n=5", "r=1", ["x"]]
	assertEqual p(["-rf", "-n5", "x"], "rfn:"), ["f=1", "n=5", "r=1", ["x"]]
	assertEqual p(["x", "-rfn", "5"], "rfn:"), ["f=1", "n=5", "r=1", ["x"]]
	assertEqual p(["-n", "-r", "-n", "7"], "rn:"), ["n=7", "r=0", []]	// -r is n's value; last wins
	assertEqual p(["-n", ""], "n:"), ["n=", []]
	assertEqual p(["-", "a", "--", "-r", "--"], "r"), ["r=0", ["-", "a", "-r", "--"]]
	assertEqual p(["-r", "a", "-f"], "rf"), ["f=1", "r=1", ["a"]]
	assertEqual p(["-r", "a", "-f"], "+rf"), ["f=0", "r=1", ["a", "-f"]]
	assertEqual p(["--", "-f"], "+rf"), ["f=0", "r=0", ["-f"]]
	assertEqual p(["-1l"], "l1"), ["1=1", "l=1", []]
	assertEqual p(["-vv", "x", "-rv"], "rv"), ["r=1", "v=3", ["x"]]
	assertEqual p(["-rx"], "rf"), "invalid option -- 'x'"
	assertEqual p(["-r", "-n"], "rn:"), "option requires an argument -- 'n'"
	assertEqual p(["--help"], "r"), "unrecognized option '--help'"
	assertEqual p(["-:"], "n:"), "invalid option -- ':'"
	reset
	assertEqual run("opts x -ab 5 y").out, ["[1, ""5"", [""x"", ""y""]]"]
	assertEqual run("opts -aa").out, ["[2, null, []]"]
	r = run("opts -c")
	assertEqual [r.status, r.out], [2, []]
	assertEqual r.err, ["opts: invalid option -- 'c'", "usage: opts [-a] [-b val] arg ..."]

	// Built-ins
	reset
	assertEqual run("set x 5; args $x").out, ["5"]
	assertEqual run("set greeting hello world; args ""$greeting!""").out, ["hello world!"]
	assertEqual run("set empty; args $empty").out, [""]
	assertEqual run("unset x greeting; args $x$greeting").out, [""]
	r = run("set 1bad v")
	assertEqual [r.status, r.err], [1, ["set: invalid variable name: 1bad"]]
	r = run("set findFile x")
	assertEqual [r.status, r.err], [1, ["set: findFile: read-only variable"]]
	specialVars.testPick = function(shell); return "picked " + shell.lastStatus; end function
	specialVars.testFail = function(shell); return ExpandError.Make("$testFail: cancelled"); end function
	assertEqual run("false; args ""<$testPick>""").out, ["<picked 1>"]
	r = run("args a $testFail; echo next")
	assertEqual [r.status, r.out, r.err], [0, ["next"], ["mash: $testFail: cancelled"]]
	specialVars.remove "testPick"
	specialVars.remove "testFail"
	if not globals.hasIndex("findFile") then
		r = run("args $findFile")
		assertEqual [r.status, r.err], [1, ["mash: $findFile: requires Mini Micro"]]
	end if
	sh.vars = {"b": 2, "a": "one"}
	assertEqual run("set").out, ["a=one", "b=2"]
	assertEqual run("set >vars.txt").out, []
	assertEqual sh.files["vars.txt"], ["a=one", "b=2"]
	sh.vars.HOME = "/usr"
	r = run("cd /sys")
	assertEqual [r.status, sh.cwd], [0, "/sys"]
	run "cd"
	assertEqual sh.cwd, "/usr"
	r = run("cd /nonexistent")
	assertEqual [r.status, r.err, sh.cwd], [1, ["cd: /nonexistent: No such directory"], "/usr"]
	assertEqual run("cd a b").status, 1
	run "cd /sys"
	assertEqual run("pwd").out, ["/sys"]
	r = run("cd -")
	assertEqual [r.status, r.out, sh.cwd, sh.vars.OLDPWD], [0, ["/usr"], "/usr", "/sys"]
	run "cd -"
	assertEqual sh.cwd, "/sys"
	run "cd /nonexistent"	// a failed cd doesn't change $OLDPWD
	assertEqual sh.vars.OLDPWD, "/usr"
	reset
	r = run("cd -")
	assertEqual [r.status, r.out, r.err, sh.cwd], [1, [], ["cd: OLDPWD not set"], "/"]
	reset
	r = run("echo a; exit 3; echo b")
	assertEqual [r.status, r.out, sh.done, sh.exitStatus], [3, ["a"], true, 3]
	reset
	r = run("false; exit && echo b")
	assertEqual [r.status, r.out, sh.done, sh.exitStatus], [1, [], true, 1]

	// Aliases
	reset
	assertEqual run("alias a1='args one ""two three""'").status, 0
	assertEqual run("a1 four").out, ["one", "two three", "four"]
	assertEqual run("args a1").out, ["a1"]	// only the first word is replaced
	assertEqual run("a1 x | a1 y && a1 z").out, ["one", "two three", "y", "one", "two three", "z"]
	assertEqual run("'a1' x").status, 127	// quoting or escaping bypasses an alias
	assertEqual run("\a1 x").status, 127
	run "alias echo='echo pre'"	// an alias may use a command of the same name
	assertEqual run("echo x").out, ["pre x"]
	run "alias a2='a1 more' a3=a2"	// aliases may refer to other aliases
	assertEqual run("a3 z").out, ["one", "two three", "more", "z"]
	run "alias loop1=loop2 loop2=loop1"
	assertEqual run("loop1").err, ["mash: loop1: command not found"]
	run "alias ms='args *.ms' show='args $v'"	// value words expand when run
	assertEqual run("ms").out, ["Ab.ms", "a.ms", "b.ms"]
	assertEqual run("set v 1; show; set v 2; show").out, ["1", "2"]
	r = run("alias dir")
	assertEqual [r.status, r.err], [1, ["alias: dir: not found"]]
	r = run("alias bad='ls | cat' ok=ls")
	assertEqual [r.status, r.err], [1, ["alias: bad: alias value must be a simple command (no operators)"]]
	assertEqual env.mash.aliases.ok, "ls"	// stored as a plain string
	assertEqual run("alias empty=").err, ["alias: empty: alias value is empty"]
	assertEqual run("alias a/b=ls").err, ["alias: invalid alias name: a/b"]
	assertEqual run("alias =ls").err, ["alias: invalid alias name: "]
	assertEqual run("alias 'unterminated=echo ""x'").status, 1
	env.mash.aliases = {}
	assertEqual run("alias q=""echo it's""").err, ["alias: q: unterminated single quote"]
	run "alias q=""echo \""it's\"""" dir='ls -la'"
	assertEqual run("q").out, ["it's"]
	assertEqual run("alias").out, ["alias dir='ls -la'", "alias q='echo ""it'\''s""'"]
	assertEqual run("alias dir").out, ["alias dir='ls -la'"]
	r = run("unalias dir nope")
	assertEqual [r.status, r.err, env.mash.aliases.indexes], [1, ["unalias: nope: not found"], ["q"]]
	env.mash.aliases.bad = "args | args"	// invalid values set directly
	env.mash.aliases.num = 42
	r = run("bad x")
	assertEqual [r.status, r.err], [1, ["mash: alias bad: alias value must be a simple command (no operators)"]]
	assertEqual run("num").err, ["mash: alias num: alias value must be a string"]

	// which
	reset
	run "alias dir='ls -la'"
	r = run("which dir cd echo nope")
	assertEqual r.out, ["dir: aliased to 'ls -la'", "cd: mash built-in", "/fake/echo.ms"]
	assertEqual [r.status, r.err], [1, ["which: nope: not found"]]
	assertEqual run("which which").out, ["which: mash built-in"]

	env.mash.aliases = savedAliases

	if errorCount == 0 then
		print "All tests passed."
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then
	shell = Shell.Make
	shell.repl
end if
