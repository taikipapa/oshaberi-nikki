"""Run the compiled Swift/JVM fixtures in a new, empty test output folder."""
import os
from pathlib import Path
import secrets
import subprocess
import sys

folder = Path(sys.argv[1])
folder.mkdir()
secret = ("引き継ぎ🔑" + secrets.token_hex(16) + "\n").encode()
for command in [
    [os.environ["SWIFT_TEST"], folder, "seal"],
    [os.environ["JAVA_TEST"], "-cp", os.environ["TEST_CP"], "BackupTestKt", folder],
    [os.environ["SWIFT_TEST"], folder, "open"],
]:
    subprocess.run(command, input=secret, check=True)
