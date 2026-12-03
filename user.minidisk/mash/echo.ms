// Echo our arguments to stdout.
// Usage: `echo [-n] [arg ...]`
//   -n: do not end the output with a line break

main = function(args, ctx)
	"Print our arguments, separated by spaces."
	if args and args[0] == "-n" then
		print args[1:].join(" "), ""
	else
		print args.join(" ")
	end if
	return 0
end function
