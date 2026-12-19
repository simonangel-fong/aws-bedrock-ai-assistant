"""Guards the repository layout from System Design §11."""

import importlib
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent

APP_PACKAGES = [
    "chat",
    "tools",
    "sessions",
    "finance",
    "audit",
    "admin",
    "report",
    "aggregator",
    "shared",
]

TERRAFORM_MODULES = [
    "network",
    "identity",
    "api",
    "lambda",
    "data",
    "bedrock",
    "audit",
    "observability",
]


@pytest.mark.parametrize("name", APP_PACKAGES)
def test_app_package_importable(name: str) -> None:
    importlib.import_module(f"app.{name}")


@pytest.mark.parametrize("name", TERRAFORM_MODULES)
def test_terraform_module_dir_exists(name: str) -> None:
    assert (ROOT / "terraform" / "modules" / name).is_dir()


@pytest.mark.parametrize(
    "path",
    [
        "terraform/envs/demo",
        "terraform/bootstrap",
        "config/profiles",
        "config/prompts",
        "config/guardrails",
        "kb/runbooks",
        "data",
        "eval/datasets",
        "web",
        "docs/adr",
        ".github/workflows",
    ],
)
def test_top_level_dirs_exist(path: str) -> None:
    assert (ROOT / path).is_dir()
