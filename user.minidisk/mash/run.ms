// Run a MiniScript program.
// Usage: `run [file]`
// Passes straight through to Mini Micro's `run` function: with a file, it
// loads that file (adding .ms if needed) as the current program, and with
// none, it runs the current program.  The program replaces mash; when it
// ends, Mini Micro starts mash again, as its shell.  Requires Mini Micro.

USAGE = "run [file]"

main = function(args, ctx)
	"Run the given file, or the current program."
	opts = parseOptions(args, "", USAGE)
	if opts == null then return 2
	if opts.args.len > 1 then
		printErr "run: too many arguments"
		printErr "usage: " + USAGE
		return 2
	end if
	if not globals.hasIndex("run") then
		printErr "run: requires Mini Micro"
		return 1
	end if
	if opts.args then globals.run opts.args[0] else globals.run
	return 0
end function
