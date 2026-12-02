// Lexer for the Mash shell.
//
// Usage: tokens = lex(commandString)
//
// The result is a list of tokens: Word, Op, and Newline tokens, ending with
// either an EOF token (success) or a LexError token (failure).  Each Word
// contains a list of parts (Text, Var, Substitution, Tilde) recording how
// each piece of the word was quoted, so that later stages can do expansion
// and globbing correctly.  Whitespace and comments produce no tokens.
//
// All positions are zero-based character offsets into the input, and
// endPos is non-inclusive (the first position past the token).

TAB = char(9)
LF = char(10)
CR = char(13)

// Quote types, used to note how each Token was quoted
Quote = {}
Quote.BARE = "BARE"
Quote.SINGLE = "SINGLE"
Quote.DOUBLE = "DOUBLE"
Quote.ESCAPED = "ESCAPED"

// Token class hierarchy
Token = {}
Token.text = ""
Token.quote = Quote.BARE
Token.startPos = 0
Token.endPos = 0  // non-inclusive, i.e. first pos past the token
Token.str = function(className="Token")
	parts = [className, "("]
	q = ""
	if self.quote == Quote.SINGLE then q = "'"
	if self.quote == Quote.DOUBLE then q = """"
	if self.quote == Quote.ESCAPED then parts.push "\"
	parts.push q
	parts.push self.text
	parts.push q
	parts.push ")"
	return parts.join("")
end function

Token.Make = function(text, startPos, quote=null)
	noob = new self
	noob.text = text
	noob.startPos = startPos
	noob.endPos = startPos + text.len
	if quote then noob.quote = quote
	return noob
end function

// Word parts (these appear only within a Word's parts list):

// Text: literal text.  Its span covers the source of the text, excluding
// any enclosing quotes (so an empty "" has a zero-width span between them).
Text = new Token
// inherited Make method works fine as Text.Make
Text.str = function; return super.str("Text"); end function

// Var: a variable reference such as $name, ${name}, or $?.  Its text is
// just the variable name; its span covers the whole reference.
Var = new Token
// inherited Make method works fine as Var.Make
Var.str = function; return super.str("Var"); end function

// Substitution: $(command).  Its text is the raw (unparsed) command body;
// its span covers the whole $(...) construct.
Substitution = new Token
Substitution.str = function; return super.str("Substitution"); end function

// Tilde: a leading unquoted ~ followed by / or the end of the word.
Tilde = new Token
Tilde.Make = function(startPos)
	return super.Make("~", startPos)
end function
Tilde.str = function; return super.str("Tilde"); end function

// Top-level tokens (these are what lex returns):

// Word: one shell word, made of one or more parts.
Word = new Token
Word.parts = null
Word.Make = function(startPos)
	noob = new self
	noob.parts = []
	noob.startPos = startPos
	noob.endPos = startPos
	return noob
end function
Word.str = function
	s = []
	for p in self.parts
		s.push p.str
	end for
	return "Word(" + s.join(", ") + ")"
end function

// Return a compact, source-like representation of this word, e.g.
// prefix"$name"'*.txt' or \*.ms, suitable for display to the user.
// Note that this is a normalized form, not necessarily the exact original
// text: line continuations are dropped, adjacent double-quoted parts share
// one pair of quotes, and ${name} braces appear only where needed.  (For
// the exact original text, slice the input with startPos and endPos.)
Word.toSource = function
	"Return a compact, source-like representation of this word."
	s = []
	openQuote = ""	// quote mark currently open in the output
	for i in self.parts.indexes
		p = self.parts[i]
		q = ""
		if p.quote == Quote.SINGLE then q = "'"
		if p.quote == Quote.DOUBLE then q = """"
		if p isa Var then
			text = "$" + p.text
			// use ${name} form if the next part would run into the name
			if i+1 < self.parts.len then
				nextPart = self.parts[i+1]
				if nextPart.quote == p.quote and nextPart.text and
				  isIdentChar(nextPart.text[0]) then text = "${" + p.text + "}"
			end if
		else if p isa Substitution then
			text = "$(" + p.text + ")"
		else if p.quote == Quote.ESCAPED then
			text = "\" + p.text.values.join("\")
		else if p.quote == Quote.DOUBLE then
			// re-escape characters that are special inside double quotes
			chars = p.text.values
			for j in chars.indexes
				c = chars[j]
				if c == """" or c == "\" then
					chars[j] = "\" + c
				else if c == "$" and j+1 < chars.len then
					nx = chars[j+1]
					if isIdentStart(nx) or nx == "?" or nx == "{" or nx == "(" then chars[j] = "\$"
				end if
			end for
			text = chars.join("")
		else
			text = p.text
		end if
		// adjacent double-quoted parts share one pair of quotes
		if q != openQuote or q == "'" then
			s.push openQuote
			s.push q
			openQuote = q
		end if
		s.push text
	end for
	s.push openQuote
	return s.join("")
end function

// Op: an operator, such as |, ||, &&, ;, <, >, >>, &, (, or ).
Op = new Token
Op.str = function; return super.str("Op"); end function

// Newline: an unquoted, unescaped line break.
Newline = new Token
Newline.Make = function(startPos)
	return super.Make(LF, startPos)
end function
Newline.str = function; return "Newline"; end function

// EOF: end of input (always the last token of a successful lex).
EOF = new Token
EOF.Make = function(startPos)
	return super.Make("", startPos)
end function
EOF.str = function; return "EOF"; end function

// LexError: replaces EOF as the last token when the input can't be lexed.
// If incomplete is true, more input could fix the problem (e.g. an open
// quote or trailing backslash); otherwise the input is simply invalid.
LexError = new Token
LexError.message = ""
LexError.incomplete = false
LexError.Make = function(message, startPos, endPos, incomplete=false)
	noob = new self
	noob.message = message
	noob.startPos = startPos
	noob.endPos = endPos
	noob.incomplete = incomplete
	return noob
end function
LexError.str = function
	kind = "invalid"
	if self.incomplete then kind = "incomplete"
	return "LexError(" + kind + ": " + self.message + ")"
end function

// Characters that form operators (and so also end any word in progress).
opChars = {"|":1, "&":1, ";":1, "<":1, ">":1, "(":1, ")":1}
// Two-character operators, recognized before their one-character prefixes.
twoCharOps = {"&&":1, "||":1, ">>":1}

isIdentStart = function(c)
	return ("a" <= c <= "z") or ("A" <= c <= "Z") or c == "_"
end function

isIdentChar = function(c)
	return isIdentStart(c) or ("0" <= c <= "9")
end function

isWordEnd = function(c)
	"Return whether c (a character, or null at end of input) ends an " +
	"unquoted word."
	return c == null or c == " " or c == TAB or c == CR or c == LF or opChars.hasIndex(c)
end function

//----------------------------------------------------------------------
// Lexer: cursor-based scanner.  Use via the lex function below.
Lexer = {}
Lexer.init = function(src)
	self.src = src
	self.n = src.len
	self.pos = 0
	self.tokens = []
	self.word = null		// Word currently being built, or null
	self.buf = ""			// pending literal text for the current word
	self.bufQuote = null	// quote type of pending text (null if none)
	self.bufStart = 0		// source start of pending text
	self.bufEnd = 0			// source end of pending text
	self.error = null		// LexError, if one has occurred
	return self
end function

Lexer.charAt = function(i)
	"Get the character at index i, or null if past the end."
	if i < self.n then return self.src[i]
	return null
end function

Lexer.fail = function(message, startPos, endPos, incomplete=false)
	self.error = LexError.Make(message, startPos, endPos, incomplete)
end function

Lexer.ensureWord = function
	if self.word == null then self.word = Word.Make(self.pos)
end function

Lexer.addText = function(s, quote, srcStart, srcEnd)
	"Add literal text to the current word.  Consecutive text of the same " +
	"quote type is merged into a single Text part."
	self.ensureWord
	if self.bufQuote != quote then self.flush
	if self.bufQuote == null then
		self.bufQuote = quote
		self.bufStart = srcStart
	end if
	self.buf += s
	self.bufEnd = srcEnd
end function

Lexer.addPart = function(part)
	"Add a non-text part (or an already-built Text part) to the current word."
	self.ensureWord
	self.flush
	self.word.parts.push part
end function

Lexer.flush = function
	"Move any pending text into a Text part of the current word."
	if self.bufQuote == null then return
	t = Text.Make(self.buf, self.bufStart, self.bufQuote)
	t.endPos = self.bufEnd
	self.word.parts.push t
	self.buf = ""
	self.bufQuote = null
end function

Lexer.endWord = function
	"Finish the current word (if any), ending it at the current position."
	if self.word == null then return
	self.flush
	self.word.endPos = self.pos
	self.tokens.push self.word
	self.word = null
end function

Lexer.run = function
	"Lex our current src, and return a list of tokens."
	while self.pos < self.n and not self.error
		c = self.src[self.pos]
		if c == " " or c == TAB or c == CR then
			self.endWord
			self.pos += 1
		else if c == LF then
			self.endWord
			self.tokens.push Newline.Make(self.pos)
			self.pos += 1
		else if c == "#" and self.word == null then
			// comment: skip to (but not past) the next newline
			nl = self.src.indexOf(LF, self.pos)
			if nl == null then self.pos = self.n else self.pos = nl
		else if opChars.hasIndex(c) then
			self.endWord
			self.lexOp
		else if c == "\" then
			self.lexBareEscape
		else if c == "'" then
			self.lexSingle
		else if c == """" then
			self.lexDouble
		else if c == "$" then
			self.lexDollar Quote.BARE
		else if c == "~" and self.word == null and self.tildeAllowed then
			self.addPart Tilde.Make(self.pos)
			self.pos += 1
		else
			self.addText c, Quote.BARE, self.pos, self.pos + 1
			self.pos += 1
		end if
	end while
	if self.error then
		self.tokens.push self.error
	else
		self.endWord
		self.tokens.push EOF.Make(self.n)
	end if
	return self.tokens
end function

Lexer.tildeAllowed = function
	"Return whether a ~ at the current position is followed by / or the end " +
	"of the word (and so is a Tilde part rather than literal text)."
	nx = self.charAt(self.pos + 1)
	return nx == "/" or isWordEnd(nx)
end function

Lexer.lexOp = function
	two = self.src[self.pos : self.pos + 2]
	if twoCharOps.hasIndex(two) then
		self.tokens.push Op.Make(two, self.pos)
		self.pos += 2
	else
		self.tokens.push Op.Make(self.src[self.pos], self.pos)
		self.pos += 1
	end if
end function

Lexer.lexBareEscape = function
	"Unquoted backslash: escapes the next character, or (before a newline) " +
	"is a line continuation that contributes nothing."
	nx = self.charAt(self.pos + 1)
	if nx == null then
		self.fail "trailing backslash", self.pos, self.n, true
	else if nx == LF then
		self.pos += 2
	else
		self.addText nx, Quote.ESCAPED, self.pos, self.pos + 2
		self.pos += 2
	end if
end function

Lexer.lexSingle = function
	"Single quotes: everything up to the next single quote is literal."
	close = self.src.indexOf("'", self.pos)
	if close == null then
		self.fail "unterminated single quote", self.pos, self.n, true
		return
	end if
	self.addPart Text.Make(self.src[self.pos+1 : close], self.pos + 1, Quote.SINGLE)
	self.pos = close + 1
end function

Lexer.lexDouble = function
	"Double quotes: variables and substitutions are recognized, and backslash " +
	"escapes only $, "", \, and newline."
	self.ensureWord
	self.flush
	partsBefore = self.word.parts.len
	openPos = self.pos
	self.pos += 1
	while not self.error
		c = self.charAt(self.pos)
		if c == null then
			self.fail "unterminated double quote", openPos, self.n, true
		else if c == """" then
			self.flush
			if self.word.parts.len == partsBefore then
				self.word.parts.push Text.Make("", self.pos, Quote.DOUBLE)
			end if
			self.pos += 1
			return
		else if c == "\" then
			nx = self.charAt(self.pos + 1)
			if nx == LF then
				self.pos += 2
			else if nx == "$" or nx == """" or nx == "\" then
				self.addText nx, Quote.DOUBLE, self.pos, self.pos + 2
				self.pos += 2
			else
				self.addText c, Quote.DOUBLE, self.pos, self.pos + 1
				self.pos += 1
			end if
		else if c == "$" then
			self.lexDollar Quote.DOUBLE
		else
			self.addText c, Quote.DOUBLE, self.pos, self.pos + 1
			self.pos += 1
		end if
	end while
end function

Lexer.lexDollar = function(quote)
	"Dollar sign: $name, ${name}, $?, ${?}, or $(command).  Anything else " +
	"leaves the $ as literal text."
	start = self.pos
	nx = self.charAt(start + 1)
	if nx == "?" then
		v = Var.Make("?", start, quote)
		v.endPos = start + 2
		self.addPart v
		self.pos = start + 2
	else if nx != null and isIdentStart(nx) then
		i = start + 2
		while i < self.n and isIdentChar(self.src[i])
			i += 1
		end while
		v = Var.Make(self.src[start+1 : i], start, quote)
		v.endPos = i
		self.addPart v
		self.pos = i
	else if nx == "{" then
		close = self.src.indexOf("}", start)
		if close == null then
			self.fail "unterminated ${", start, self.n, true
			return
		end if
		name = self.src[start+2 : close]
		ok = (name == "?")
		if name and isIdentStart(name[0]) then
			ok = true
			for ch in name
				if not isIdentChar(ch) then ok = false
			end for
		end if
		if not ok then
			self.fail "bad substitution: ${" + name + "}", start, close + 1
			return
		end if
		v = Var.Make(name, start, quote)
		v.endPos = close + 1
		self.addPart v
		self.pos = close + 1
	else if nx == "(" then
		close = self.scanSubst(start + 2)
		if close == null then
			self.fail "unterminated $(", start, self.n, true
			return
		end if
		s = Substitution.Make(self.src[start+2 : close], start, quote)
		s.endPos = close + 1
		self.addPart s
		self.pos = close + 1
	else
		self.addText "$", quote, start, start + 1
		self.pos = start + 1
	end if
end function

// Scan the body of a $(...) substitution starting at index i (just past
// the open paren), respecting quotes, escapes, and nesting.  Return the
// index of the matching close paren, or null if there is none.
Lexer.scanSubst = function(i)
	"Return the index of the close paren ending a $(...) body that starts at i."
	depth = 1
	while i < self.n
		c = self.src[i]
		if c == "\" then
			i += 2
		else if c == "'" then
			close = self.src.indexOf("'", i)
			if close == null then return null
			i = close + 1
		else if c == """" then
			i = self.scanDoubleInSubst(i + 1)
			if i == null then return null
		else if c == "$" and self.charAt(i+1) == "(" then
			close = self.scanSubst(i + 2)
			if close == null then return null
			i = close + 1
		else
			if c == "(" then depth += 1
			if c == ")" then
				depth -= 1
				if depth == 0 then return i
			end if
			i += 1
		end if
	end while
	return null
end function

// Helper for scanSubst: skip a double-quoted string starting at index i
// (just past the open quote).  Return the index just past the close
// quote, or null if there is none.
Lexer.scanDoubleInSubst = function(i)
	"Return the index just past the end of a double-quoted string starting at i."
	while i < self.n
		c = self.src[i]
		if c == """" then return i + 1
		if c == "\" then
			i += 2
		else if c == "$" and self.charAt(i+1) == "(" then
			close = self.scanSubst(i + 2)
			if close == null then return null
			i = close + 1
		else
			i += 1
		end if
	end while
	return null
end function

//----------------------------------------------------------------------
lex = function(inputString="")
	"Main entry point: given a command string, return a list of Tokens. " +
	"The last token is EOF on success, or a LexError on failure."
	return (new Lexer).init(inputString).run
end function

lexSummary = function(inputString="")
	"Return a compact string summarizing the result of lexing the given " +
	"input (handy for testing and debugging)."
	s = []
	for t in lex(inputString)
		s.push t.str
	end for
	return s.join(" ")
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: mash_lexer"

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
		"Report a test failure if input does not lex as expected."
		assertEqual lexSummary(input), expected, input
	end function

	// Basics
	check "", "EOF"
	check "   ", "EOF"
	check "echo", "Word(Text(echo)) EOF"
	check "  foo   bar ", "Word(Text(foo)) Word(Text(bar)) EOF"
	check "a" + TAB + "b" + CR, "Word(Text(a)) Word(Text(b)) EOF"
	check "ö ünïcode", "Word(Text(ö)) Word(Text(ünïcode)) EOF"

	// Quoting and escaping (examples from the design doc)
	check """foo bar""", "Word(Text(""foo bar"")) EOF"
	check "'foo bar'", "Word(Text('foo bar')) EOF"
	check "foo\ bar", "Word(Text(foo), Text(\ ), Text(bar)) EOF"
	check """hello $USER""", "Word(Text(""hello ""), Var(""USER"")) EOF"
	check "'hello $USER'", "Word(Text('hello $USER')) EOF"
	check "foo"" bar""baz", "Word(Text(foo), Text("" bar""), Text(baz)) EOF"
	check """""", "Word(Text("""")) EOF"
	check "''", "Word(Text('')) EOF"
	check "a""""b", "Word(Text(a), Text(""""), Text(b)) EOF"
	check "foo\\\|bar", "Word(Text(foo), Text(\\|), Text(bar)) EOF"
	check "\*.ms", "Word(Text(\*), Text(.ms)) EOF"
	check "foo\*.txt", "Word(Text(foo), Text(\*), Text(.txt)) EOF"
	check "prefix""$name""'*.txt'", "Word(Text(prefix), Var(""name""), Text('*.txt')) EOF"
	check """a'b"" 'a""b'", "Word(Text(""a'b"")) Word(Text('a""b')) EOF"
	check "a\;b", "Word(Text(a), Text(\;), Text(b)) EOF"
	check "'a\b'", "Word(Text('a\b')) EOF"
	// inside double quotes, \ escapes only $ " \ and newline
	check """a\$b\""c\\d\e\n""", "Word(Text(""a$b""c\d\e\n"")) EOF"
	check """a\" + LF + "b""", "Word(Text(""ab"")) EOF"
	check """a" + LF + "b""", "Word(Text(""a" + LF + "b"")) EOF"
	check "'a" + LF + "b'", "Word(Text('a" + LF + "b')) EOF"

	// Comments
	check "foo#bar", "Word(Text(foo#bar)) EOF"
	check "# just a comment", "EOF"
	check "echo ""#"" # comment", "Word(Text(echo)) Word(Text(""#"")) EOF"
	check "echo '#'#x", "Word(Text(echo)) Word(Text('#'), Text(#x)) EOF"
	check "a # c" + LF + "b", "Word(Text(a)) Newline Word(Text(b)) EOF"
	check "a;#c", "Word(Text(a)) Op(;) EOF"

	// Newlines and continuations
	check "a" + LF + "b", "Word(Text(a)) Newline Word(Text(b)) EOF"
	check LF + LF, "Newline Newline EOF"
	check "echo foo\" + LF + "bar", "Word(Text(echo)) Word(Text(foobar)) EOF"
	check "echo \" + LF + "bar", "Word(Text(echo)) Word(Text(bar)) EOF"

	// Operators
	check "a>>b>c<d", "Word(Text(a)) Op(>>) Word(Text(b)) Op(>) Word(Text(c)) Op(<) Word(Text(d)) EOF"
	check "a||b|c&&d&e;f", "Word(Text(a)) Op(||) Word(Text(b)) Op(|) Word(Text(c)) Op(&&) Word(Text(d)) Op(&) Word(Text(e)) Op(;) Word(Text(f)) EOF"
	check "|||", "Op(||) Op(|) EOF"
	check ">>>", "Op(>>) Op(>) EOF"
	check "(x)", "Op(() Word(Text(x)) Op()) EOF"
	check "echo hello>out.txt", "Word(Text(echo)) Word(Text(hello)) Op(>) Word(Text(out.txt)) EOF"
	check "echo "">"" '|' \;", "Word(Text(echo)) Word(Text("">"")) Word(Text('|')) Word(Text(\;)) EOF"

	// Variables
	check "$a$b_2 ${c}d $? ${?}", "Word(Var(a), Var(b_2)) Word(Var(c), Text(d)) Word(Var(?)) Word(Var(?)) EOF"
	check "$ a$ $1 $-", "Word(Text($)) Word(Text(a$)) Word(Text($1)) Word(Text($-)) EOF"
	check "$a.txt", "Word(Var(a), Text(.txt)) EOF"
	check """$"" ""x$""", "Word(Text(""$"")) Word(Text(""x$"")) EOF"
	check "$x;", "Word(Var(x)) Op(;) EOF"
	check "\$x", "Word(Text(\$), Text(x)) EOF"

	// Tilde
	check "~ ~/x a~ ~b ""~"" \~", "Word(Tilde(~)) Word(Tilde(~), Text(/x)) Word(Text(a~)) Word(Text(~b)) Word(Text(""~"")) Word(Text(\~)) EOF"
	check "cd ~;ls ~|x", "Word(Text(cd)) Word(Tilde(~)) Op(;) Word(Text(ls)) Word(Tilde(~)) Op(|) Word(Text(x)) EOF"
	check "~""x""", "Word(Text(~), Text(""x"")) EOF"

	// Command substitution
	check "echo $(ls -l)x", "Word(Text(echo)) Word(Substitution(ls -l), Text(x)) EOF"
	check """x$(pwd)""", "Word(Text(""x""), Substitution(""pwd"")) EOF"
	check "$(a $(b) ""c)"" ')' (d))", "Word(Substitution(a $(b) ""c)"" ')' (d))) EOF"
	check "$(echo ""$(echo "")"")"")", "Word(Substitution(echo ""$(echo "")"")"")) EOF"
	check "$(a\))", "Word(Substitution(a\))) EOF"
	check "'$(x)'", "Word(Text('$(x)')) EOF"

	// Errors
	check "echo ""hello", "Word(Text(echo)) LexError(incomplete: unterminated double quote)"
	check "echo 'hello", "Word(Text(echo)) LexError(incomplete: unterminated single quote)"
	check "echo foo \", "Word(Text(echo)) Word(Text(foo)) LexError(incomplete: trailing backslash)"
	check "echo $(ls", "Word(Text(echo)) LexError(incomplete: unterminated $()"
	check "echo $(ls "")"" '", "Word(Text(echo)) LexError(incomplete: unterminated $()"
	check "echo ${foo", "Word(Text(echo)) LexError(incomplete: unterminated ${)"
	check "echo ${1x}", "Word(Text(echo)) LexError(invalid: bad substitution: ${1x})"
	check "echo ${}", "Word(Text(echo)) LexError(invalid: bad substitution: ${})"
	check "echo ${a b}", "Word(Text(echo)) LexError(invalid: bad substitution: ${a b})"
	t = lex("ls ""abc")
	assertEqual t[-1] isa LexError, true
	assertEqual t[-1].incomplete, true
	assertEqual [t[-1].startPos, t[-1].endPos], [3, 7]

	// Word.toSource
	toSource = function(input)
		s = []
		for t in lex(input)
			if t isa Word then s.push t.toSource
		end for
		return s.join(" ")
	end function
	src = "echo ""a b"" 'c d' e\ f \\\*.ms $x ""$y"" ~/z ~b $(pwd) """" ''"
	assertEqual toSource(src), src
	assertEqual toSource("prefix""$name""'*.txt'"), "prefix""$name""'*.txt'"
	assertEqual toSource("""a""""b"" 'a''b' \a\b"), """ab"" 'a''b' \a\b"
	assertEqual toSource("""done $x"" a""$b""c"), """done $x"" a""$b""c"
	assertEqual toSource("${a}b ${a}.txt ""${a}b"" ${a} $?"), "${a}b $a.txt ""${a}b"" $a $?"
	assertEqual toSource("foo\" + LF + "bar"), "foobar"
	src = """a\""b\\c\$d $5 $"" a$ $1"
	assertEqual toSource(src), src
	assertEqual toSource("""\c"""), """\\c"""

	// Token types and source spans
	t = lex("echo >>out")
	assertEqual t.len, 4
	assertEqual t[0] isa Word, true
	assertEqual t[1] isa Op, true
	assertEqual t[2] isa Word, true
	assertEqual t[3] isa EOF, true
	assertEqual t[1].text, ">>"
	spans = []
	for tok in t; spans.push [tok.startPos, tok.endPos]; end for
	assertEqual spans, [[0,4], [5,7], [7,10], [10,10]]

	t = lex("x a""b c""\d$v${w}$(p)'' ~/q")
	assertEqual t.len, 4
	w = t[1]
	assertEqual [w.startPos, w.endPos], [2, 22]
	spans = []
	kinds = []
	for p in w.parts
		spans.push [p.startPos, p.endPos]
		kinds.push p.quote
	end for
	// a, "b c", \d, $v, ${w}, $(p), ''
	assertEqual spans, [[2,3], [4,7], [8,10], [10,12], [12,16], [16,20], [21,21]]
	assertEqual kinds, ["BARE", "DOUBLE", "ESCAPED", "BARE", "BARE", "BARE", "SINGLE"]
	assertEqual w.parts[3] isa Var, true
	assertEqual w.parts[3].text, "v"
	assertEqual w.parts[5] isa Substitution, true
	assertEqual w.parts[5].text, "p"
	w = t[2]
	assertEqual [w.startPos, w.endPos], [23, 26]
	assertEqual w.parts[0] isa Tilde, true
	assertEqual [w.parts[0].startPos, w.parts[0].endPos], [23, 24]
	assertEqual [w.parts[1].startPos, w.parts[1].endPos], [24, 26]

	t = lex("""""")  // empty double-quoted string: zero-width part between quotes
	assertEqual [t[0].parts[0].startPos, t[0].parts[0].endPos], [1, 1]
	assertEqual [t[0].startPos, t[0].endPos], [0, 2]

	t = lex("a" + LF + "b")
	assertEqual t[1] isa Newline, true
	assertEqual [t[1].startPos, t[1].endPos], [1, 2]

	if errorCount == 0 then
		print "All tests passed."
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then
	runUnitTests
	print "Interactive test: Enter a command below to see how it is lexed."
	_printMark "Enter `exit` or press control-C when done."
	while true
		inp = input("lex: ")
		if inp == "exit" then break
		tokens = lex(inp)
		print tokens.len + " token" + "s"*(tokens.len!=1) + ":"
		for t in tokens
			print "  " + t.str
		end for
		print
	end while
end if
