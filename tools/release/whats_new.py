"""Checks and reads whats-new.json: what each version brought, in a few everyday sentences per language.

The same texts go into latest.json, which the updater shows, and onto the release page:

    python -I whats_new.py <whats-new.json> <version> <language> [<language> ...]

prints the release page text of that version.
"""
import json
import sys
import unicodedata
from pathlib import Path

VERSIONS = 5  # the newest ones go into latest.json
LINES = range(3, 6)
LENGTH = 160


def version_number(version):
    number, _, suffix = version.partition('-')
    parts = number.split('.')
    if suffix != 'beta' or len(parts) != 3 or not all(part.isascii() and part.isdigit() for part in parts):
        raise ValueError(f'Not a version: {version!r}')
    return tuple(int(part) for part in parts)


def check(entries, version, languages):
    """The newest entries, for latest.json. Raises ValueError on anything a player shouldn't see."""
    if not isinstance(entries, list) or not entries:
        raise ValueError('The list of new things is empty')
    if entries[0].get('version') != version:
        raise ValueError(f'The first entry must be for {version}')
    numbers = [version_number(entry['version']) for entry in entries]
    if any(newer <= older for newer, older in zip(numbers, numbers[1:])):
        raise ValueError('The newest version must come first, and each version only once')
    result = []
    for entry in entries:
        name = entry['version']
        if set(entry) != {'version', *languages}:
            raise ValueError(f'{name} needs exactly these languages: {", ".join(languages)}')
        for language in languages:
            lines = entry[language]
            if not isinstance(lines, list) or len(lines) not in LINES or len(lines) != len(entry[languages[0]]):
                raise ValueError(f'{name} needs {LINES[0]} to {LINES[-1]} lines, the same number in every language: {language}')
            for line in lines:
                if (not isinstance(line, str) or not line.strip() or line != line.strip() or len(line) > LENGTH
                        or any(unicodedata.category(letter) in ('Cc', 'Cf', 'Cs', 'Co', 'Zl', 'Zp') for letter in line)):
                    raise ValueError(f'{name}, {language}: an empty, too long or badly written line: {line!r}')
        result.append({'version': name, **{language: entry[language] for language in languages}})
    return result[:VERSIONS]


def read(path, version, languages):
    return check(json.loads(Path(path).read_text(encoding='utf-8-sig')), version, languages)


def page(entry, languages):
    return '\n\n'.join('\n'.join(f'- {line}' for line in entry[language]) for language in languages) + '\n'


if __name__ == '__main__':
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    sys.stdout.reconfigure(encoding='utf-8')
    print(page(read(sys.argv[1], sys.argv[2], sys.argv[3:])[0], sys.argv[3:]), end='')
