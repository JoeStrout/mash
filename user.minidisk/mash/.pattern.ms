// Field patterns: a simple alternative to regular expressions, shared
// by grep and replace.  (The leading "." keeps this out of directory
// listings and globs; it is not itself a command.)
//
// A pattern is literal text with fields in braces.  A field matches any
// run of characters (possibly none):
//   {}       an unnamed field
//   {name}   a named field, whose text is captured under that name; if
//            the same name appears again, it must match the same text
//            (so "{w} {w}" finds a doubled word), and in that case the
//            field must match at least one character
//   {{  }}   a literal { or }
// A pattern with no fields simply matches that text, anywhere in a line.
//
// Matching rules:
// - A pattern may match anywhere in a line (unless wholeLine is set);
//   the leftmost match is found.
// - A field at the start of the pattern begins where the search begins
//   (the start of the line, normally), if it can.
// - A field at the end of the pattern extends to the end of the line.
// - Any other field matches as little text as it can.
// So "{pre}foo{post}" captures a whole line, and "{name}.{ext}" applied
// to "a.b.c" gives name "a" and ext "b.c".
//
// A template is filled in with the captured text: {name} is replaced
// by that field's text, and {{ and }} stand for { and }.  Any other
// {...} in a template is left as it is.
//
// To use these functions directly, import this module and copy its
// contents into your own module, at the top of your command script:
//
//   import ".pattern"; for kv in locals[".pattern"]; locals[kv.key] = @kv.value; end for

Pattern = {}
Pattern.parts = null		// list of maps: {"lit": text} or {"field": name},
						// plus "repeated": true for a name used more than once
Pattern.ignoreCase = false
Pattern.wholeLine = false

// Split pattern text into parts; return the list, or an error message.
parsePattern = function(text)
	"Return the parts of a pattern (maps with lit or field), or an error string."
	parts = []
	lit = ""
	i = 0
	while i < text.len
		c = text[i]
		if (c == "{" or c == "}") and i + 1 < text.len and text[i+1] == c then
			lit += c
			i += 2
		else if c == "{" then
			close = text.indexOf("}", i)
			if close == null then return "unclosed { in pattern"
			name = text[i+1:close]
			if name.indexOf("{") != null then return "unclosed { in pattern"
			if lit != "" then parts.push {"lit": lit}
			lit = ""
			parts.push {"field": name}
			i = close + 1
		else
			lit += c
			i += 1
		end if
	end while
	if lit != "" then parts.push {"lit": lit}
	return parts
end function

Pattern.Make = function(text, ignoreCase=false, wholeLine=false)
	"Return a new Pattern for the given text, or an error message."
	parts = parsePattern(text)
	if parts isa string then return parts
	noob = new Pattern
	noob.parts = parts
	noob.ignoreCase = ignoreCase
	noob.wholeLine = wholeLine
	count = {}
	for part in parts
		if part.hasIndex("lit") then
			if ignoreCase then part.lit = part.lit.lower
		else if part.field != "" then
			if count.hasIndex(part.field) then count[part.field] += 1 else count[part.field] = 1
		end if
	end for
	for part in parts
		if part.hasIndex("field") and count.hasIndex(part.field) and count[part.field] > 1 then part.repeated = true
	end for
	return noob
end function

// Try to match parts[i:] at position pos of s (folded is s, lowercased
// if ignoring case).  Fill in fields, and return the end position of
// the match, or null if there is none.
Pattern.matchFrom = function(s, folded, i, pos, fields)
	parts = self.parts
	if i == parts.len then
		if self.wholeLine and pos != s.len then return null
		return pos
	end if
	part = parts[i]
	if part.hasIndex("lit") then
		lit = part.lit
		if folded[pos:pos + lit.len] != lit then return null
		return self.matchFrom(s, folded, i + 1, pos + lit.len, fields)
	end if
	name = part.field
	if name != "" and fields.hasIndex(name) then
		// a repeated field must match the same text as before
		value = fields[name]
		if self.ignoreCase then value = value.lower
		if folded[pos:pos + value.len] != value then return null
		return self.matchFrom(s, folded, i + 1, pos + value.len, fields)
	end if
	if i == parts.len - 1 then
		// a field at the end takes the rest of the line
		if name != "" then fields[name] = s[pos:]
		return s.len
	end if
	// otherwise, try the shortest text first (but a repeated field
	// can't be empty, or "{w} {w}" would match any space)
	nextLit = null
	if parts[i+1].hasIndex("lit") then nextLit = parts[i+1].lit
	endPos = pos
	if part.hasIndex("repeated") then endPos += 1
	while endPos <= s.len
		if nextLit != null then
			// skip ahead to where the next literal part could match
			endPos = folded.indexOf(nextLit, endPos - 1)
			if endPos == null then break
		end if
		if name != "" then fields[name] = s[pos:endPos]
		result = self.matchFrom(s, folded, i + 1, endPos, fields)
		if result != null then return result
		endPos += 1
	end while
	if name != "" then fields.remove name
	return null
end function

Pattern.find = function(s, start=0)
	"Return the first match in s at or after start, as a map with start, stop, and fields; or null."
	folded = s
	if self.ignoreCase then folded = s.lower
	if self.wholeLine then
		if start > 0 then return null
		lastStart = 0
	else
		lastStart = s.len
	end if
	firstLit = null
	if self.parts and self.parts[0].hasIndex("lit") then firstLit = self.parts[0].lit
	pos = start
	while pos <= lastStart
		if firstLit != null then
			pos = folded.indexOf(firstLit, pos - 1)
			if pos == null or pos > lastStart then return null
		end if
		fields = {}
		endPos = self.matchFrom(s, folded, 0, pos, fields)
		if endPos != null then return {"start": pos, "stop": endPos, "fields": fields}
		pos += 1
	end while
	return null
end function

Pattern.matches = function(s)
	"Return whether this pattern matches anywhere in s (or all of s, if wholeLine)."
	return self.find(s) != null
end function

Pattern.findAll = function(s, limit=null)
	"Return a list of the non-overlapping matches in s (at most limit of them, if given)."
	result = []
	pos = 0
	while pos <= s.len
		if limit != null and result.len >= limit then break
		m = self.find(s, pos)
		if m == null then break
		result.push m
		if m.stop > m.start then pos = m.stop else pos = m.start + 1
	end while
	return result
end function

Pattern.replace = function(s, template, limit=null)
	"Return s with each match (up to limit, if given) replaced by template, filled in from the match."
	result = ""
	pos = 0
	for m in self.findAll(s, limit)
		result += s[pos:m.start] + fill(template, m.fields)
		pos = m.stop
	end for
	return result + s[pos:]
end function

fill = function(template, fields)
	"Return template with each {name} replaced by fields[name], and {{ and }} by { and }."
	result = ""
	i = 0
	while i < template.len
		c = template[i]
		if (c == "{" or c == "}") and i + 1 < template.len and template[i+1] == c then
			result += c
			i += 2
			continue
		end if
		if c == "{" then
			close = template.indexOf("}", i)
			if close != null then
				name = template[i+1:close]
				if fields.hasIndex(name) then
					result += fields[name]
					i = close + 1
					continue
				end if
			end if
		end if
		result += c
		i += 1
	end while
	return result
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: .pattern"

	Pattern = outer.Pattern
	fill = @outer.fill
	parsePattern = @outer.parsePattern

	errorCount = 0
	assertEqual = function(actual, expected, note="")
		"Report a test failure if actual does not equal expected."
		if actual != expected then
			if note then note = " (" + note + ")"
			print "Unit test failure" + note + ": expected " + expected + ", got " + actual
			outer.errorCount = errorCount + 1
		end if
	end function

	// find(s, pattern) -> the fields matched, or null
	fieldsOf = function(s, pattern, ignoreCase=false, wholeLine=false)
		m = Pattern.Make(pattern, ignoreCase, wholeLine).find(s)
		if m == null then return null
		return m.fields
	end function
	// span(s, pattern) -> the matched text, or null
	span = function(s, pattern, ignoreCase=false, wholeLine=false)
		m = Pattern.Make(pattern, ignoreCase, wholeLine).find(s)
		if m == null then return null
		return s[m.start:m.stop]
	end function

	assertEqual parsePattern("a{x}b"), [{"lit":"a"}, {"field":"x"}, {"lit":"b"}]
	assertEqual parsePattern("{{a}}{}"), [{"lit":"{a}"}, {"field":""}]
	assertEqual parsePattern("a{b"), "unclosed { in pattern"
	assertEqual parsePattern("a{b{c}"), "unclosed { in pattern"
	assertEqual parsePattern("a}b"), [{"lit":"a}b"}]
	assertEqual Pattern.Make("a{b"), "unclosed { in pattern"

	// plain text, unanchored
	assertEqual span("xfooy", "foo"), "foo"
	assertEqual span("xfoy", "foo"), null
	assertEqual span("abc", ""), ""
	assertEqual span("xfoo1.txt.bak", "foo{}.txt"), "foo1.txt"
	// fields at the ends extend to the ends
	assertEqual fieldsOf("say foo now", "{pre}foo{post}"), {"pre":"say ", "post":" now"}
	assertEqual fieldsOf("a.b.c", "{name}.{ext}"), {"name":"a", "ext":"b.c"}
	assertEqual fieldsOf("Give me a treat", "{verb} me a {noun}"), {"verb":"Give", "noun":"treat"}
	assertEqual fieldsOf("Lend me a book", "Give me a {noun}"), null
	// middle fields are as short as possible
	assertEqual fieldsOf("<b>x</b><b>y</b>", "<b>{t}</b>"), {"t":"x"}
	// adjacent fields: the first gets nothing
	assertEqual fieldsOf("abc", "{a}{b}"), {"a":"", "b":"abc"}
	// unnamed fields aren't captured
	assertEqual fieldsOf("a=1", "{}={v}"), {"v":"1"}
	// repeated names must match the same text
	assertEqual fieldsOf("say the the end", "{w} {w}"), {"w":"the"}
	assertEqual span("say the the end", "{w} {w} "), "the the "
	assertEqual fieldsOf("a b c", "{w} {w}"), null
	assertEqual fieldsOf("x-y-x", "{a}-{b}-{a}"), {"a":"x", "b":"y"}
	assertEqual fieldsOf("abab", "{w}{w}"), {"w":"ab"}
	// (but a field used once may be empty)
	assertEqual fieldsOf("x=", "{k}={v}"), {"k":"x", "v":""}
	assertEqual fieldsOf("foo", "{pre}foo"), {"pre":""}
	// literal braces
	assertEqual span("f{x} = 1", "{{x}}"), "{x}"
	// ignoring case
	assertEqual span("Hello World", "WORLD"), null
	assertEqual span("Hello World", "WORLD", true), "World"
	assertEqual fieldsOf("Foo bar FOO", "{w} bar {w}", true), {"w":"Foo"}
	// whole line
	assertEqual span("foo.txt", "foo{}", false, true), "foo.txt"
	assertEqual span("xfoo.txt", "foo{}", false, true), null
	assertEqual span("foo.txt.bak", "{}.txt", false, true), null
	assertEqual fieldsOf("a.txt.txt", "{x}.txt", false, true), {"x":"a.txt"}
	assertEqual span("", "", false, true), ""
	assertEqual span("x", "", false, true), null

	// findAll and replace
	p = Pattern.Make("<{t}>")
	assertEqual p.findAll("<a> and <b>").len, 2
	assertEqual p.replace("<a> and <b>", "[{t}]"), "[a] and [b]"
	assertEqual p.replace("<a> and <b>", "[{t}]", 1), "[a] and <b>"
	assertEqual p.replace("no tags", "[{t}]"), "no tags"
	assertEqual Pattern.Make("o").replace("foo", "0"), "f00"
	assertEqual Pattern.Make("").replace("ab", "-"), "-a-b-"
	assertEqual Pattern.Make("{a},{b}").replace("x,y", "{b},{a}"), "y,x"
	assertEqual Pattern.Make("cat", true).replace("Cat cAt", "dog"), "dog dog"

	// fill
	assertEqual fill("{a}-{b}", {"a":"1", "b":"2"}), "1-2"
	assertEqual fill("{{a}} {a}", {"a":"x"}), "{a} x"
	assertEqual fill("{nope} {", {}), "{nope} {"
	assertEqual fill("}} }", {}), "} }"

	if errorCount == 0 then
		print "All tests passed."
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then runUnitTests
