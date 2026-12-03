// Print the directory stack.
// Usage: `dirs`
// Prints the current directory, then the directories saved by `pushd`, from
// the most recent (the one `popd` would return to) to the oldest.
//
// This is also the module that keeps the stack, for `pushd` and `popd`, which
// import it.  The stack is a list in `env.dirStack`, with its top (the most
// recently pushed directory) at the end.

USAGE = "dirs"

dirStack = function
	"Return the directory stack (env.dirStack), creating it if needed; its last element is the top."
	if not env.hasIndex("dirStack") or not env.dirStack isa list then env.dirStack = []
	return env.dirStack
end function

stackLine = function(shell)
	"Return the current directory, then the stack from top to bottom, as one line."
	items = [shell.curDir]
	stack = dirStack
	for i in range(stack.len - 1, 0, -1)
		items.push stack[i]
	end for
	return items.join(" ")
end function

main = function(args, ctx)
	"Print the current directory and the directory stack."
	opts = parseOptions(args, "", USAGE)
	if opts == null then return 2
	if opts.args then
		printErr "dirs: too many arguments"
		printErr "usage: " + USAGE
		return 2
	end if
	print stackLine(ctx.shell)
	return 0
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: dirs"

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
	shell = {"curDir": "/usr"}

	env.remove "dirStack"
	assertEqual stackLine(shell), "/usr"
	assertEqual env.dirStack, []
	env.dirStack = "junk"
	assertEqual dirStack, []
	env.dirStack = ["/a", "/b", "/c"]
	assertEqual stackLine(shell), "/usr /c /b /a"
	assertEqual env.dirStack, ["/a", "/b", "/c"]	// (not reversed in place)

	if hadStack then env.dirStack = savedStack else env.remove "dirStack"

	if errorCount == 0 then
		print "All tests passed."
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then runUnitTests
