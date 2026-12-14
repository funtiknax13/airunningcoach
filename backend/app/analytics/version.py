"""Release provenance only: no environment dumps, tokens or remote git calls."""
import re
import subprocess
from pathlib import Path


def release_version(configured=None):
    def valid(value):
        return isinstance(value, str) and value.lower() not in {'unknown', 'local', ''} and bool(re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9._+-]{0,99}', value))
    if valid(configured):
        return configured, 'configuration'
    backend = Path(__file__).resolve().parents[2]
    try:
        value = (backend / 'BUILD_VERSION').read_text(encoding='utf-8').strip()
        if valid(value): return value, 'image_build_argument'
    except OSError:
        pass
    repo = backend.parent
    if (repo / '.git').exists():
        try:
            result = subprocess.run(['git', '-C', str(repo), 'rev-parse', 'HEAD'],
                capture_output=True, text=True, timeout=2, check=True)
            if re.fullmatch(r'[a-f0-9]{40,64}', result.stdout.strip()):
                return result.stdout.strip(), 'local_git_commit'
        except (OSError, subprocess.SubprocessError):
            pass
    return 'unknown', 'unavailable'
