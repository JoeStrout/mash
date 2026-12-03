// Return to the directory on top of the directory stack.
// Usage: `popd`
// Removes the top directory from the stack and changes to it, then prints
// the stack, as `dirs` does.  If that directory no longer exists, it is still
// removed (so it can't block the rest of the stack), and `popd` reports an
// error.  (See dirs.ms for where the stack is kept.)

USAGE = "popd"

import "dirs"

popDir = function(shell)
	"Pop the top of the directory stack and change to it; return an error message, or null."
	stack = dirs.dirStack
	if not stack then return "directory stack empty"
	return shell.changeDir(stack.pop)
end function

main = function(args, ctx)
	"Pop the directory stack, and change to that directory."
	opts = parseOptions(args, "", USAGE)
	if opts == null then return 2
	if opts.args then
		printErr "popd: too many arguments"
		printErr "usage: " + USAGE
		return 2
	end if
	err = popDir(ctx.shell)
	if err then
		printErr "popd: " + err
		return 1
	end if
	print dirs.stackLine(ctx.shell)
	return 0
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: popd"

	errorCount = 0
	assertEqual = function(actual, expected, note="")
		"Report a test failure if actual does not equal expected."
		if actual != expected then
			if note then note = " (" + note + ")"
			print "Unit test failure" + note + ": expected " + expected + ", got " + actual
			outer.errorCount = errorCount + 1
		end if
	end function

	hadStack = env.hasIndex("dirStack")
	if hadStack then savedStack = env.dirStack

	// a fake shell, with directories /a, /b, and /c
	shell = {"cwd": "/c"}
	shell.curDir = function; return self.cwd; end function
	shell.changeDir = function(dir)
		if ["/a", "/b", "/c"].indexOf(dir) == null then return dir + ": No such directory"
		self.cwd = dir
	end function

	env.dirStack = ["/a", "/gone", "/b"]
	assertEqual popDir(shell), null
	assertEqual [shell.cwd, env.dirStack], ["/b", ["/a", "/gone"]]
	assertEqual popDir(shell), "/gone: No such directory"
	assertEqual [shell.cwd, env.dirStack], ["/b", ["/a"]]
	assertEqual popDir(shell), null
	assertEqual [shell.cwd, env.dirStack], ["/a", []]
	assertEqual popDir(shell), "directory stack empty"
	env.remove "dirStack"
	assertEqual popDir(shell), "directory stack empty"

	if hadStack then env.dirStack = savedStack else env.remove "dirStack"

	if errorCount == 0 then
		print "All tests passed."
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then runUnitTests
