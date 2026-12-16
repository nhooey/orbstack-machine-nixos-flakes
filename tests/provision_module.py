"""Load the provisioning CLI module for the tests."""

from __future__ import annotations

import sys
from functools import cache
from pathlib import Path
from types import ModuleType

PROJECT_ROOT = Path(__file__).parent.parent
SRC_DIR = PROJECT_ROOT / "src"


@cache
def load() -> ModuleType:
    """Return the provisioning CLI module, loading it once."""
    src_str = str(SRC_DIR)
    if src_str not in sys.path:
        sys.path.insert(0, src_str)
    from orbstack_machine_nixos_flakes import cli

    return cli
