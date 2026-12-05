# SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
"""Find modules that declare a binding for the public Mail transport contract."""

from pathlib import Path
import sys

import yaml


def is_mail_driver(module):
    for index in (module / "src").rglob("_index.yaml"):
        with index.open() as source:
            entries = yaml.safe_load(source)["entries"]
        for entry in entries:
            if entry.get("kind") == "contract.binding" and any(
                binding["contract"] == "kickside.mail:transport"
                for binding in entry.get("contracts", [])
            ):
                return True
    return False


for module in map(Path, sys.argv[1:]):
    if is_mail_driver(module):
        print(module)
