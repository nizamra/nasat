"""Initialize a new installation once. Existing inputs are never regenerated."""

import secrets
import string
import subprocess
from pathlib import Path

import yaml


def credential():
    return "".join(secrets.choice(string.ascii_letters + string.digits) for _ in range(40))


def initialize(path):
    if path.is_symlink() or not path.is_file():
        raise SystemExit("Expected the existing private Nasat secrets.yaml file.")
    with path.open("r+b") as stream:
        raw = stream.read()
        try:
            current = yaml.safe_load(raw)
        except yaml.YAMLError:
            raise SystemExit("Expected a single YAML mapping. No changes made.") from None
        if not isinstance(current, dict) or raw.rstrip().endswith(b"..."):
            raise SystemExit("Expected an open YAML mapping. No changes made.")
        if "OPSDECODED_SECRETS" in current:
            print("Existing OPSDECODED_SECRETS preserved.")
            return
        scopes = {}
        for role in ("api", "migration", "worker", "renderer", "publisher"):
            entry = {"DATABASE_PASSWORD": credential()}
            if role == "api":
                entry.update(ADMIN_TOKEN=credential(), INTERNAL_API_TOKEN=credential())
            if role in ("api", "renderer", "publisher"):
                entry.update(S3_ACCESS_KEY="opsdecoded-" + role, S3_SECRET_KEY=credential())
            scopes[role] = entry
        block = yaml.safe_dump({"OPSDECODED_SECRETS": scopes}, sort_keys=False)
        suffix = b"\n" + block.encode("ascii")
        if yaml.safe_load(raw + suffix) != {**current, "OPSDECODED_SECRETS": scopes}:
            raise SystemExit("Unable to preserve controller inputs.")
        stream.write(suffix)
    print("Initialized five component scopes in the ignored controller file.")


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]
    path = root / "kubeconfig/secrets.yaml"
    subprocess.run(
        ["git", "check-ignore", "-q", "kubeconfig/secrets.yaml"], cwd=root, check=True
    )
    initialize(path)
