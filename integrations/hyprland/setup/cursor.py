"""Deploy the Xcursor theme used by Sonnet's desktop profile."""
import hashlib
import io
from pathlib import Path, PurePosixPath
import tarfile
import tempfile
from urllib.error import URLError
from urllib.request import urlopen

from common import DesktopError

THEME = 'macOS'
SIZE = 24
ARCHIVE = 'https://github.com/ful1e5/apple_cursor/releases/download/v2.0.1/macOS.tar.xz'
SHA256 = '9c6e5e13b068ce51a9e90a9abd6ce232ec7d25d4ceb05aa8ac76efbb99c76762'
ARCHIVE_LIMIT = 6 * 1024 * 1024


def location(paths):
    return Path(paths.env.get('HOME', str(Path.home()))) / '.icons' / THEME


def ready(theme):
    return (theme / 'index.theme').is_file() and (theme / 'cursors/left_ptr').is_file()


def install(paths):
    theme = location(paths)
    if ready(theme):
        return
    if theme.exists() or theme.is_symlink():
        raise DesktopError(f'An incomplete {THEME} cursor theme exists at {theme}. Move it aside and retry setup.')
    try:
        with urlopen(ARCHIVE, timeout=15) as response:
            archive = response.read(ARCHIVE_LIMIT + 1)
    except (URLError, OSError) as error:
        raise DesktopError(f'Could not download the {THEME} cursor theme: {error}') from error

    if len(archive) > ARCHIVE_LIMIT or hashlib.sha256(archive).hexdigest() != SHA256:
        raise DesktopError(f'The {THEME} cursor download did not match the pinned release.')

    theme.parent.mkdir(mode=0o755, parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.sonnet-cursor-', dir=theme.parent) as temporary:
        stage = Path(temporary)
        with tarfile.open(fileobj=io.BytesIO(archive), mode='r:xz') as source:
            members = [member for member in source if PurePosixPath(member.name).parts[:1] == (THEME,)]
            source.extractall(stage, members=members, filter='data')
        if not ready(stage / THEME):
            raise DesktopError(f'The {THEME} cursor release is incomplete.')
        (stage / THEME).rename(theme)
