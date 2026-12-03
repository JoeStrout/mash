// Save the current directory on the directory stack, and change directory.
// Usage: `pushd [dir]`
// With dir, pushes the current directory onto the stack and changes to dir.
// With no argument, swaps the current directory with the top of the stack,
// so that repeated `pushd` toggles between two directories.  Then prints the
// stack, as `dirs` does.  (See dirs.ms for where the stack is kept.)

USAGE = "pushd [dir]"

import "dirs"

pushDir = function(shell, dir=null)
	"Push the current directory and change to dir (or swap with the top); return an error message, or null."
	stack = dirs.dirStack
	swap = dir == null
	if swap then
		if not stack then return "no other directory"
		dir = stack[-1]
	end if
	old = shell.curDir
	err = shell.changeDir(dir)
	if err then return err
	if swap then stack[-1] = old else stack.push old
	return null
end function

main = function(args, ctx)
	"Push the current directory onto the stack, and change directory."
	opts = parseOptions(args, "", USAGE)
	if opts == null then return 2
	if opts.args.len > 1 then
		printErr "pushd: too many arguments"
		printErr "usage: " + USAGE
		return 2
	end if
	dir = null
	if opts.args then dir = opts.args[0]
	err = pushDir(ctx.shell, dir)
	if err then
		printErr "pushd: " + err
		return 1
	end if
	print dirs.stackLine(ctx.shell)
	return 0
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: pushd"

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
	env.dirStack = []

	// a fake shell, with directories /a, /b, and /c
	shell = {"cwd": "/a"}
	shell.curDir = function; return self.cwd; end function
	shell.changeDir = function(dir)
		if ["/a", "/b", "/c"].indexOf(dir) == null then return dir + ": No such directory"
		self.cwd = dir
	end function

	assertEqual pushDir(shell), "no other directory"
	assertEqual pushDir(shell, "/b"), null
	assertEqual [shell.cwd, env.dirStack], ["/b", ["/a"]]
	assertEqual pushDir(shell, "/c"), null
	assertEqual [shell.cwd, env.dirStack], ["/c", ["/a", "/b"]]
	assertEqual dirs.stackLine(shell), "/c /b /a"
	assertEqual pushDir(shell), null	// swap with the top
	assertEqual [shell.cwd, env.dirStack], ["/b", ["/a", "/c"]]
	assertEqual pushDir(shell), null
	assertEqual [shell.cwd, env.dirStack], ["/c", ["/a", "/b"]]
	assertEqual pushDir(shell, "/nope"), "/nope: No such directory"
	assertEqual [shell.cwd, env.dirStack], ["/c", ["/a", "/b"]]
	assertEqual pushDir(shell, "/c"), null	// pushing the current directory is allowed
	assertEqual [shell.cwd, env.dirStack], ["/c", ["/a", "/b", "/c"]]

	if hadStack then env.dirStack = savedStack else env.remove "dirStack"

	if errorCount == 0 then
		print "All tests passed."
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then runUnitTests
