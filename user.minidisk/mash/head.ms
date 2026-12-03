// Print the first lines of files.
// Usage: `head [-n count] [file ...]`
//   -n count: print the first count lines (default 10); with a negative
//             count, such as `-n -3`, print all but the last 3 lines
// `head -5` is short for `head -n 5`.  With no files, or a file named `-`,
// reads stdin.  With more than one file, each starts with a header line.

USAGE = "head [-n count] [file ...]"

import ".fileUtil"; for kv in locals[".fileUtil"]; locals[kv.key] = @kv.value; end for

isCount = function(s)
	"Return whether s is a whole number, optionally signed."
	if s.len > 0 and (s[0] == "-" or s[0] == "+") then s = s[1:]
	if s == "" then return false
	for c in s
		if c < "0" or c > "9" then return false
	end for
	return true
end function

firstLines = function(lines, count)
	"Return the first count lines, or for a negative count, all but the last -count."
	if count < 0 then
		count = lines.len + count
		if count < 0 then count = 0
	end if
	return lines[:count]
end function

main = function(args, ctx)
	"Print the first lines of each file (or stdin)."
	if args and args[0].len > 1 and args[0][0] == "-" and isCount(args[0][1:]) and args[0][1] != "-" then
		args = ["-n", args[0][1:]] + args[1:]	// (old-style "head -5")
	end if
	opts = parseOptions(args, "n:", USAGE)
	if opts == null then return 2
	count = 10
	if opts.n != null then
		if not isCount(opts.n) then
			printErr "head: invalid number of lines: '" + opts.n + "'"
			return 2
		end if
		count = val(opts.n)
	end if
	paths = opts.args
	if not paths then paths = ["-"]
	status = 0
	needBlank = false
	for path in paths
		lines = inputLines(path, ctx.stdin)
		if lines isa string then
			printErr "head: " + path + ": " + lines
			status = 1
			continue
		end if
		if paths.len > 1 then
			if needBlank then print
			print "==> " + path + " <=="
			needBlank = true
		end if
		for line in firstLines(lines, count)
			print line
		end for
	end for
	return status
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: head"

	errorCount = 0
	assertEqual = function(actual, expected, note="")
		"Report a test failure if actual does not equal expected."
		if actual != expected then
			if note then note = " (" + note + ")"
			print "Unit test failure" + note + ": expected " + expected + ", got " + actual
			outer.errorCount = errorCount + 1
		end if
	end function

	assertEqual isCount("12"), true
	assertEqual isCount("-3"), true
	assertEqual isCount("+3"), true
	assertEqual isCount("-"), false
	assertEqual isCount("1x"), false
	assertEqual isCount(""), false

	abc = ["a", "b", "c"]
	assertEqual firstLines(abc, 2), ["a", "b"]
	assertEqual firstLines(abc, 5), abc
	assertEqual firstLines(abc, 0), []
	assertEqual firstLines(abc, -1), ["a", "b"]
	assertEqual firstLines(abc, -5), []

	if errorCount == 0 then
		print "All tests passed."
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then runUnitTests
