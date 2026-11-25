"""Byte-preserving autoload injection for private native test stages only."""
import re


def add_private_autoload(raw: bytes, name: str, resource_path: str) -> bytes:
    assert re.fullmatch(r'[A-Za-z][A-Za-z0-9_]*', name)
    assert re.fullmatch(r'res://scripts/coop/[a-z0-9_]+\.gd', resource_path)
    lines = raw.splitlines(keepends=True)
    sections = [line for line in lines if line.rstrip(b'\r\n') == b'[autoload]']
    assert len(sections) == 1, 'Expected exactly one original autoload section'
    section = sections[0]
    newline = section[len(b'[autoload]'):]
    assert newline in [b'\n', b'\r\n']
    prefix = name.encode() + b'='
    assert not any(line.startswith(prefix) for line in lines), 'Private autoload already present'
    entry = name.encode() + b'="*' + resource_path.encode() + b'"'
    assert resource_path.encode() not in raw
    result = raw.replace(section, section + newline + entry + newline, 1)
    assert result.splitlines().count(entry) == 1
    assert result.replace(newline + entry + newline, b'', 1) == raw
    return result
