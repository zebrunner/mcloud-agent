#!/usr/bin/env python3
"""The tar stream of the encrypted backup of `./zebrunner.sh backup` (README.md#encrypted-backup) on stdout, for age.

  backup_tar.py --image <image> [--volume <volume>]... [file]...

The files keep their path relative to the current folder (the agent folder); a file out of it is
host/<its absolute path>. A docker volume is the inner archive volumes/<volume>.tar: `tar -c` of the volume mounted
read-only into a one-shot container of the image. Nothing is written to disk: the archive of a volume is kept in memory
(the volumes of the agent are small: an adb key, pair records) until it goes into the stream, as tar needs its size
first. A file or a volume that cannot be read is an error with its reason on stderr, exit code 1.
The standard library only.
"""

import argparse
import io
import os
import subprocess
import sys
import tarfile
import time


class BackupError(Exception):
    pass


def member_name(path):
    """The name of a file in the archive: relative to the current folder, host/<absolute path> out of it."""
    absolute = os.path.abspath(path)
    relative = os.path.relpath(absolute)
    if relative == os.pardir or relative.startswith(os.pardir + os.sep):
        return "host" + absolute
    return relative


def volume_tar(image, volume):
    """The tar of the volume: `tar -c` of a one-shot container without network, the volume read-only."""
    command = ["docker", "run", "--rm", "--network", "none", "-v", f"{volume}:/data:ro", image]
    command += ["tar", "-c", "-C", "/data", "."]
    try:
        result = subprocess.run(command, capture_output=True, check=False)
    except OSError as err:
        raise BackupError(f"docker: {err.strerror}") from err
    if result.returncode != 0:
        reason = result.stderr.decode("utf-8", "replace").strip()
        raise BackupError(f"the volume {volume} is not read: {reason or f'exit status {result.returncode}'}")
    if not result.stdout:
        raise BackupError(f"the volume {volume} is not read: an empty tar")
    return result.stdout


def write(out, image, files, volumes):
    with tarfile.open(fileobj=out, mode="w|", format=tarfile.PAX_FORMAT) as archive:
        for path in files:
            try:
                archive.add(path, arcname=member_name(path), recursive=False)
            except OSError as err:
                raise BackupError(f"{path}: {err.strerror}") from err
        for volume in volumes:
            data = volume_tar(image, volume)
            info = tarfile.TarInfo(f"volumes/{volume}.tar")
            info.size = len(data)
            info.mode = 0o600
            info.mtime = int(time.time())
            archive.addfile(info, io.BytesIO(data))


def main(args):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--image", required=True)
    parser.add_argument("--volume", action="append", default=[])
    parser.add_argument("files", nargs="*")
    options = parser.parse_args(args)
    if sys.stdout.isatty():
        print("the archive is not for a terminal: pipe it to age", file=sys.stderr)
        return 2
    write(sys.stdout.buffer, options.image, options.files, options.volume)
    sys.stdout.buffer.flush()
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except BackupError as err:
        print(err, file=sys.stderr)
        sys.exit(1)
    except BrokenPipeError:
        # age stopped (e.g. a recipient it refuses): its own error tells why
        print("the archive is not complete: its reader stopped", file=sys.stderr)
        sys.exit(1)
