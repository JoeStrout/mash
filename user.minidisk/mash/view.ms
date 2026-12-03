// View files: pictures, text, or sounds.
// Usage: `view file ...`
// Passes each file, one at a time, to Mini Micro's `view` function, which
// shows a picture (png, jpg), pages through a text file (txt, ms, md,
// json, grfon, tsv), or plays a sound (wav, ogg).  Requires Mini Micro.

USAGE = "view file ..."

main = function(args, ctx)
	"View each given file."
	opts = parseOptions(args, "", USAGE)
	if opts == null then return 2
	if not opts.args then
		printErr "view: missing operand"
		printErr "usage: " + USAGE
		return 2
	end if
	if not globals.hasIndex("view") then
		printErr "view: requires Mini Micro"
		return 1
	end if
	status = 0
	for path in opts.args
		info = file.info(path)
		if info == null then
			printErr "view: " + path + ": No such file or directory"
			status = 1
		else if info.isDirectory then
			printErr "view: " + path + ": Is a directory"
			status = 1
		else
			globals.view path
		end if
	end for
	return status
end function
