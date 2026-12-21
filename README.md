# Small LOC counter in Zig

A project for me to learn Zig, as challenged by my former colleague.

## Build and test

Use Zig 0.17.1, build with `zig build`, e.g. `zig build install --prefix ~/.local --release=fast` to install at `~/.local/bin/loc`.

The default prefix is `./zig-out`, please consult `zig build --help`.

Run all tests with `zig build test`.

## Usage

To simply count the current directory run without arguments like `loc`, use `loc --help` to get to know all possible arguments.

## Limitations

This tool splits lines at byte 0x0A (ASCII value for LF), hence this tool works with ASCII, UTF-8 and other encodings based on ASCII (ISO-8859-n series, e.g. Latin-1), both with trailing newline and without, CRLF and LF.

Multi-byte encodings like UTF-16 and UTF-32 are not supported (they will count too many LOC).

There is no detection of binary files using known extensions, you need to exclude them manually.

Files are not parsed according to language grammar, [hard-coded comment tokens](./src/syntax.zig) are searched.
