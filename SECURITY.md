# Security

## What Tessera is exposed to

Tessera runs on the machine that starts it, as a Shiny app listening on
that machine's loopback address. It keeps no account, writes no
telemetry, and sends the network you load nowhere.

Everything it reads stays in the R session on your own machine. Closing
the app ends its life. Three things go beyond that boundary, and each
happens only when you ask for it.

**The optional local model.** The model connection speaks to an address
you supply, which defaults to a local Ollama server at
`http://localhost:11434`. Only `http` and `https` addresses are used. If
you point that setting at another machine, the computed findings from
the reading panel or the Statistics tab are sent there when you press
Restate. The network itself never is, but the findings describe it, so a
remote address is a decision worth making on purpose. The setup screen
says so when the address is not this machine.

**The managed runtime download.** If you choose the managed route on the
Local models screen, Tessera downloads Ollama from the vendor's GitHub
release page, together with the SHA-256 checksum list the vendor
publishes in the same release. The archive is checked against that
checksum before it is opened, and a mismatch, or a checksum that cannot
be read, installs nothing and deletes what was downloaded. The names
inside the archive are checked before unpacking, and every link inside
is checked after, so nothing can land outside the app's own folder.
Pulling a model contacts the Ollama model registry through the runtime
itself.

**Files on disk.** Tessera writes to two folders of its own, both from
`tools::R_user_dir("tessera")`. The config folder holds one preferences
file: the color setting, the model address, the model name, and the
setup route. Each value is checked for the shape it must have when it is
read back. The data folder holds the managed runtime and its models when
you choose that route, and the runtime's log. Removing the runtime from
the setup screen deletes that folder's contents. The browser keeps two
small values of its own: the light or dark choice and whether the
walkthrough has been seen.

The hardware check on the setup screen reads the processor, memory, and
graphics chip from the operating system, only after you allow it, and
only to suggest which models fit. Nothing it reads leaves the machine.

## What the code does about it

**Names from your files are data everywhere.** A name from a tie list, a
people file, a network file, or a session file is escaped wherever it is
written into markup. Where a control needs to carry a name, it carries
it as an attribute that a listener reads, never inside a line of script
written around it. The test suite refuses any source file that writes a
value into a line of script, so the rule holds without anyone having to
remember it.

**Names given to another program are checked and quoted.** A model name
handed to the runtime must match the shape a model name is allowed to
have before it is used, and is quoted every time it is passed on.

**Files that arrive are claims, not facts.** A session file whose ties
nest lists inside cells is refused. A damaged people table inside a
session is dropped rather than trusted. What a session names, such as a
palette, a coloring, or people taken out in a what if, is checked
against what this app and this network actually have. GraphML and GML
files that declare their own document type or entities are refused
before the parser sees them, and network files over 20 MB are not read.

**Exports cannot become formulas.** A cell in any exported table that
begins with an equals sign, plus, minus, or at sign is written with a
leading apostrophe, so a spreadsheet shows it as text rather than
running it.

**A copy reached over a network will not act on the machine serving
it.** Tessera is meant to run on your own computer. If it is served to
other people anyway, a visitor whose connection does not come from the
same machine, or that arrives through a forwarding proxy, cannot
download, start, or remove a runtime or model, and cannot run the
hardware check.

**The release path is gated.** Every GitHub Action is pinned to a full
commit SHA, checkouts do not keep their credentials, and the release
workflow runs the writing, palette, and release note gates and checks
that the tag matches the version in the app before it drafts anything.
Releases are created as drafts and published by hand.

## Reporting a problem

Open a private security advisory through the repository Security tab,
or open a normal issue if the problem is not sensitive. Please include
the version, what you did, and what you saw.

There is no service to take down and no user data held anywhere but on
your own machine, so a report here is about the code rather than about
an incident. Expect a first reply within a week.

## What counts

In scope: anything that causes the app to write outside its own folders
or the download you asked for, to open a connection you did not ask for,
to execute content from a loaded file, to install a runtime that does
not match its published checksum, or to render a value from a file as
markup without escaping it.

Out of scope: the R packages the app depends on and the Ollama runtime
itself, which are reported to their own maintainers, and anything that
requires an attacker to already be running code on the same machine.
