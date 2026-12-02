// List directory contents.
// Usage: ls [-la1] [path ...]
//   -l: long format: size, modification date, and name
//   -a: include hidden entries (names starting with ".")
//   -1: one name per line (the default when output is not to the screen)
// With no paths, lists the current directory.  Directories are shown with
// a trailing "/".  When listing multiple paths, files are listed first,
// then each directory under a "name:" header.

// Lines are kept shorter than the screen width, since a full-width line
// would wrap the cursor onto the next line.
SCREEN_WIDTH = 68
MAX_LINE_LEN = SCREEN_WIDTH - 1

displayName = function(name, info)
	"Return the name to show for an entry: directories get a trailing slash."
	if info.isDirectory and name[-1] != "/" then return name + "/"
	return name
end function

pad = function(s, width)
	"Return s padded with spaces on the right to the given width."
	if s.len >= width then return s
	return s + " " * (width - s.len)
end function

// Arrange names in columns, filling each column top to bottom (like
// standard ls), using as many columns as fit within maxLineLen.
columnize = function(names, maxLineLen=null)
	"Return a list of lines showing the given names in columns."
	if maxLineLen == null then maxLineLen = MAX_LINE_LEN
	if not names then return []
	colWidth = 0
	for name in names
		if name.len > colWidth then colWidth = name.len
	end for
	colWidth += 2	// gap between columns (not needed after the last one)
	numCols = floor((maxLineLen + 2) / colWidth)
	if numCols < 1 then numCols = 1
	numRows = ceil(names.len / numCols)
	numCols = ceil(names.len / numRows)	// drop any columns left empty
	lines = []
	for row in range(0, numRows - 1)
		line = ""
		for col in range(0, numCols - 1)
			i = col * numRows + row
			if i >= names.len then break
			if i + numRows < names.len then
				line += pad(names[i], colWidth)	// more names follow on this line
			else
				line += names[i]
			end if
		end for
		lines.push line
	end for
	return lines
end function

formatDate = function(info)
	"Return the modification date of a file info map, to the minute."
	d = str(info.date)
	if d.len > 16 then d = d[:16]	// drop seconds
	return d
end function

longLines = function(entries)
	"Return lines showing each entry's size, date, and name."
	sizes = []
	sizeWidth = 1
	for e in entries
		if e.info.isDirectory then size = "-" else size = str(e.info.size)
		sizes.push size
		if size.len > sizeWidth then sizeWidth = size.len
	end for
	lines = []
	for i in entries.indexes
		e = entries[i]
		lines.push " " * (sizeWidth - sizes[i].len) + sizes[i] + "  " +
		  formatDate(e.info) + "  " + displayName(e.name, e.info)
	end for
	return lines
end function

listDir = function(dir, showHidden)
	"Return a sorted list of entries (maps with name and info) in dir, or null."
	names = file.children(dir)
	if not names isa list then return null
	entries = []
	for name in names
		if name[0] == "." and not showHidden then continue
		info = file.info(file.child(dir, name))
		if not info isa map then continue
		entries.push {"name": name, "info": info}
	end for
	entries.sort "name"
	return entries
end function

printEntries = function(entries, longFormat, oneColumn)
	"Print the given entries, in long format, one per line, or in columns."
	if longFormat then
		lines = longLines(entries)
	else
		names = []
		for e in entries
			names.push displayName(e.name, e.info)
		end for
		if oneColumn then lines = names else lines = columnize(names)
	end if
	for line in lines
		print line
	end for
end function

main = function(args, ctx)
	"List the given files and directories (default: the current directory)."
	opts = parseOptions(args, "la1", "ls [-la1] [path ...]")
	if opts == null then return 2
	oneColumn = opts["1"] or not ctx.stdoutIsTerminal
	paths = opts.args
	if not paths then paths = ["."]

	// Sort the paths into files and directories
	status = 0
	files = []
	dirs = []
	for path in paths
		info = file.info(path)
		if not info isa map then
			printErr "ls: " + path + ": No such file or directory"
			status = 1
		else if info.isDirectory then
			dirs.push path
		else
			files.push {"name": path, "info": info}
		end if
	end for
	files.sort "name"
	dirs.sort

	// List the files, then the contents of each directory
	if files then printEntries files, opts.l, oneColumn
	needBlankLine = files.len > 0
	for dir in dirs
		entries = listDir(dir, opts.a)
		if entries == null then
			printErr "ls: " + dir + ": cannot read directory"
			status = 1
			continue
		end if
		if needBlankLine then print
		if paths.len > 1 then print dir + ":"
		printEntries entries, opts.l, oneColumn
		needBlankLine = true
	end for
	return status
end function

//----------------------------------------------------------------------
// Unit tests (run when you load & run this script directly).
runUnitTests = function
	"Run unit tests on this module, printing any failures."
	print "Unit testing: ls"

	errorCount = 0
	assertEqual = function(actual, expected, note="")
		"Report a test failure if actual does not equal expected."
		if actual != expected then
			if note then note = " (" + note + ")"
			print "Unit test failure" + note + ": expected " + expected + ", got " + actual
			outer.errorCount = errorCount + 1
		end if
	end function

	// Columns: filled top to bottom, within the line length
	assertEqual columnize([]), []
	assertEqual columnize(["a", "b", "c"]), ["a  b  c"]
	names = ["one", "two", "three", "four", "five"]
	assertEqual columnize(names, 20), ["one    three  five", "two    four"]
	assertEqual columnize(names, 13), ["one    four", "two    five", "three"]
	assertEqual columnize(names, 3), ["one", "two", "three", "four", "five"]
	// the last column may be partial, but none is left empty
	assertEqual columnize(["a","b","c","d","e","f","g"], 7), ["a  d  g", "b  e", "c  f"]
	assertEqual columnize(["a","b","c","d"], 7), ["a  c", "b  d"]
	names = []
	for i in range(1, 40)
		names.push "file" + i + ".txt"
	end for
	for line in columnize(names)
		assertEqual line.len <= MAX_LINE_LEN, true, line
	end for

	// Long format
	entries = [
	  {"name": "a.txt", "info": {"isDirectory": false, "size": 1234, "date": "2026-12-02 09:39:20"}},
	  {"name": "sub", "info": {"isDirectory": true, "size": 0, "date": "2026-01-15 17:05:00"}},
	  {"name": "b", "info": {"isDirectory": false, "size": 7, "date": "2025-06-30 08:00:59"}}]
	assertEqual longLines(entries), [
	  "1234  2026-12-02 09:39  a.txt",
	  "   -  2026-01-15 17:05  sub/",
	  "   7  2025-06-30 08:00  b"]

	if errorCount == 0 then
		print "All tests passed.  Huzzah!"
	else
		print errorCount + " error" + "s" * (errorCount!=1) + " found."
	end if
end function

if locals == globals then runUnitTests
