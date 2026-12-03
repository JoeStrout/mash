// Edit a MiniScript program in the Mini Micro code editor.
// Usage: `edit [file]`
// Passes straight through to Mini Micro's `edit` function: with a file, it
// loads that file (adding .ms if needed) as the current program, and with
// none, it edits the current program.  Requires Mini Micro.

USAGE = "edit [file]"

main = function(args, ctx)
	"Open the code editor on the given file, or on the current program."
	opts = parseOptions(args, "", USAGE)
	if opts == null then return 2
	if opts.args.len > 1 then
		printErr "edit: too many arguments"
		printErr "usage: " + USAGE
		return 2
	end if
	if not globals.hasIndex("edit") then
		printErr "edit: requires Mini Micro"
		return 1
	end if
	if opts.args then globals.edit opts.args[0] else globals.edit
	return 0
end function
