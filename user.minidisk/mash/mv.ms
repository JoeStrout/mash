// Move (rename) files and directories.
// Usage: mv [-n] source dest
//        mv [-n] source ... dir
//   -n: never overwrite: skip any source whose destination already exists
// If dest is an existing directory, each source is moved into it, under
// the same name.  An existing file at the destination is replaced,
// unless -n is given.

USAGE = "mv [-n] source ... dest"

import ".fileUtil"; for kv in locals[".fileUtil"]; locals[kv.key] = @kv.value; end for

moveOne = function(src, dest, curDir, noClobber=false)
	"Move src to dest; return an error message, or null on success (or when skipped)."
	srcIsDir = isDir(src)
	if absPath(src, curDir) == absPath(dest, curDir) then
		return "source and destination are the same"
	end if
	if srcIsDir and isWithin(dest, src, curDir) then
		return "cannot move a directory into itself"
	end if
	if noClobber and file.info(dest) != null then return null
	if isDir(dest) then return "cannot overwrite directory " + dest
	if file.info(dest) != null then
		if srcIsDir then return "cannot overwrite non-directory " + dest
		file.delete dest
		if file.info(dest) != null then return "cannot replace " + dest
	end if
	r = file.move(src, dest)
	if file.info(dest) != null and file.info(src) == null then return null
	return errorText(r, "could not move to " + dest)
end function

main = function(args, ctx)
	"Move each source to the destination."
	opts = parseOptions(args, "n", USAGE)
	if opts == null then return 2
	if opts.args.len < 2 then
		if opts.args then printErr "mv: missing destination" else printErr "mv: missing operand"
		printErr "usage: " + USAGE
		return 2
	end if
	dest = opts.args[-1]
	sources = opts.args[:-1]
	destIsDir = isDir(dest)
	if sources.len > 1 and not destIsDir then
		printErr "mv: " + dest + ": not a directory"
		return 1
	end if
	curDir = file.curdir
	status = 0
	for src in sources
		if file.info(src) == null then
			err = "No such file or directory"
		else
			if destIsDir then target = joinPath(dest, baseName(src)) else target = dest
			err = moveOne(src, target, curDir, opts.n)
		end if
		if err then
			printErr "mv: " + src + ": " + err
			status = 1
		end if
	end for
	return status
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: mv"

	errorCount = 0
	assertEqual = function(actual, expected, note="")
		"Report a test failure if actual does not equal expected."
		if actual != expected then
			if note then note = " (" + note + ")"
			print "Unit test failure" + note + ": expected " + expected + ", got " + actual
			outer.errorCount = errorCount + 1
		end if
	end function

	assertEqual moveOne("x", "./x", "/usr"), "source and destination are the same"

	if errorCount == 0 then
		print "All tests passed.  Huzzah!"
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then runUnitTests
