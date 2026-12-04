// Clear the screen.
// Usage: `clear`
// In Mini Micro, this resets all displays (like MiniScript's `clear`), and
// puts the cursor at the top.  Elsewhere, it sends the ANSI escape codes
// that clear a terminal.  It does nothing when output is redirected.

main = function(args, ctx)
	"Clear the screen."
	if args then
		printErr "usage: clear"
		return 2
	end if
	if not ctx.stdoutIsTerminal then return 0
	if globals.hasIndex("clear") then
		globals.clear
	else if globals.hasIndex("text") and text.hasIndex("clear") then
		text.clear
	else
		print char(27) + "[2J" + char(27) + "[H", ""
	end if
	return 0
end function
