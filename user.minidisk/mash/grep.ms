// Print lines that match a pattern.
// Usage: `grep [-cilnvx] [-o template] pattern [file ...]`
//   -c: print only a count of matching lines
//   -i: ignore case
//   -l: print only the names of files with a matching line
//   -n: put the line number before each line
//   -v: select lines that do NOT match
//   -x: the pattern must match the whole line
//   -o template: instead of the line, print the template, filled in from
//       each match (one output line per match)
// The pattern is text with {fields}, as described in .pattern.ms: a
// field matches any run of characters, and {name} captures that text
// for use in the template.  For example:
//   `grep 'foo{}.txt' list`            lines containing foo, then .txt
//   `grep -o '{v}: {n}' '{n} = {v}' f`  show each assignment backwards
// With no files, or a file named `-`, reads stdin.  With more than one
// file, each line starts with its file name.  Exit status is 0 if any
// line was selected, 1 if none, or 2 on an error.

USAGE = "grep [-cilnvx] [-o template] pattern [file ...]"

import ".fileUtil"; for kv in locals[".fileUtil"]; locals[kv.key] = @kv.value; end for
import ".pattern"; for kv in locals[".pattern"]; locals[kv.key] = @kv.value; end for

// Return the output lines for one input, given the parsed options;
// count gets the number of selected lines (as count[0]).
grepLines = function(lines, pat, opts, prefix, count)
	"Return the output lines for the selected lines of one input."
	out = []
	for i in lines.indexes
		line = lines[i]
		if opts.o != null and not opts.v then
			found = pat.findAll(line)
		else
			found = pat.matches(line)
		end if
		if (not found) == (not opts.v) then continue
		count[0] += 1
		if opts.c or opts.l then continue
		pre = prefix
		if opts.n then pre += (i + 1) + ":"
		if opts.o != null then
			for m in found
				out.push pre + fill(opts.o, m.fields)
			end for
		else
			out.push pre + line
		end if
	end for
	return out
end function

main = function(args, ctx)
	"Print the lines of each file (or stdin) that match the pattern."
	opts = parseOptions(args, "cilnvxo:", USAGE)
	if opts == null then return 2
	if not opts.args then
		printErr "grep: missing pattern"
		printErr "usage: " + USAGE
		return 2
	end if
	if opts.o != null and opts.v then
		printErr "grep: -o can't be used with -v"
		return 2
	end if
	pat = Pattern.Make(opts.args[0], opts.i, opts.x)
	if pat isa string then
		printErr "grep: " + pat
		return 2
	end if
	paths = opts.args[1:]
	if not paths then paths = ["-"]
	anyError = false
	anySelected = false
	for path in paths
		lines = inputLines(path, ctx.stdin)
		if lines isa string then
			printErr "grep: " + path + ": " + lines
			anyError = true
			continue
		end if
		prefix = ""
		if paths.len > 1 then prefix = path + ":"
		count = [0]
		for line in grepLines(lines, pat, opts, prefix, count)
			print line
		end for
		if count[0] then anySelected = true
		if opts.l then
			if count[0] then print path
		else if opts.c then
			print prefix + count[0]
		end if
	end for
	if anyError then return 2
	if anySelected then return 0
	return 1
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: grep"

	Pattern = outer.Pattern
	grepLines = @outer.grepLines

	errorCount = 0
	assertEqual = function(actual, expected, note="")
		"Report a test failure if actual does not equal expected."
		if actual != expected then
			if note then note = " (" + note + ")"
			print "Unit test failure" + note + ": expected " + expected + ", got " + actual
			outer.errorCount = errorCount + 1
		end if
	end function

	lines = ["x = 1", "# note", "y = 22"]
	opts = {"c":0, "i":0, "l":0, "n":0, "v":0, "x":0, "o":null}
	run = function(pattern, opts, prefix="")
		count = [0]
		out = grepLines(lines, Pattern.Make(pattern, opts.i, opts.x), opts, prefix, count)
		return [out, count[0]]
	end function

	assertEqual run(" = ", opts), [["x = 1", "y = 22"], 2]
	assertEqual run("z", opts), [[], 0]
	assertEqual run(" = ", opts, "f:"), [["f:x = 1", "f:y = 22"], 2]
	opts.n = 1
	assertEqual run("#", opts), [["2:# note"], 1]
	opts.n = 0
	opts.v = 1
	assertEqual run(" = ", opts), [["# note"], 1]
	opts.v = 0
	opts.o = "{v}: {k}"
	assertEqual run("{k} = {v}", opts), [["1: x", "22: y"], 2]
	opts.o = "<{d}>"
	assertEqual run("{d}2", opts), [["<y = >", "<>"], 1]
	opts.o = null
	opts.c = 1
	assertEqual run("=", opts), [[], 2]
	opts.c = 0
	opts.x = 1
	assertEqual run("# note", opts), [["# note"], 1]
	assertEqual run("note", opts), [[], 0]
	opts.x = 0
	opts.i = 1
	assertEqual run("X =", opts), [["x = 1"], 1]

	if errorCount == 0 then
		print "All tests passed."
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then runUnitTests
