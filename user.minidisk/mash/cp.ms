// Copy files and directories.
// Usage: `cp [-rn] source dest`
//        `cp [-rn] source ... dir`
//   -r: copy directories and everything in them (-R works too)
//   -n: never overwrite: skip any file that already exists at the
//       destination (while still copying into existing directories)
// If dest is an existing directory, each source is copied into it, under
// the same name.  An existing file at the destination is replaced,
// unless -n is given.

USAGE = "cp [-rn] source ... dest"

import ".fileUtil"; for kv in locals[".fileUtil"]; locals[kv.key] = @kv.value; end for

copyFile = function(src, dest)
	"Copy one file, replacing any file at dest; return an error message, or null."
	if isDir(dest) then return "cannot overwrite directory " + dest
	if file.info(dest) != null then
		file.delete dest
		if file.info(dest) != null then return "cannot replace " + dest
	end if
	r = file.copy(src, dest)
	if file.info(dest) != null then return null
	return errorText(r, "could not copy to " + dest)
end function

copyTree = function(src, dest, noClobber=false)
	"Copy src (recursively, if a directory) to dest, reporting errors; return whether all went well."
	// with noClobber, skip anything already at dest (except to copy into a directory)
	if noClobber and file.info(dest) != null and not (isDir(src) and isDir(dest)) then return true
	if not isDir(src) then
		err = copyFile(src, dest)
		if err then printErr "cp: " + src + ": " + err
		return err == null
	end if
	if not isDir(dest) then
		if file.info(dest) != null then
			printErr "cp: " + src + ": cannot overwrite non-directory " + dest
			return false
		end if
		r = file.makedir(dest)
		if not isDir(dest) then
			printErr "cp: " + dest + ": " + errorText(r, "could not create directory")
			return false
		end if
	end if
	names = file.children(src)
	if not names isa list then
		printErr "cp: " + src + ": cannot read directory"
		return false
	end if
	ok = true
	for name in names
		if not copyTree(joinPath(src, name), joinPath(dest, name), noClobber) then ok = false
	end for
	return ok
end function

main = function(args, ctx)
	"Copy each source to the destination."
	opts = parseOptions(args, "rRn", USAGE)
	if opts == null then return 2
	recursive = opts.r or opts.R
	if opts.args.len < 2 then
		if opts.args then printErr "cp: missing destination" else printErr "cp: missing operand"
		printErr "usage: " + USAGE
		return 2
	end if
	dest = opts.args[-1]
	sources = opts.args[:-1]
	destIsDir = isDir(dest)
	if sources.len > 1 and not destIsDir then
		printErr "cp: " + dest + ": not a directory"
		return 1
	end if
	curDir = file.curdir
	status = 0
	for src in sources
		info = file.info(src)
		if destIsDir then target = joinPath(dest, baseName(src)) else target = dest
		err = null
		if info == null then
			err = "No such file or directory"
		else if info.isDirectory and not recursive then
			err = "is a directory (use -r)"
		else if absPath(src, curDir) == absPath(target, curDir) then
			err = "source and destination are the same"
		else if info.isDirectory and isWithin(target, src, curDir) then
			err = "cannot copy a directory into itself"
		end if
		if err then
			printErr "cp: " + src + ": " + err
			status = 1
		else if not copyTree(src, target, opts.n) then
			status = 1
		end if
	end for
	return status
end function
