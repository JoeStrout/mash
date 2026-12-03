// Make directories.
// Usage: `mkdir [-p] dir ...`
//   -p: create any missing parent directories too, and don't complain
//       if a directory already exists

USAGE = "mkdir [-p] dir ..."

import ".fileUtil"; for kv in locals[".fileUtil"]; locals[kv.key] = @kv.value; end for

makeDir = function(path)
	"Create one directory; return an error message, or null on success."
	if file.info(path) != null then return "File exists"
	prefixes = pathPrefixes(path)
	if prefixes.len > 1 and not isDir(prefixes[-2]) then
		return "no such directory " + prefixes[-2] + " (use -p to create it)"
	end if
	r = file.makedir(path)
	if isDir(path) then return null
	return errorText(r, "could not create directory")
end function

makeDirs = function(path)
	"Create a directory and any missing parents; return an error message, or null."
	for p in pathPrefixes(path)
		if isDir(p) then continue
		err = makeDir(p)
		if err then
			if p != path then err = p + ": " + err
			return err
		end if
	end for
	return null
end function

main = function(args, ctx)
	"Create each given directory."
	opts = parseOptions(args, "p", USAGE)
	if opts == null then return 2
	if not opts.args then
		printErr "mkdir: missing operand"
		printErr "usage: " + USAGE
		return 2
	end if
	status = 0
	for path in opts.args
		if opts.p then err = makeDirs(path) else err = makeDir(path)
		if err then
			printErr "mkdir: " + path + ": " + err
			status = 1
		end if
	end for
	return status
end function
