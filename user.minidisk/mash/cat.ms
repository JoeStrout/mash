// Read the given text file(s) and write to stdout.
// Usage: cat [file ...]
// With no files, or a file named -, copies stdin to stdout.

main = function(args, ctx)
	"Copy each file (or stdin) to stdout; return 1 if any file can't be read."
	if not args then args = ["-"]
	status = 0
	for path in args
		if path == "-" then
			lines = ctx.stdin
			if lines == null then lines = []
		else
			lines = file.readLines(path)
		end if
		if not lines isa list then
			printErr "cat: " + path + ": No such file"
			status = 1
			continue
		end if
		for line in lines
			print line
		end for
	end for
	return status
end function
