// Remove files and directories.
// Usage: rm [-rf] path ...
//   -r: remove directories and everything in them (-R works too)
//   -f: ignore paths that don't exist, and don't complain about
//       missing operands
// For safety, rm refuses to remove ".", "..", "/", or a disk root
// such as /usr.

USAGE = "rm [-rf] path ..."

import ".fileUtil"; for kv in locals[".fileUtil"]; locals[kv.key] = @kv.value; end for

refusalReason = function(path, curDir)
	"Return why path must not be removed, or null if it's OK to remove."
	name = path
	while name.len > 1 and name[-1] == "/"
		name = name[:-1]
	end while
	name = name.split("/")[-1]
	if name == "." or name == ".." then return "refusing to remove '.' or '..'"
	if absPath(path, curDir).split("/").len <= 2 then return "refusing to remove a disk root"
	return null
end function

deleteOne = function(path)
	"Delete a file or empty directory; return an error message, or null on success."
	r = file.delete(path)
	if file.info(path) == null then return null
	return errorText(r, "could not remove")
end function

removeTree = function(path)
	"Remove path and everything in it, reporting errors; return whether all went well."
	info = file.info(path)
	ok = true
	if info isa map and info.isDirectory then
		names = file.children(path)
		if names isa list then
			for name in names
				if not removeTree(file.child(path, name)) then ok = false
			end for
		end if
	end if
	if not ok then return false	// (the directory can't be empty, so don't try)
	err = deleteOne(path)
	if err then
		printErr "rm: " + path + ": " + err
		return false
	end if
	return true
end function

main = function(args, ctx)
	"Remove each given path."
	opts = parseOptions(args, "rRf", USAGE)
	if opts == null then return 2
	recursive = opts.r or opts.R
	if not opts.args then
		if opts.f then return 0
		printErr "rm: missing operand"
		printErr "usage: " + USAGE
		return 2
	end if
	status = 0
	for path in opts.args
		info = file.info(path)
		if info == null then
			if not opts.f then
				printErr "rm: " + path + ": No such file or directory"
				status = 1
			end if
			continue
		end if
		reason = refusalReason(path, file.curdir)
		if reason then
			printErr "rm: " + path + ": " + reason
			status = 1
		else if info.isDirectory and not recursive then
			printErr "rm: " + path + ": is a directory (use -r)"
			status = 1
		else if not removeTree(path) then
			status = 1
		end if
	end for
	return status
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: rm"

	errorCount = 0
	assertEqual = function(actual, expected, note="")
		"Report a test failure if actual does not equal expected."
		if actual != expected then
			if note then note = " (" + note + ")"
			print "Unit test failure" + note + ": expected " + expected + ", got " + actual
			outer.errorCount = errorCount + 1
		end if
	end function

	assertEqual refusalReason("a.txt", "/usr"), null
	assertEqual refusalReason("/usr/sub", "/"), null
	assertEqual refusalReason(".", "/usr/x"), "refusing to remove '.' or '..'"
	assertEqual refusalReason("sub/..", "/usr"), "refusing to remove '.' or '..'"
	assertEqual refusalReason("sub/./", "/usr"), "refusing to remove '.' or '..'"
	assertEqual refusalReason("/", "/usr"), "refusing to remove a disk root"
	assertEqual refusalReason("/usr", "/sys"), "refusing to remove a disk root"
	assertEqual refusalReason("../sys", "/usr"), "refusing to remove a disk root"
	assertEqual refusalReason("/usr/", "/usr"), "refusing to remove a disk root"

	if errorCount == 0 then
		print "All tests passed.  Huzzah!"
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then runUnitTests
