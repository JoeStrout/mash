// Count lines, words, and characters.
// Usage: `wc [-lwc] [file ...]`
//   -l: count lines
//   -w: count words (runs of characters other than spaces and tabs)
//   -c: count characters, including the line break after each line
// With none of -l, -w, -c, prints all three (in that order).  With no
// files, or a file named `-`, reads stdin.  With more than one file, also
// prints a total.

USAGE = "wc [-lwc] [file ...]"

import ".fileUtil"; for kv in locals[".fileUtil"]; locals[kv.key] = @kv.value; end for

counts = function(lines)
	"Return [lines, words, characters] for the given lines."
	words = 0
	chars = 0
	for line in lines
		chars += line.len + 1
		inWord = false
		for c in line
			if c == " " or c == char(9) then
				inWord = false
			else if not inWord then
				words += 1
				inWord = true
			end if
		end for
	end for
	return [lines.len, words, chars]
end function

main = function(args, ctx)
	"Print counts for each file (or stdin)."
	opts = parseOptions(args, "lwc", USAGE)
	if opts == null then return 2
	show = [opts.l, opts.w, opts.c]
	if not (opts.l or opts.w or opts.c) then show = [1, 1, 1]
	paths = opts.args
	named = (paths.len > 0)
	if not named then paths = ["-"]
	status = 0
	rows = []	// each [counts, name]
	total = [0, 0, 0]
	for path in paths
		lines = inputLines(path, ctx.stdin)
		if lines isa string then
			printErr "wc: " + path + ": " + lines
			status = 1
			continue
		end if
		c = counts(lines)
		for i in range(0, 2)
			total[i] += c[i]
		end for
		if named then name = path else name = ""
		rows.push [c, name]
	end for
	if paths.len > 1 then rows.push [total, "total"]
	// right-align the counts, in columns as wide as the largest
	width = 1
	for row in rows
		for n in row[0]
			if str(n).len > width then width = str(n).len
		end for
	end for
	for row in rows
		parts = []
		for i in range(0, 2)
			if show[i] then parts.push (" " * width + str(row[0][i]))[-width:]
		end for
		if row[1] then parts.push row[1]
		print parts.join(" ")
	end for
	return status
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: wc"

	errorCount = 0
	assertEqual = function(actual, expected, note="")
		"Report a test failure if actual does not equal expected."
		if actual != expected then
			if note then note = " (" + note + ")"
			print "Unit test failure" + note + ": expected " + expected + ", got " + actual
			outer.errorCount = errorCount + 1
		end if
	end function

	assertEqual counts([]), [0, 0, 0]
	assertEqual counts([""]), [1, 0, 1]
	assertEqual counts(["hello world", "  two" + char(9) + "words  "]), [2, 4, 26]

	if errorCount == 0 then
		print "All tests passed."
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then runUnitTests
