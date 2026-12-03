// Print the last lines of files.
// Usage: `tail [-n count] [file ...]`
//   -n count: print the last count lines (default 10); with a count
//             starting with +, such as `-n +3`, print from line 3 on
// `tail -5` is short for `tail -n 5`.  With no files, or a file named `-`,
// reads stdin.  With more than one file, each starts with a header line.

USAGE = "tail [-n count] [file ...]"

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

lastLines = function(lines, countStr)
	"Return the last lines given by countStr: N (or -N) for the last N, or +N to start at line N."
	n = abs(val(countStr))
	if countStr[0] == "+" then
		if n < 1 then n = 1
		return lines[n-1:]
	end if
	if n == 0 then return []
	if n >= lines.len then return lines
	return lines[-n:]
end function

main = function(args, ctx)
	"Print the last lines of each file (or stdin)."
	if args and args[0].len > 1 and (args[0][0] == "-" or args[0][0] == "+") and isCount(args[0]) and args[0][1] != "-" then
		// (old-style "tail -5" or "tail +5")
		n = args[0]
		if n[0] == "-" then n = n[1:]
		args = ["-n", n] + args[1:]
	end if
	opts = parseOptions(args, "n:", USAGE)
	if opts == null then return 2
	countStr = "10"
	if opts.n != null then
		if not isCount(opts.n) then
			printErr "tail: invalid number of lines: '" + opts.n + "'"
			return 2
		end if
		countStr = opts.n
	end if
	paths = opts.args
	if not paths then paths = ["-"]
	status = 0
	needBlank = false
	for path in paths
		lines = inputLines(path, ctx.stdin)
		if lines isa string then
			printErr "tail: " + path + ": " + lines
			status = 1
			continue
		end if
		if paths.len > 1 then
			if needBlank then print
			print "==> " + path + " <=="
			needBlank = true
		end if
		for line in lastLines(lines, countStr)
			print line
		end for
	end for
	return status
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: tail"

	errorCount = 0
	assertEqual = function(actual, expected, note="")
		"Report a test failure if actual does not equal expected."
		if actual != expected then
			if note then note = " (" + note + ")"
			print "Unit test failure" + note + ": expected " + expected + ", got " + actual
			outer.errorCount = errorCount + 1
		end if
	end function

	abc = ["a", "b", "c"]
	assertEqual lastLines(abc, "2"), ["b", "c"]
	assertEqual lastLines(abc, "-2"), ["b", "c"]
	assertEqual lastLines(abc, "5"), abc
	assertEqual lastLines(abc, "0"), []
	assertEqual lastLines(abc, "+2"), ["b", "c"]
	assertEqual lastLines(abc, "+1"), abc
	assertEqual lastLines(abc, "+0"), abc
	assertEqual lastLines(abc, "+4"), []
	assertEqual lastLines([], "3"), []

	if errorCount == 0 then
		print "All tests passed."
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then runUnitTests
