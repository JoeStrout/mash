# Mash: a bash-like shell for Mini Micro

[Mini Micro](https://miniscript.org/MiniMicro) is a retro-styled computer that boots directly into a MiniScript REPL (read/eval/print loop).  Its standard startup script defines commands like `cd` and `dir` to explore the file system, and the standard `file` module provides methods for copying, moving, and deleting files.  This is enough for most people.

But maybe it's not enough for you.

Maybe *you* are a power user.  You like a shell with piping, redirection, aliases, and commands defined by little self-contained programs that can be snapped together like LEGO. Or maybe you just hate having to remember to quote file names and paths (since to a MiniScript command, these are strings, and string literals always need quotes).

In that case, **mash** is for you.

**mash** is a bash-like shell for Mini Micro.  See the [Quick Reference](docs/quickref.md) for a quick run-down of what it can do.  It's not *exactly* bash, but it's darned close, and combined with the power of MiniScript itself, makes a delightful environment for fans of a Unix-like command line.

## Status

**mash** is functional (as described in the [QuickRef](docs/quickref.md)), but has to be run manually; it does not yet install itself as a shell (unlike the `desktop` and `lcars` demos that come with Mini Micro).

It works in Mini Micro 1.x, and *mostly* works in command-line MiniScript (you'd just need to change the mashPaths variable, but if you're using command-line MiniScript, you already have a preferred shell to your file system, so I'm not sure why you would bother).

It should work in [Mini Micro 2](https://github.com/JoeStrout/MiniMicro2/) as well, but that's still under active development.  We'll convert this project over to MM2 as soon as that is ready for serious use.

## Contributing

First, if you think this project is cool, click the star ⭐️ at the top of this page.  I use those stars to gauge interest and allocate my time, so don't be shy.

Beyond that, I welcome pull requests!  Bug fixes, new features, and new commands are all encouraged.

Finally, please join the MiniScript discord (find it via https://miniscript.org/) if you haven't already.  I would love to hear what you're doing with **mash**, and Mini Micro in general.

