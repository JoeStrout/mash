// Read the given text file(s) and write to stdout.
// Usage: `cat [file ...]`
// With no files, or a file named `-`, copies stdin to stdout.

import ".fileUtil"; for kv in locals[".fileUtil"]; locals[kv.key] = @kv.value; end for

main = function(args, ctx)
	"Copy each file (or stdin) to stdout; return 1 if any file can't be read."
	if not args then args = ["-"]
	status = 0
	for path in args
		lines = inputLines(path, ctx.stdin)
		if lines isa string then
			printErr "cat: " + path + ": " + lines
			status = 1
			continue
		end if
		for line in lines
			print line
		end for
	end for
	return status
end function
