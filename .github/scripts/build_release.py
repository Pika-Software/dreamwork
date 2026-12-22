"""
Builds the dreamwork release archive: the `lua` folder without comments.

Every comment is removed, LuaLS annotations included, but each line stays
where it was, so error messages and tracebacks from a release point at the
same lines as the sources. Multi-line comments become empty lines, inline
long comments become a single space and trailing whitespace is dropped.
Strings, long strings included, are copied untouched.

Usage: build_release.py [--source <repo root>] [--output <zip>] [--tree <dir>]
                        [--version <tag>] [--verify]

`--version` also writes the version into `dreamwork.Version` of the release
(`lua/dreamwork/loader.lua`), a leading `v` of a tag name is dropped.

`--verify` compiles every source and its stripped copy with LuaJIT and fails
unless both have the same instructions, constants and line of every instruction.
"""

from __future__ import annotations

import argparse
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ADDON_NAME = "dreamwork"

# extra files next to `lua`, the license has to travel with the code
EXTRA_FILES = ("LICENSE",)

# 1980-01-01 is the earliest zip timestamp, a fixed one keeps the archive reproducible
ZIP_TIMESTAMP = (1980, 1, 1, 0, 0, 0)

LOADER_PATH = Path("lua/dreamwork/loader.lua")
LOADER_VERSION = re.compile(r'^(\s*Version = )"[^"\n]*"(,)$', re.MULTILINE)

# semver as `std.Version` parses it: 1.2.3, 1.2.3-beta.1, 1.2.3+build
SEMVER = re.compile(r"^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$")

LONG_BRACKET = re.compile(r"\[(=*)\[")
TRAILING_SPACE = re.compile(r"[ \t]+$", re.MULTILINE)


class LexError(Exception):
    pass


def line_of(text: str, index: int) -> int:
    return text.count("\n", 0, index) + 1


def long_bracket_end(text: str, start: int, level: str) -> int:
    """Index right after the closing `]=*]` of a long bracket opened before `start`."""
    close = "]" + level + "]"
    end = text.find(close, start)
    if end == -1:
        raise LexError("unfinished long bracket at line %d" % line_of(text, start))

    return end + len(close)


def string_end(text: str, start: int) -> int:
    """Index right after the closing quote of a short string starting at `start`."""
    quote = text[start]
    index, length = start + 1, len(text)

    while index < length:
        char = text[index]
        if char == "\\":
            # skips the escaped character, `\` + newline and `\z` included
            index += 2
        elif char == quote:
            return index + 1
        elif char == "\n":
            break
        else:
            index += 1

    raise LexError("unfinished string at line %d" % line_of(text, start))


def strip_comments(text: str) -> str:
    """Returns the Lua source without comments, every token stays on its line."""
    parts: list[str] = []
    index, copied, length = 0, 0, len(text)

    # a shebang line is skipped by the Lua loader like a comment
    if text.startswith("#"):
        index = text.find("\n")
        if index == -1:
            return ""

        copied = index

    while index < length:
        char = text[index]

        if char == "-" and text.startswith("--", index):
            parts.append(text[copied:index])

            bracket = LONG_BRACKET.match(text, index + 2)
            if bracket is None:
                end = text.find("\n", index)
                if end == -1:
                    end = length
            else:
                end = long_bracket_end(text, bracket.end(), bracket.group(1))
                newlines = text.count("\n", index, end)
                # the newlines keep the line numbers, a space keeps `a--[[x]]b` two tokens
                parts.append("\n" * newlines if newlines != 0 else " ")

            index = copied = end
        elif char == "\"" or char == "'":
            index = string_end(text, index)
        elif char == "[":
            bracket = LONG_BRACKET.match(text, index)
            if bracket is None:
                index += 1
            else:
                index = long_bracket_end(text, bracket.end(), bracket.group(1))
        else:
            index += 1

    parts.append(text[copied:])

    # the line count stays too, the main chunk records its last line
    return TRAILING_SPACE.sub("", "".join(parts))


def read_source(path: Path) -> str:
    # latin-1 maps every byte to one character, the output keeps the exact bytes
    return path.read_bytes().decode("latin-1")


def build_tree(source: Path, tree: Path, verbose: bool) -> list[Path]:
    """Writes the stripped `lua` folder into `tree`, returns the relative file paths."""
    lua_root = source / "lua"
    if not lua_root.is_dir():
        raise SystemExit("no lua folder in %s" % source)

    files: list[Path] = []
    before = after = 0

    for path in sorted(lua_root.rglob("*")):
        if not path.is_file():
            continue

        relative = path.relative_to(source)
        target = tree / relative
        target.parent.mkdir(parents=True, exist_ok=True)

        if path.suffix == ".lua":
            text = read_source(path)
            try:
                stripped = strip_comments(text)
            except LexError as error:
                raise SystemExit("%s: %s" % (relative, error))

            target.write_bytes(stripped.encode("latin-1"))
            before += len(text)
            after += len(stripped)
        else:
            shutil.copyfile(path, target)

        files.append(relative)

    for name in EXTRA_FILES:
        path = source / name
        if path.is_file():
            shutil.copyfile(path, tree / name)
            files.append(Path(name))

    if verbose:
        print("stripped %d bytes of lua into %d (%.1f%%)" % (before, after, after * 100.0 / max(before, 1)))

    return files


# raw bytes are no use, LuaJIT seeds string hashes per process and template
# tables are dumped in hash order, so the prototypes are compared via jit.util
VERIFY_SCRIPT = r"""
local jit_util = require( "jit.util" )
local funcinfo, funcbc, funck = jit_util.funcinfo, jit_util.funcbc, jit_util.funck

local source, tree = arg[1], arg[2]

local INFO_FIELDS = {
    "linedefined", "lastlinedefined", "bytecodes", "gcconsts", "nconsts",
    "upvalues", "params", "stackslots", "flags", "children"
}

local compare_function

local function compare_value( a, b, where )
    local kind = type( a )
    if kind ~= type( b ) then
        return where .. ": constant type " .. kind .. " vs " .. type( b )
    elseif kind == "proto" or kind == "function" then
        return compare_function( a, b, where )
    elseif kind == "table" then
        for key, value in pairs( a ) do
            local message
            if value == a then
                -- template tables keep themselves in the slots that are filled at runtime
                if b[ key ] ~= b then
                    message = where .. "[" .. tostring( key ) .. "]: runtime slot vs constant"
                end
            else
                message = compare_value( value, b[ key ], where .. "[" .. tostring( key ) .. "]" )
            end

            if message ~= nil then
                return message
            end
        end

        for key in pairs( b ) do
            if a[ key ] == nil then
                return where .. ": extra table key " .. tostring( key )
            end
        end
    elseif a ~= b and not ( a ~= a and b ~= b ) then
        return where .. ": constant " .. tostring( a ) .. " vs " .. tostring( b )
    end
end

function compare_function( a, b, where )
    local info_a, info_b = funcinfo( a ), funcinfo( b )
    where = where .. " (line " .. tostring( info_a.linedefined ) .. ")"

    for i = 1, #INFO_FIELDS do
        local name = INFO_FIELDS[ i ]
        if info_a[ name ] ~= info_b[ name ] then
            return where .. ": " .. name .. " " .. tostring( info_a[ name ] ) .. " vs " .. tostring( info_b[ name ] )
        end
    end

    for pc = 1, info_a.bytecodes - 1 do
        if funcbc( a, pc ) ~= funcbc( b, pc ) then
            return where .. ": instruction " .. pc
        end

        local line_a, line_b = funcinfo( a, pc ).currentline, funcinfo( b, pc ).currentline
        if line_a ~= line_b then
            return where .. ": instruction " .. pc .. " on line " .. line_a .. " vs " .. line_b
        end
    end

    for index = 0, info_a.nconsts - 1 do
        local message = compare_value( funck( a, index ), funck( b, index ), where )
        if message ~= nil then
            return message
        end
    end

    for index = -info_a.gcconsts, -1 do
        local message = compare_value( funck( a, index ), funck( b, index ), where )
        if message ~= nil then
            return message
        end
    end
end

local function load_file( path )
    local handler = assert( io.open( path, "rb" ) )
    local text = handler:read( "*a" )
    handler:close()
    return loadstring( text, "=chunk" )
end

local failed = 0

for name in io.lines() do
    local original, original_error = load_file( source .. "/" .. name )
    local stripped, stripped_error = load_file( tree .. "/" .. name )

    local message
    if original == nil or stripped == nil then
        if original_error ~= stripped_error then
            message = tostring( original_error ) .. " vs " .. tostring( stripped_error )
        else
            print( "SKIP " .. name .. ": " .. original_error )
        end
    else
        message = compare_function( original, stripped, "main" )
    end

    if message ~= nil then
        failed = failed + 1
        print( "MISMATCH " .. name .. ": " .. message )
    end
end

os.exit( failed == 0 and 0 or 1 )
"""


def verify_tree(source: Path, tree: Path, files: list[Path], luajit: str) -> None:
    """Compares the compiled prototypes of every source with its stripped copy."""
    names = [str(path) for path in files if path.suffix == ".lua"]

    with tempfile.TemporaryDirectory() as temporary:
        script = Path(temporary) / "verify.lua"
        script.write_text(VERIFY_SCRIPT, encoding="utf-8")

        result = subprocess.run(
            [luajit, str(script), str(source), str(tree)],
            input="\n".join(names) + "\n",
            text=True,
            capture_output=True,
        )

    if result.stdout:
        print(result.stdout, end="")

    if result.returncode != 0:
        raise SystemExit("verification failed\n" + result.stderr)

    print("verified %d lua files: same instructions, constants and line numbers" % len(names))


def set_version(tree: Path, version: str) -> None:
    """Replaces the `dreamwork.Version` string of the stripped loader, the line stays."""
    path = tree / LOADER_PATH
    text = read_source(path)

    text, count = LOADER_VERSION.subn(lambda match: '%s"%s"%s' % (match.group(1), version, match.group(2)), text)
    if count != 1:
        raise SystemExit("expected one `Version = \"...\",` line in %s, found %d" % (LOADER_PATH, count))

    path.write_bytes(text.encode("latin-1"))
    print("dreamwork.Version = %s" % version)


def write_zip(tree: Path, files: list[Path], output: Path, prefix: str) -> None:
    output.parent.mkdir(parents=True, exist_ok=True)

    with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for relative in files:
            info = zipfile.ZipInfo((Path(prefix) / relative).as_posix(), ZIP_TIMESTAMP)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            archive.writestr(info, (tree / relative).read_bytes())

    print("wrote %d files into %s" % (len(files), output))


def main() -> int:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument(
        "--source",
        type=Path,
        default=Path(__file__).resolve().parents[2],
        help="repository root",
    )
    parser.add_argument("--output", type=Path, help="zip archive path (default: dreamwork-<version>.zip)")
    parser.add_argument("--tree", type=Path, help="also keep the stripped files in this directory")
    parser.add_argument("--version", help="release version or tag (v1.2.3), sets dreamwork.Version and the archive name")
    parser.add_argument("--no-zip", action="store_true", help="only build the stripped tree")
    parser.add_argument("--verify", action="store_true", help="compare the bytecode with LuaJIT")
    parser.add_argument("--luajit", default="luajit", help="LuaJIT executable for --verify")
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args()

    source = args.source.resolve()

    with tempfile.TemporaryDirectory() as temporary:
        tree = args.tree.resolve() if args.tree is not None else Path(temporary)
        if args.tree is not None and tree.exists():
            shutil.rmtree(tree)

        files = build_tree(source, tree, args.verbose)

        # the check runs before the version is set, the loader would differ by that string
        if args.verify:
            verify_tree(source, tree, files, args.luajit)

        version = None
        if args.version is not None:
            version = args.version[1:] if args.version.startswith("v") else args.version
            if SEMVER.match(version) is None:
                raise SystemExit("version %r is not semver (1.2.3, 1.2.3-beta.1)" % args.version)

            set_version(tree, version)

        if not args.no_zip:
            output = args.output or Path("%s-%s.zip" % (ADDON_NAME, version or "dev"))
            write_zip(tree, files, output, ADDON_NAME)

    return 0


if __name__ == "__main__":
    sys.exit(main())
