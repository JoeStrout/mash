// Find files: walk directory trees, printing the paths that match an
// expression.
// Usage: `find [path ...] [expression]`
// With no paths, searches the current directory (".").  The expression
// is made of these primaries:
//   -name pattern    the entry's name matches a glob pattern
//   -iname pattern   like -name, ignoring case
//   -path pattern    the whole path (as printed) matches a glob pattern
//   -ipath pattern   like -path, ignoring case
//   -type t          entry type: f (file) or d (directory)
//   -empty           an empty file, or a directory with nothing in it
//   -maxdepth n      descend at most n levels below the starting paths
//   -mindepth n      skip entries less than n levels below them
//   -print           print the path (and be true)
//   -prune           don't descend into this directory (and be true)
// combined with these operators, from highest precedence to lowest:
//   ( expr )         grouping (quote or escape the parentheses)
//   ! expr, -not expr     negation
//   expr expr, expr -a expr, expr -and expr     both
//   expr -o expr, expr -or expr                 either
// If the expression has no -print, each entry for which the whole
// expression is true is printed.  -maxdepth and -mindepth apply wherever
// they appear.  Glob patterns use *, ?, and [...] as in mash, except that
// * and ? also match "/" and a leading ".", and \ escapes a character.
// Quote patterns, so mash doesn't expand them first.  For example:
//   `find /usr -name '*.ms'`
//   `find . -name .git -prune -o -type f -print`
// Entries in each directory are visited in sorted order, each directory
// before its contents.  Exit status is 0, or 1 if any path could not be
// read, or 2 for a bad expression.

USAGE = "find [path ...] [expression]"

import ".fileUtil"; for kv in locals[".fileUtil"]; locals[kv.key] = @kv.value; end for

//----------------------------------------------------------------------
// Glob patterns.  A pattern compiles to a list of tokens: maps whose kind
// is "lit" (a literal character ch), "?" (any one character), "*" (any run
// of characters), or "[]" (a character class: ranges of [low, high]
// character codes, optionally negated).

compileGlob = function(text)
	"Compile a glob pattern into a list of tokens."
	tokens = []
	i = 0
	while i < text.len
		c = text[i]
		if c == "\" and i + 1 < text.len then
			i += 1
			tokens.push {"kind": "lit", "ch": text[i]}
		else if c == "*" then
			if not tokens or tokens[-1].kind != "*" then tokens.push {"kind": "*"}
		else if c == "?" then
			tokens.push {"kind": "?"}
		else if c == "[" and text.indexOf("]", i + 1) != null then
			k = i + 1
			negate = k < text.len and (text[k] == "!" or text[k] == "^")
			if negate then k += 1
			close = text.indexOf("]", k - 1)	// (indexOf searches after the index given)
			if close == k then close = text.indexOf("]", k)	// a ] first is a member
			if close == null then
				tokens.push {"kind": "lit", "ch": c}
			else
				members = text[k:close]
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
				tokens.push {"kind": "[]", "negate": negate, "ranges": ranges}
				i = close
			end if
		else
			tokens.push {"kind": "lit", "ch": c}
		end if
		i += 1
	end while
	return tokens
end function

tokenMatches = function(tok, c)
	"Return whether a single-character token (not *) matches character c."
	if tok.kind == "lit" then return c == tok.ch
	if tok.kind == "?" then return true
	code = c.code
	for r in tok.ranges
		if code >= r[0] and code <= r[1] then return not tok.negate
	end for
	return tok.negate
end function

globMatch = function(s, tokens)
	"Return whether all of string s matches the given glob tokens."
	n = 0			// position in s
	t = 0			// position in tokens
	starT = -1		// token index of the most recent *, if any
	starN = 0		// position in s where that * resumes matching
	while n < s.len
		if t < tokens.len and tokens[t].kind == "*" then
			starT = t
			starN = n
			t += 1
		else if t < tokens.len and tokenMatches(tokens[t], s[n]) then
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

//----------------------------------------------------------------------
// Expressions.  Parsing the arguments gives a Query, with a tree of
// nodes: maps whose kind is "and", "or", or "not" (with operands in
// args), or a primary (such as "name" or "type", with its value).

Query = {}
Query.paths = null		// list of starting paths
Query.root = null		// root node of the expression, or null (always true)
Query.minDepth = 0
Query.maxDepth = 1e9
Query.prints = false	// whether the expression has its own -print
Query.error = null		// error message, if the arguments are bad

isExprStart = function(arg)
	"Return whether arg begins the expression (rather than being a path)."
	return arg == "!" or arg == "(" or (arg.len > 1 and arg[0] == "-")
end function

// Parse the arguments into a Query; check its error before using it.
Query.Make = function(args)
	"Parse command arguments into a new Query."
	q = new Query
	i = 0
	while i < args.len and not isExprStart(args[i])
		i += 1
	end while
	q.paths = args[:i]
	if not q.paths then q.paths = ["."]
	q.args = args[i:]
	q.pos = 0
	if q.args then
		q.root = q.parseOr
		if q.error == null and q.pos < q.args.len then
			q.error = "unexpected " + q.args[q.pos]
		end if
	end if
	return q
end function

Query.peek = function
	"Return the next argument, or null at the end."
	if self.pos < self.args.len then return self.args[self.pos]
	return null
end function

Query.next = function
	"Return the next argument and advance past it (null at the end)."
	arg = self.peek
	if arg != null then self.pos += 1
	return arg
end function

Query.parseOr = function
	"Parse: and-expr [(-o|-or) and-expr ...]"
	node = self.parseAnd
	while self.error == null and (self.peek == "-o" or self.peek == "-or")
		self.next
		node = {"kind": "or", "args": [node, self.parseAnd]}
	end while
	return node
end function

Query.parseAnd = function
	"Parse: unary [[-a|-and] unary ...]"
	node = self.parseUnary
	while self.error == null
		arg = self.peek
		if arg == null or arg == "-o" or arg == "-or" or arg == ")" then break
		if arg == "-a" or arg == "-and" then self.next
		node = {"kind": "and", "args": [node, self.parseUnary]}
	end while
	return node
end function

Query.parseUnary = function
	"Parse: (!|-not) unary, ( expr ), or a primary."
	arg = self.next
	if arg == null then
		self.error = "expression expected at end"
		return null
	end if
	if arg == "!" or arg == "-not" then
		return {"kind": "not", "args": [self.parseUnary]}
	end if
	if arg == "(" then
		node = self.parseOr
		if self.error == null and self.next != ")" then self.error = "missing )"
		return node
	end if
	return self.parsePrimary(arg)
end function

Query.parsePrimary = function(arg)
	"Parse a primary (whose name, arg, has been read), with its value if any."
	if arg == "-print" or arg == "-prune" or arg == "-empty" then
		if arg == "-print" then self.prints = true
		return {"kind": arg[1:]}
	end if
	if ["-name", "-iname", "-path", "-ipath", "-type", "-maxdepth", "-mindepth"].indexOf(arg) == null then
		self.error = "unknown primary or operator: " + arg
		return null
	end if
	value = self.next
	if value == null then
		self.error = arg + ": requires a value"
		return null
	end if
	if arg == "-type" then
		if value != "f" and value != "d" then self.error = "-type: must be f or d: " + value
		return {"kind": "type", "isDir": value == "d"}
	end if
	if arg == "-maxdepth" or arg == "-mindepth" then
		n = val(value)
		if str(n) != value or n < 0 or n != floor(n) then
			self.error = arg + ": not a non-negative integer: " + value
		else if arg == "-maxdepth" then
			self.maxDepth = n
		else
			self.minDepth = n
		end if
		return {"kind": "true"}
	end if
	ignoreCase = arg[1] == "i"
	if ignoreCase then value = value.lower
	node = {"kind": arg[1 + ignoreCase:], "ignoreCase": ignoreCase}
	node.tokens = compileGlob(value)
	return node
end function

// An entry is a map with the path (as printed), name, info (from
// file.info), and depth (0 for a starting path) of one item found.
// Evaluating may set entry.prune; out collects the lines to print.
evaluate = function(node, entry, out)
	"Return whether the given expression node is true for entry."
	kind = node.kind
	if kind == "and" then
		return evaluate(node.args[0], entry, out) and evaluate(node.args[1], entry, out)
	else if kind == "or" then
		return evaluate(node.args[0], entry, out) or evaluate(node.args[1], entry, out)
	else if kind == "not" then
		return not evaluate(node.args[0], entry, out)
	else if kind == "name" or kind == "path" then
		s = entry[kind]
		if node.ignoreCase then s = s.lower
		return globMatch(s, node.tokens)
	else if kind == "type" then
		return entry.info.isDirectory == node.isDir
	else if kind == "empty" then
		if not entry.info.isDirectory then return entry.info.size == 0
		names = file.children(entry.path)
		return names isa list and names.len == 0
	else if kind == "print" then
		out.push entry.path
	else if kind == "prune" then
		entry.prune = true
	end if
	return true		// (print, prune, and true)
end function

Query.check = function(entry, out)
	"Evaluate the expression on entry, adding any output to out."
	if entry.depth < self.minDepth then return
	if self.root == null then
		result = true
	else
		result = evaluate(self.root, entry, out)
	end if
	if result and not self.prints then out.push entry.path
end function

//----------------------------------------------------------------------
// Walking the file tree.

// Visit path and (if a directory) everything in it, printing what the
// query selects; return whether all directories could be read.
Query.walk = function(path, name, info, depth)
	"Visit an entry and the tree below it."
	entry = {"path": path, "name": name, "info": info, "depth": depth}
	if depth <= self.maxDepth then
		out = []
		self.check entry, out
		for line in out
			print line
		end for
	end if
	if not info.isDirectory or depth >= self.maxDepth or entry.hasIndex("prune") then return true
	names = file.children(path)
	if not names isa list then
		printErr "find: " + path + ": cannot read directory"
		return false
	end if
	names.sort
	ok = true
	for childName in names
		childPath = joinPath(path, childName)
		childInfo = file.info(childPath)
		if not childInfo isa map then continue
		if not self.walk(childPath, childName, childInfo, depth + 1) then ok = false
	end for
	return ok
end function

main = function(args, ctx)
	"Print the paths under each starting path that match the expression."
	q = Query.Make(args)
	if q.error then
		printErr "find: " + q.error
		printErr "usage: " + USAGE
		return 2
	end if
	status = 0
	for path in q.paths
		info = file.info(path)
		if not info isa map then
			printErr "find: " + path + ": No such file or directory"
			status = 1
			continue
		end if
		if not q.walk(path, baseName(path), info, 0) then status = 1
	end for
	return status
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: find"

	errorCount = 0
	assertEqual = function(actual, expected, note="")
		"Report a test failure if actual does not equal expected."
		if actual != expected then
			if note then note = " (" + note + ")"
			print "Unit test failure" + note + ": expected " + expected + ", got " + actual
			outer.errorCount = errorCount + 1
		end if
	end function

	// Globs
	g = function(s, pattern)
		return globMatch(s, compileGlob(pattern))
	end function
	assertEqual g("a.ms", "*.ms"), true
	assertEqual g(".hidden.ms", "*.ms"), true
	assertEqual g("a.ms.txt", "*.ms"), false
	assertEqual g("a/b/c.ms", "a/*.ms"), true	// * matches /
	assertEqual g("abc", "a?c"), true
	assertEqual g("ac", "a?c"), false
	assertEqual g("b1", "[a-c][0-9]"), true
	assertEqual g("d1", "[a-c][0-9]"), false
	assertEqual g("d1", "[!a-c]1"), true
	assertEqual g("b1", "[^a-c]1"), false
	assertEqual g("]", "[]]"), true
	assertEqual g("[x", "[x"), true		// unclosed: literal
	assertEqual g("a*", "a\*"), true
	assertEqual g("ab", "a\*"), false
	assertEqual g("", "*"), true
	assertEqual g("aXbXc", "a*b*c"), true

	// Parsing
	q = Query.Make([])
	assertEqual [q.paths, q.root, q.error], [["."], null, null]
	q = Query.Make(["a", "b/c", "-name", "x"])
	assertEqual q.paths, ["a", "b/c"]
	assertEqual q.root.kind, "name"
	q = Query.Make(["-type", "f", "-o", "!", "-name", "x", "-print"])
	assertEqual q.paths, ["."]
	assertEqual q.root.kind, "or"
	assertEqual q.root.args[1].kind, "and"
	assertEqual q.root.args[1].args[0].kind, "not"
	assertEqual q.prints, true
	q = Query.Make(["(", "-type", "f", "-or", "-empty", ")", "-a", "-name", "x"])
	assertEqual q.root.kind, "and"
	assertEqual q.root.args[0].kind, "or"
	q = Query.Make(["-maxdepth", "2", "-mindepth", "1"])
	assertEqual [q.maxDepth, q.minDepth, q.error], [2, 1, null]
	assertEqual Query.Make(["-bogus"]).error, "unknown primary or operator: -bogus"
	assertEqual Query.Make(["-name"]).error, "-name: requires a value"
	assertEqual Query.Make(["-type", "x"]).error, "-type: must be f or d: x"
	assertEqual Query.Make(["-maxdepth", "-1"]).error, "-maxdepth: not a non-negative integer: -1"
	assertEqual Query.Make(["-maxdepth", "x"]).error, "-maxdepth: not a non-negative integer: x"
	assertEqual Query.Make(["(", "-empty"]).error, "missing )"
	assertEqual Query.Make(["-empty", ")"]).error, "unexpected )"
	assertEqual Query.Make(["!"]).error, "expression expected at end"
	assertEqual Query.Make(["-o", "-empty"]).error, "unknown primary or operator: -o"

	// Evaluating
	fileEntry = function(path, size=10, depth=1)
		return {"path": path, "name": baseName(path), "depth": depth,
		  "info": {"isDirectory": false, "size": size}}
	end function
	results = function(args, entries)
		q = Query.Make(args)
		out = []
		for e in entries
			q.check e, out
		end for
		return out
	end function
	entries = [fileEntry("./a.ms"), fileEntry("./B.MS", 0), fileEntry("./sub/c.txt", 5, 2)]
	assertEqual results([], entries), ["./a.ms", "./B.MS", "./sub/c.txt"]
	assertEqual results(["-name", "*.ms"], entries), ["./a.ms"]
	assertEqual results(["-iname", "*.ms"], entries), ["./a.ms", "./B.MS"]
	assertEqual results(["!", "-name", "*.ms"], entries), ["./B.MS", "./sub/c.txt"]
	assertEqual results(["-path", "./s*"], entries), ["./sub/c.txt"]
	assertEqual results(["-ipath", "./b*"], entries), ["./B.MS"]
	assertEqual results(["-type", "f", "-empty"], entries), ["./B.MS"]
	assertEqual results(["-type", "d"], entries), []
	assertEqual results(["-name", "a*", "-o", "-name", "c*"], entries), ["./a.ms", "./sub/c.txt"]
	assertEqual results(["-name", "a*", "-print", "-o", "-print"], entries),
	  ["./a.ms", "./B.MS", "./sub/c.txt"]
	assertEqual results(["-name", "a*", "-print", "-print"], entries), ["./a.ms", "./a.ms"]
	assertEqual results(["-mindepth", "2"], entries), ["./sub/c.txt"]
	e = fileEntry("./x")
	Query.Make(["-name", "x", "-prune"]).check e, []
	assertEqual e.hasIndex("prune"), true
	e = fileEntry("./y")
	Query.Make(["-name", "x", "-prune"]).check e, []
	assertEqual e.hasIndex("prune"), false

	if errorCount == 0 then
		print "All tests passed."
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then runUnitTests
