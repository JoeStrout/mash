// Sort lines of text.
// Usage: `sort [-fnru] [file ...]`
//   -f: fold case (ignore the difference between upper and lower case)
//   -n: numeric: compare by the number at the start of each line
//   -r: reverse the order
//   -u: unique: output only the first of each run of equal lines
// Lines are compared by character code (so "B" sorts before "a").  Lines
// that are equal under -f or -n are compared as plain text to break the
// tie.  With no files, or a file named `-`, reads stdin; with several
// files, sorts all their lines together.

USAGE = "sort [-fnru] [file ...]"

import ".fileUtil"; for kv in locals[".fileUtil"]; locals[kv.key] = @kv.value; end for

leadingNumber = function(s)
	"Return the number at the start of s (after any blanks), or 0 if none."
	i = 0
	while i < s.len and (s[i] == " " or s[i] == char(9))
		i += 1
	end while
	start = i
	if i < s.len and s[i] == "-" then i += 1
	digitsStart = i
	while i < s.len and s[i] >= "0" and s[i] <= "9"
		i += 1
	end while
	if i < s.len and s[i] == "." then
		i += 1
		while i < s.len and s[i] >= "0" and s[i] <= "9"
			i += 1
		end while
	end if
	if i == digitsStart or s[digitsStart:i] == "." then return 0
	return val(s[start:i])
end function

sortLines = function(lines, keyFunc=null)
	"Return a sorted copy of lines, by keyFunc(line) if given, breaking ties by the line itself."
	if @keyFunc == null then
		result = lines[:]
		result.sort
		return result
	end if
	entries = []
	for line in lines
		entries.push {"key": keyFunc(line), "line": line}
	end for
	entries.sort "key"
	// sort each run of equal keys by the line itself
	result = []
	i = 0
	while i < entries.len
		j = i + 1
		while j < entries.len and entries[j].key == entries[i].key
			j += 1
		end while
		run = []
		for k in range(i, j-1)
			run.push entries[k].line
		end for
		run.sort
		result += run
		i = j
	end while
	return result
end function

uniqueLines = function(lines, keyFunc=null)
	"Return lines without any line whose key equals the one before it."
	result = []
	prevKey = null
	for line in lines
		if @keyFunc == null then key = line else key = keyFunc(line)
		if result and key == prevKey then continue
		result.push line
		prevKey = key
	end for
	return result
end function

main = function(args, ctx)
	"Sort the lines of the given files (or stdin)."
	opts = parseOptions(args, "fnru", USAGE)
	if opts == null then return 2
	keyFunc = null
	if opts.n then
		keyFunc = @leadingNumber
	else if opts.f then
		keyFunc = function(s); return s.lower; end function
	end if
	paths = opts.args
	if not paths then paths = ["-"]
	lines = []
	for path in paths
		more = inputLines(path, ctx.stdin)
		if more isa string then
			printErr "sort: " + path + ": " + more
			return 1
		end if
		lines += more
	end for
	lines = sortLines(lines, @keyFunc)
	if opts.r then
		reversed = []
		for i in range(lines.len - 1, 0, -1)
			reversed.push lines[i]
		end for
		lines = reversed
	end if
	if opts.u then lines = uniqueLines(lines, @keyFunc)
	for line in lines
		print line
	end for
	return 0
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: sort"

	errorCount = 0
	assertEqual = function(actual, expected, note="")
		"Report a test failure if actual does not equal expected."
		if actual != expected then
			if note then note = " (" + note + ")"
			print "Unit test failure" + note + ": expected " + expected + ", got " + actual
			outer.errorCount = errorCount + 1
		end if
	end function

	assertEqual leadingNumber("42 apples"), 42
	assertEqual leadingNumber("  -3.5x"), -3.5
	assertEqual leadingNumber("7."), 7
	assertEqual leadingNumber(".5"), 0.5
	assertEqual leadingNumber("abc"), 0
	assertEqual leadingNumber("-"), 0
	assertEqual leadingNumber("."), 0
	assertEqual leadingNumber(""), 0

	assertEqual sortLines(["b", "a", "B"]), ["B", "a", "b"]
	lower = function(s); return s.lower; end function
	assertEqual sortLines(["b", "a", "B"], @lower), ["a", "B", "b"]
	assertEqual sortLines(["10 x", "9", "x", "10 a", "-1"], @leadingNumber), ["-1", "x", "9", "10 a", "10 x"]

	assertEqual uniqueLines(["a", "a", "b", "a"]), ["a", "b", "a"]
	assertEqual uniqueLines(["a", "A", "b"], @lower), ["a", "b"]
	assertEqual uniqueLines([]), []

	if errorCount == 0 then
		print "All tests passed."
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then runUnitTests
