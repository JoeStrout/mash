// File and path utilities shared by mash commands.  (The leading "." keeps
// this out of directory listings and globs; it is not itself a command.)
//
// To use these functions directly, import this module and copy its
// contents into your own module, at the top of your command script:
//
//   import ".fileUtil"; for kv in locals[".fileUtil"]; locals[kv.key] = @kv.value; end for
//
// (An imported module can't define names in its importer: its "outer"
// is globals, not the module that imported it.)

isDir = function(path)
	"Return whether path refers to an existing directory."
	info = file.info(path)
	return info isa map and info.isDirectory
end function

// Some MiniScript hosts return an error message from file operations, and
// some return null or ""; so commands should check the result in the file
// system, and use the message (if any) only to explain a failure.
errorText = function(result, default)
	"Return result if it's a non-empty error message, or else default."
	if result isa string and result != "" then return result
	return default
end function

absPath = function(path, curDir=null)
	"Return the absolute, normalized form of path (relative to curDir, default: the current directory)."
	if curDir == null then curDir = file.curdir
	if path == "" or path[0] != "/" then path = curDir + "/" + path
	parts = []
	for part in path.split("/")
		if part == "" or part == "." then continue
		if part == ".." then
			if parts then parts.pop
		else
			parts.push part
		end if
	end for
	return "/" + parts.join("/")
end function

baseName = function(path)
	"Return the last component of path, ignoring any trailing slashes."
	while path.len > 1 and path[-1] == "/"
		path = path[:-1]
	end while
	return path.split("/")[-1]
end function

joinPath = function(dir, name)
	"Return the path of name within dir."
	if dir[-1] == "/" then return dir + name
	return dir + "/" + name
end function

pathPrefixes = function(path)
	"Return the paths leading to path, ending with path itself: a/b/c -> [a, a/b, a/b/c]."
	result = []
	soFar = ""
	if path != "" and path[0] == "/" then soFar = "/"
	for part in path.split("/")
		if part == "" then continue
		if soFar == "" or soFar[-1] == "/" then soFar += part else soFar += "/" + part
		result.push soFar
	end for
	return result
end function

isWithin = function(path, dir, curDir=null)
	"Return whether path is dir itself, or inside it."
	path = absPath(path, curDir)
	dir = absPath(dir, curDir)
	if dir == "/" then return true
	return path == dir or path.indexOf(dir + "/") == 0
end function

// Read input for a command that takes file operands: path "-" means
// stdin (an empty list if there is none).  Callers usually treat an
// empty operand list as ["-"].
inputLines = function(path, stdin)
	"Return the lines of the file at path (or stdin, for -), or an error message string."
	if path == "-" then
		if stdin == null then return []
		return stdin
	end if
	info = file.info(path)
	if info == null then return "No such file or directory"
	if info.isDirectory then return "Is a directory"
	lines = file.readLines(path)
	if not lines isa list then return "could not read file"
	return lines
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: .fileUtil"

	errorCount = 0
	assertEqual = function(actual, expected, note="")
		"Report a test failure if actual does not equal expected."
		if actual != expected then
			if note then note = " (" + note + ")"
			print "Unit test failure" + note + ": expected " + expected + ", got " + actual
			outer.errorCount = errorCount + 1
		end if
	end function

	assertEqual errorText(null, "dflt"), "dflt"
	assertEqual errorText("", "dflt"), "dflt"
	assertEqual errorText("Disk full", "dflt"), "Disk full"

	assertEqual absPath("a/b", "/usr"), "/usr/a/b"
	assertEqual absPath("/sys/x/", "/usr"), "/sys/x"
	assertEqual absPath("./a/../b//c/.", "/usr/d"), "/usr/d/b/c"
	assertEqual absPath("..", "/usr"), "/"
	assertEqual absPath("../../..", "/usr"), "/"
	assertEqual absPath("", "/usr"), "/usr"
	assertEqual absPath("x"), absPath(file.curdir + "/x", "/")

	assertEqual baseName("a/b/c.txt"), "c.txt"
	assertEqual baseName("dir/"), "dir"
	assertEqual baseName("x"), "x"

	assertEqual joinPath("d", "x"), "d/x"
	assertEqual joinPath("d/", "x"), "d/x"
	assertEqual joinPath("/", "x"), "/x"

	assertEqual pathPrefixes("a"), ["a"]
	assertEqual pathPrefixes("a/b/c"), ["a", "a/b", "a/b/c"]
	assertEqual pathPrefixes("a//b/"), ["a", "a/b"]
	assertEqual pathPrefixes("/usr/x"), ["/usr", "/usr/x"]
	assertEqual pathPrefixes("../x"), ["..", "../x"]

	assertEqual isWithin("a/b", "a", "/usr"), true
	assertEqual isWithin("a", "a/", "/usr"), true
	assertEqual isWithin("ab", "a", "/usr"), false
	assertEqual isWithin("/usr/a/x", "a", "/usr"), true
	assertEqual isWithin("a", "..", "/usr/x"), true

	assertEqual inputLines("-", null), []
	assertEqual inputLines("-", ["x"]), ["x"]
	assertEqual inputLines("/no/such/file", null), "No such file or directory"
	assertEqual inputLines(file.curdir, null), "Is a directory"

	if errorCount == 0 then
		print "All tests passed."
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then runUnitTests
