// Replace matches of a pattern with a filled-in template.
// Usage: `replace [-1iwx] pattern template [file ...]`
//   -1: replace only the first match on each line
//   -i: ignore case
//   -w: write the result back to each file, instead of to stdout
//   -x: the pattern must match the whole line
// The pattern is text with {fields}, as described in .pattern.ms, and
// the template is filled in from each match: {name} becomes the text
// that field matched.  Lines with no match are passed through as they
// are.  For example:
//   `replace 'colour' 'color' notes.txt`
//   `replace -x '{last}, {first}' '{first} {last}' names.txt`
// With no files, or a file named `-`, reads stdin.  With -w, files are
// required, and each is rewritten only if something in it changed.

USAGE = "replace [-1iwx] pattern template [file ...]"

import ".fileUtil"; for kv in locals[".fileUtil"]; locals[kv.key] = @kv.value; end for
import ".pattern"; for kv in locals[".pattern"]; locals[kv.key] = @kv.value; end for

replaceLines = function(lines, pat, template, limit=null)
	"Return a copy of lines, with matches of pat replaced by the filled template."
	result = []
	for line in lines
		result.push pat.replace(line, template, limit)
	end for
	return result
end function

main = function(args, ctx)
	"Write each file (or stdin) with matches replaced, to stdout or back to the file."
	opts = parseOptions(args, "1iwx", USAGE)
	if opts == null then return 2
	if opts.args.len < 2 then
		if opts.args then printErr "replace: missing template" else printErr "replace: missing pattern"
		printErr "usage: " + USAGE
		return 2
	end if
	pat = Pattern.Make(opts.args[0], opts.i, opts.x)
	if pat isa string then
		printErr "replace: " + pat
		return 2
	end if
	template = opts.args[1]
	limit = null
	if opts["1"] then limit = 1
	paths = opts.args[2:]
	if opts.w then
		if not paths then
			printErr "replace: -w needs a file to write back to"
			return 2
		end if
		if paths.indexOf("-") != null then
			printErr "replace: -w can't write back to stdin"
			return 2
		end if
	else if not paths then
		paths = ["-"]
	end if
	status = 0
	for path in paths
		lines = inputLines(path, ctx.stdin)
		if lines isa string then
			printErr "replace: " + path + ": " + lines
			status = 1
			continue
		end if
		result = replaceLines(lines, pat, template, limit)
		if not opts.w then
			for line in result
				print line
			end for
		else if result != lines then
			err = ctx.shell.writeLines(path, result)
			if err then
				printErr "replace: " + path + ": " + err
				status = 1
			end if
		end if
	end for
	return status
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: replace"

	Pattern = outer.Pattern
	replaceLines = @outer.replaceLines

	errorCount = 0
	assertEqual = function(actual, expected, note="")
		"Report a test failure if actual does not equal expected."
		if actual != expected then
			if note then note = " (" + note + ")"
			print "Unit test failure" + note + ": expected " + expected + ", got " + actual
			outer.errorCount = errorCount + 1
		end if
	end function

	lines = ["Smith, Jo", "no comma here", "a, b, c"]
	assertEqual replaceLines(lines, Pattern.Make(", "), "; "), ["Smith; Jo", "no comma here", "a; b; c"]
	assertEqual replaceLines(lines, Pattern.Make(", "), "; ", 1), ["Smith; Jo", "no comma here", "a; b, c"]
	assertEqual replaceLines(lines, Pattern.Make("{last}, {first}", false, true), "{first} {last}"),
		["Jo Smith", "no comma here", "b, c a"]
	assertEqual replaceLines(["Cat cat"], Pattern.Make("CAT", true), "dog"), ["dog dog"]

	if errorCount == 0 then
		print "All tests passed."
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then runUnitTests
