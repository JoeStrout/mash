// Parser for the Mash shell.
//
// Usage: result = parse(commandString)
//
// The result is a ParseResult whose status is "complete", "incomplete", or
// "invalid".  When complete, result.ast is the root node of the abstract
// syntax tree (or null for empty or comment-only input).  When incomplete,
// more input (e.g. another line) could finish the command; when invalid,
// the input must be corrected.  In either error case, result.message,
// result.startPos, and result.endPos describe the problem.
//
// Grammar:
//   input       ::= newline* [sequence] EOF
//   sequence    ::= conditional (separator conditional)* separator?
//   separator   ::= ";" newline* | newline+
//   conditional ::= pipeline (("&&" | "||") newline* pipeline)*
//   pipeline    ::= command ("|" newline* command)*
//   command     ::= (word | redirect)+
//   redirect    ::= (">" | ">>" | "<") newline* word
//
// (The newline* in redirect is a mash convenience for interactive input.)
//
// Single-child Sequence, Conditional, and Pipeline nodes are omitted, so
// the AST root (or any child) may be any of the node types below.

import "mash_lexer"
Word = mash_lexer.Word
Op = mash_lexer.Op
Newline = mash_lexer.Newline
EOF = mash_lexer.EOF
LexError = mash_lexer.LexError
LF = mash_lexer.LF

//----------------------------------------------------------------------
// AST node class hierarchy.  Every node has a source span
// [startPos, endPos), as zero-based character offsets into the input.
Node = {}
Node.startPos = 0
Node.endPos = 0
Node.str = function; return "Node"; end function

// Sequence: items (conditionals, pipelines, or commands) run in order,
// separated by ; or newlines.
Sequence = new Node
Sequence.items = null
Sequence.Make = function(items)
	noob = new self
	noob.items = items
	noob.startPos = items[0].startPos
	noob.endPos = items[-1].endPos
	return noob
end function
Sequence.str = function
	s = []
	for item in self.items
		s.push item.str
	end for
	return "Seq(" + s.join("; ") + ")"
end function

// Conditional: first, followed by a list of steps, each a map with "op"
// ("&&" or "||") and "node".  Evaluated left to right, so a && b || c
// means (a && b) || c.
Conditional = new Node
Conditional.first = null
Conditional.rest = null
Conditional.Make = function(first, rest)
	noob = new self
	noob.first = first
	noob.rest = rest
	noob.startPos = first.startPos
	noob.endPos = rest[-1].node.endPos
	return noob
end function
Conditional.str = function
	s = [self.first.str]
	for step in self.rest
		s.push step.op
		s.push step.node.str
	end for
	return "Cond(" + s.join(" ") + ")"
end function

// Pipeline: commands connected by |.
Pipeline = new Node
Pipeline.commands = null
Pipeline.Make = function(commands)
	noob = new self
	noob.commands = commands
	noob.startPos = commands[0].startPos
	noob.endPos = commands[-1].endPos
	return noob
end function
Pipeline.str = function
	s = []
	for cmd in self.commands
		s.push cmd.str
	end for
	return "Pipe(" + s.join(" | ") + ")"
end function

// Command: a simple command.  words is a list of (unexpanded) lexer Words,
// starting with the command name; redirects is a list of Redirect nodes,
// in source order.  Either list may be empty, but not both.
Command = new Node
Command.words = null
Command.redirects = null
Command.Make = function(words, redirects, startPos, endPos)
	noob = new self
	noob.words = words
	noob.redirects = redirects
	noob.startPos = startPos
	noob.endPos = endPos
	return noob
end function
Command.str = function
	s = []
	for w in self.words
		s.push w.toSource
	end for
	for r in self.redirects
		s.push r.str
	end for
	return "Cmd(" + s.join(" ") + ")"
end function

// Redirect: op (">", ">>", or "<") and target (an unexpanded lexer Word).
Redirect = new Node
Redirect.op = ""
Redirect.target = null
Redirect.Make = function(opToken, target)
	noob = new self
	noob.op = opToken.text
	noob.target = target
	noob.startPos = opToken.startPos
	noob.endPos = target.endPos
	return noob
end function
Redirect.str = function
	return self.op + self.target.toSource
end function

//----------------------------------------------------------------------
// ParseResult: what parse returns.
ParseResult = {}
ParseResult.COMPLETE = "complete"
ParseResult.INCOMPLETE = "incomplete"
ParseResult.INVALID = "invalid"
ParseResult.status = ParseResult.COMPLETE
ParseResult.ast = null
ParseResult.message = ""
ParseResult.expected = null	// for incomplete input: list of what could come next
ParseResult.startPos = 0
ParseResult.endPos = 0

ParseResult.Complete = function(ast)
	noob = new ParseResult
	noob.ast = ast
	return noob
end function

ParseResult.Error = function(status, message, startPos, endPos, expected=null)
	noob = new ParseResult
	noob.status = status
	noob.message = message
	noob.startPos = startPos
	noob.endPos = endPos
	if expected == null then expected = []
	noob.expected = expected
	return noob
end function

ParseResult.str = function
	if self.status == ParseResult.COMPLETE then
		if self.ast == null then return "complete: null"
		return "complete: " + self.ast.str
	end if
	return self.status + ": " + self.message
end function

ParseResult.diagnostic = function(source)
	"Return a multi-line diagnostic for this (error) result: the message, " +
	"the offending source line, and a caret marking the problem."
	lineStart = 0
	lineNum = 1
	for i in range(0, self.startPos - 1, 1)
		if i < source.len and source[i] == LF then
			lineStart = i + 1
			lineNum += 1
		end if
	end for
	lineEnd = lineStart
	while lineEnd < source.len and source[lineEnd] != LF
		lineEnd += 1
	end while
	col = self.startPos - lineStart
	width = self.endPos - self.startPos
	if width < 1 then width = 1
	if self.startPos + width > lineEnd then width = lineEnd - self.startPos
	if width < 1 then width = 1
	lines = []
	lines.push "Syntax error (" + self.status + ") at line " + lineNum +
	  ", column " + (col + 1) + ": " + self.message
	lines.push "  " + source[lineStart:lineEnd]
	lines.push "  " + " " * col + "^" * width
	return lines.join(LF)
end function

//----------------------------------------------------------------------
// Parser: recursive descent over the token list from the lexer.  Each
// parse method returns a node, or null after storing an error in
// self.error.  Use via the parse function below.
Parser = {}
Parser.init = function(tokens)
	self.tokens = tokens
	self.pos = 0
	self.error = null
	return self
end function

Parser.peek = function
	return self.tokens[self.pos]
end function

Parser.advance = function
	tok = self.tokens[self.pos]
	if self.pos < self.tokens.len - 1 then self.pos += 1
	return tok
end function

isOp = function(tok, texts)
	"Return whether tok is an Op token with one of the given texts."
	return tok isa Op and texts.indexOf(tok.text) != null
end function

redirectOps = [">", ">>", "<"]
unsupportedOps = ["&", "(", ")"]

Parser.skipNewlines = function
	while self.peek isa Newline
		self.advance
	end while
end function

Parser.unexpected = function(tok, expected)
	"Record an error for an unexpected token, where `expected` describes " +
	"what should have been there.  Always returns null."
	if tok isa LexError then
		status = ParseResult.INVALID
		if tok.incomplete then status = ParseResult.INCOMPLETE
		self.error = ParseResult.Error(status, tok.message, tok.startPos, tok.endPos)
	else if tok isa EOF then
		self.error = ParseResult.Error(ParseResult.INCOMPLETE,
		  "unexpected end of input (expected " + expected + ")",
		  tok.startPos, tok.endPos, [expected])
	else if isOp(tok, unsupportedOps) then
		self.error = ParseResult.Error(ParseResult.INVALID,
		  "unsupported operator '" + tok.text + "'", tok.startPos, tok.endPos)
	else
		if tok isa Newline then desc = "newline" else desc = "'" + tok.text + "'"
		self.error = ParseResult.Error(ParseResult.INVALID,
		  "unexpected " + desc + " (expected " + expected + ")",
		  tok.startPos, tok.endPos)
	end if
	return null
end function

Parser.parseInput = function
	"input ::= newline* [sequence] EOF"
	self.skipNewlines
	tok = self.peek
	if tok isa EOF then return ParseResult.Complete(null)
	node = self.parseSequence
	if node == null then return self.error
	tok = self.peek
	if not tok isa EOF then
		self.unexpected tok, "end of command"
		return self.error
	end if
	return ParseResult.Complete(node)
end function

Parser.parseSequence = function
	"sequence ::= conditional (separator conditional)* separator?, " +
	"where separator ::= "";"" newline* | newline+"
	node = self.parseConditional
	if node == null then return null
	items = [node]
	while true
		tok = self.peek
		if isOp(tok, [";"]) then
			self.advance
			self.skipNewlines
		else if tok isa Newline then
			self.skipNewlines
		else
			break
		end if
		if self.peek isa EOF then break
		node = self.parseConditional
		if node == null then return null
		items.push node
	end while
	if items.len == 1 then return items[0]
	return Sequence.Make(items)
end function

Parser.parseConditional = function
	"conditional ::= pipeline ((""&&"" | ""||"") newline* pipeline)*"
	first = self.parsePipeline
	if first == null then return null
	rest = []
	while isOp(self.peek, ["&&", "||"])
		op = self.advance.text
		self.skipNewlines
		node = self.parsePipeline
		if node == null then return null
		rest.push {"op": op, "node": node}
	end while
	if not rest then return first
	return Conditional.Make(first, rest)
end function

Parser.parsePipeline = function
	"pipeline ::= command (""|"" newline* command)*"
	cmd = self.parseCommand
	if cmd == null then return null
	commands = [cmd]
	while isOp(self.peek, ["|"])
		self.advance
		self.skipNewlines
		cmd = self.parseCommand
		if cmd == null then return null
		commands.push cmd
	end while
	if commands.len == 1 then return commands[0]
	return Pipeline.Make(commands)
end function

Parser.parseCommand = function
	"command ::= (word | redirect)+, " +
	"where redirect ::= ("">"" | "">>"" | ""<"") newline* word"
	words = []
	redirects = []
	startPos = self.peek.startPos
	endPos = startPos
	while true
		tok = self.peek
		if tok isa Word then
			words.push self.advance
			endPos = tok.endPos
		else if isOp(tok, redirectOps) then
			self.advance
			self.skipNewlines
			target = self.peek
			if not target isa Word then
				return self.unexpected(target, "filename after '" + tok.text + "'")
			end if
			self.advance
			redirects.push Redirect.Make(tok, target)
			endPos = target.endPos
		else
			break
		end if
	end while
	if not words and not redirects then return self.unexpected(self.peek, "command")
	return Command.Make(words, redirects, startPos, endPos)
end function

//----------------------------------------------------------------------
parse = function(inputString="")
	"Main entry point: given a command string, return a ParseResult " +
	"(whose ast is the root Node when the parse is complete)."
	tokens = mash_lexer.lex(inputString)
	return (new Parser).init(tokens).parseInput
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: mash_parser"

	errorCount = 0
	assertEqual = function(actual, expected, note="")
		"Report a test failure if actual does not equal expected."
		if actual != expected then
			if note then note = " (" + note + ")"
			print "Unit test failure" + note + ": expected " + expected + ", got " + actual
			outer.errorCount = errorCount + 1
		end if
	end function
	check = function(input, expected)
		"Report a test failure if input does not parse as expected."
		assertEqual parse(input).str, expected, input
	end function

	// Empty and comment-only input
	check "", "complete: null"
	check "   ", "complete: null"
	check "# comment", "complete: null"
	check LF + "  # comment" + LF + LF, "complete: null"

	// Simple commands
	check "ls", "complete: Cmd(ls)"
	check "echo a b c", "complete: Cmd(echo a b c)"
	check "echo ""a b"" 'c d' e\ f $x ""$y"" ~/z $(pwd)",
	  "complete: Cmd(echo ""a b"" 'c d' e\ f $x ""$y"" ~/z $(pwd))"
	check "echo ${a}b ${a}.txt ""${a}b"" a""$b""c", "complete: Cmd(echo ${a}b $a.txt ""${a}b"" a""$b""c)"
	check LF + "ls" + LF, "complete: Cmd(ls)"

	// Redirections (in any position, in source order)
	check "echo hello>out.txt", "complete: Cmd(echo hello >out.txt)"
	check ">out.txt echo hi", "complete: Cmd(echo hi >out.txt)"
	check "cat <in >a >>b x", "complete: Cmd(cat x <in >a >>b)"
	check ">out.txt", "complete: Cmd(>out.txt)"
	check "ls >" + LF + "out", "complete: Cmd(ls >out)"

	// Pipelines
	check "cat <in.txt | sort >out.txt", "complete: Pipe(Cmd(cat <in.txt) | Cmd(sort >out.txt))"
	check "a|b|c", "complete: Pipe(Cmd(a) | Cmd(b) | Cmd(c))"
	check "a |" + LF + LF + "b", "complete: Pipe(Cmd(a) | Cmd(b))"

	// Conditionals: equal precedence, left associative, lower than |
	check "a && b", "complete: Cond(Cmd(a) && Cmd(b))"
	check "foo && bar || baz", "complete: Cond(Cmd(foo) && Cmd(bar) || Cmd(baz))"
	check "a | b && c | d", "complete: Cond(Pipe(Cmd(a) | Cmd(b)) && Pipe(Cmd(c) | Cmd(d)))"
	check "a ||" + LF + "b", "complete: Cond(Cmd(a) || Cmd(b))"
	check "cat <in.txt | sort >out.txt && echo done",
	  "complete: Cond(Pipe(Cmd(cat <in.txt) | Cmd(sort >out.txt)) && Cmd(echo done))"

	// Sequences
	check "a; b", "complete: Seq(Cmd(a); Cmd(b))"
	check "a;", "complete: Cmd(a)"
	check "a;b;", "complete: Seq(Cmd(a); Cmd(b))"
	check "a" + LF + "b" + LF, "complete: Seq(Cmd(a); Cmd(b))"
	check "a;" + LF + LF + "b # c" + LF + "# d" + LF + "c",
	  "complete: Seq(Cmd(a); Cmd(b); Cmd(c))"
	check "cd /usr; echo *.ms", "complete: Seq(Cmd(cd /usr); Cmd(echo *.ms))"
	check "a && b; c | d", "complete: Seq(Cond(Cmd(a) && Cmd(b)); Pipe(Cmd(c) | Cmd(d)))"

	// Operators inside quotes are just data
	check "echo "";"" '|' \&\&", "complete: Cmd(echo "";"" '|' \&\&)"

	// Incomplete input
	check "echo ""hello", "incomplete: unterminated double quote"
	check "echo foo \", "incomplete: trailing backslash"
	check "ls |", "incomplete: unexpected end of input (expected command)"
	check "ls &&" + LF, "incomplete: unexpected end of input (expected command)"
	check "ls >", "incomplete: unexpected end of input (expected filename after '>')"
	check "ls | cat ""x", "incomplete: unterminated double quote"

	// Invalid input
	check "ls | | cat", "invalid: unexpected '|' (expected command)"
	check "; ls", "invalid: unexpected ';' (expected command)"
	check "ls;;", "invalid: unexpected ';' (expected command)"
	check "&& ls", "invalid: unexpected '&&' (expected command)"
	check "ls > | cat", "invalid: unexpected '|' (expected filename after '>')"
	check "ls > >x", "invalid: unexpected '>' (expected filename after '>')"
	check "ls &", "invalid: unsupported operator '&'"
	check "ls & echo", "invalid: unsupported operator '&'"
	check "(ls)", "invalid: unsupported operator '('"
	check "ls)", "invalid: unsupported operator ')'"
	check "echo ${1}", "invalid: bad substitution: ${1}"
	check "ls | | cat ""x", "invalid: unexpected '|' (expected command)"

	// Node structure and spans
	r = parse("cat <in.txt | sort >out.txt && echo done")
	assertEqual r.status, "complete"
	c = r.ast
	assertEqual c isa Conditional, true
	assertEqual [c.startPos, c.endPos], [0, 40]
	p = c.first
	assertEqual p isa Pipeline, true
	assertEqual [p.startPos, p.endPos], [0, 27]
	cmd = p.commands[0]
	assertEqual cmd isa Command, true
	assertEqual [cmd.startPos, cmd.endPos], [0, 11]
	assertEqual cmd.words.len, 1
	assertEqual cmd.words[0] isa Word, true
	assertEqual cmd.words[0].parts[0].text, "cat"
	rd = cmd.redirects[0]
	assertEqual rd isa Redirect, true
	assertEqual rd.op, "<"
	assertEqual rd.target.parts[0].text, "in.txt"
	assertEqual [rd.startPos, rd.endPos], [4, 11]
	assertEqual c.rest.len, 1
	assertEqual c.rest[0].op, "&&"
	assertEqual c.rest[0].node isa Command, true
	assertEqual [c.rest[0].node.startPos, c.rest[0].node.endPos], [31, 40]

	r = parse(" a ;b ")
	assertEqual r.ast isa Sequence, true
	assertEqual [r.ast.startPos, r.ast.endPos], [1, 5]

	// Error spans and diagnostics
	r = parse("ls | | cat")
	assertEqual [r.startPos, r.endPos], [5, 6]
	assertEqual r.diagnostic("ls | | cat"),
	  "Syntax error (invalid) at line 1, column 6: unexpected '|' (expected command)" + LF +
	  "  ls | | cat" + LF + "       ^"
	src = "echo hi" + LF + "ls >>&& x"
	r = parse(src)
	assertEqual [r.startPos, r.endPos], [13, 15]
	assertEqual r.diagnostic(src),
	  "Syntax error (invalid) at line 2, column 6: unexpected '&&' (expected filename after '>>')" + LF +
	  "  ls >>&& x" + LF + "       ^^"
	r = parse("ls |")
	assertEqual r.expected, ["command"]
	assertEqual [r.startPos, r.endPos], [4, 4]

	if errorCount == 0 then
		print "All tests passed.  Huzzah!"
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then
	runUnitTests
	print "Interactive test: Enter a command below to see how it is parsed."
	_printMark "Enter `exit` or press control-C when done."
	while true
		src = input("parse: ")
		if src == "exit" then break
		result = parse(src)
		// Keep reading continuation lines while the input is incomplete
		while result.status == ParseResult.INCOMPLETE
			src += LF + input("> ")
			result = parse(src)
		end while
		if result.status == ParseResult.COMPLETE then
			print result.str
		else
			print result.diagnostic(src)
		end if
		print
	end while
end if
