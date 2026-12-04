// Show text one screenful at a time.
// Usage: `more [file ...]`
// In Mini Micro, this uses the standard `pageThrough` function: after each
// screenful, press space or Return for the next, or `q` (or Escape) to
// quit.  Lines longer than the screen is wide are cut off.  Outside Mini
// Micro, press Return for the next screenful, or type `q` and Return.
// With no files, or a file named `-`, reads stdin, e.g. `grep x *.ms | more`.
// With more than one file, each starts with a header.  When output is not
// going to the screen, `more` just copies its input, like `cat`.

USAGE = "more [file ...]"

import ".fileUtil"; for kv in locals[".fileUtil"]; locals[kv.key] = @kv.value; end for

// (Outside Mini Micro, we assume an 80x24 terminal.)
COLUMNS = 80
ROWS = 24

rowsFor = function(line, columns)
	"Return how many screen rows a line takes up, when long lines wrap."
	if line.len <= columns then return 1
	return ceil(line.len / columns)
end function

promptText = function(shown, total)
	"Return the prompt to show after the first shown lines of total."
	return "--More--(" + floor(shown * 100 / total) + "%)"
end function

// Ask what to do next: "page" or "quit".
askConsole = function(prompt)
	"Show the prompt, and read a line of input."
	s = input(prompt + " ")
	if s == null then return "quit"	// (end of input)
	s = s.replace(" ", "").lower
	if s == "q" or s == "quit" then return "quit"
	return "page"
end function

pageConsole = function(lines, columns, rows, ask, show)
	"Show lines (with show(line)) a screenful at a time, calling ask(prompt) between screens."
	avail = rows - 1	// leave the bottom row for the prompt
	i = 0
	while i < lines.len
		// Print as many lines as fit; always at least one.
		used = 0
		while i < lines.len
			r = rowsFor(lines[i], columns)
			if used > 0 and used + r > avail then break
			show lines[i]
			used += r
			i += 1
		end while
		if i >= lines.len then break
		if ask(promptText(i, lines.len)) == "quit" then break
	end while
end function

main = function(args, ctx)
	"Page through each file (or stdin)."
	opts = parseOptions(args, "", USAGE)
	if opts == null then return 2
	paths = opts.args
	if not paths then paths = ["-"]
	all = []
	status = 0
	for path in paths
		lines = inputLines(path, ctx.stdin)
		if lines isa string then
			printErr "more: " + path + ": " + lines
			status = 1
			continue
		end if
		if paths.len > 1 then
			all += ["::::::::::::::", path, "::::::::::::::"]
		end if
		all += lines
	end for
	if not ctx.stdoutIsTerminal then
		for line in all
			print line
		end for
		return status
	end if
	if globals.hasIndex("pageThrough") then
		globals.pageThrough all
	else
		pageConsole all, COLUMNS, ROWS, @askConsole, @print
	end if
	return status
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: more"

	errorCount = 0
	assertEqual = function(actual, expected, note="")
		"Report a test failure if actual does not equal expected."
		if actual != expected then
			if note then note = " (" + note + ")"
			print "Unit test failure" + note + ": expected " + expected + ", got " + actual
			outer.errorCount = errorCount + 1
		end if
	end function

	assertEqual rowsFor("", 10), 1
	assertEqual rowsFor("x" * 10, 10), 1
	assertEqual rowsFor("x" * 11, 10), 2
	assertEqual rowsFor("x" * 30, 10), 3

	assertEqual promptText(1, 3), "--More--(33%)"
	assertEqual promptText(5, 10), "--More--(50%)"

	// Run pageConsole with a fake print and fake answers, and return a
	// transcript of what was printed and asked.
	transcript = function(lines, columns, rows, answers)
		log = []
		show = function(s); log.push s; end function
		ask = function(prompt)
			log.push "[" + prompt + "]"
			if not answers then return "quit"
			return answers.pull
		end function
		pageConsole lines, columns, rows, @ask, @show
		return log
	end function

	nums = []
	for i in range(1, 10); nums.push str(i); end for

	// Everything fits: no prompt at all.
	assertEqual transcript(nums[:4], 10, 5, []), ["1", "2", "3", "4"]
	// A screen of 5 rows shows 4 lines, then asks.
	assertEqual transcript(nums, 10, 5, ["page", "quit"]),
		["1", "2", "3", "4", "[--More--(40%)]", "5", "6", "7", "8",
		"[--More--(80%)]"]
	assertEqual transcript(nums, 10, 5, ["page", "page"]),
		["1", "2", "3", "4", "[--More--(40%)]", "5", "6", "7", "8",
		"[--More--(80%)]", "9", "10"]
	// Long lines take more rows; a line taller than the screen still shows.
	long = "x" * 25
	assertEqual transcript(["a", long, "b", "c"], 10, 5, ["page"]),
		["a", long, "[--More--(50%)]", "b", "c"]
	assertEqual transcript(["x" * 99, "b"], 10, 5, ["page"]),
		["x" * 99, "[--More--(50%)]", "b"]

	if errorCount == 0 then
		print "All tests passed."
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then runUnitTests
