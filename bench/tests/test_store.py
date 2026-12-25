"""Unit tests for storage: atomic writes, strict validation, safe defaults."""

from __future__ import annotations

import json

import pytest

from pkg.errors import InvalidDataError
from pkg.models import InstalledRecord
from pkg.store import Store


def test_missing_files_give_safe_defaults(tmp_path):
    store = Store(tmp_path / "fresh")
    assert store.load_config() == {}
    assert store.load_repos() == []
    assert store.load_installed() == {}
    assert not (tmp_path / "fresh").exists()  # reads never create the directory


def test_atomic_write_leaves_no_temp_files(tmp_path):
    store = Store(tmp_path)
    store.write_json_atomic(tmp_path / "installed.json", {"a": 1}, "installed state")
    assert json.loads((tmp_path / "installed.json").read_text(encoding="utf-8")) == {
        "a": 1
    }
    assert [p.name for p in tmp_path.iterdir()] == [
        "installed.json"
    ]  # no .pkg-*.tmp leftovers


def test_atomic_write_is_sorted_and_stable(tmp_path):
    store = Store(tmp_path)
    store.write_json_atomic(tmp_path / "f.json", {"b": 1, "a": 2}, "file")
    first = (tmp_path / "f.json").read_bytes()
    store.write_json_atomic(tmp_path / "f.json", {"a": 2, "b": 1}, "file")
    assert (tmp_path / "f.json").read_bytes() == first  # deterministic byte output


def test_malformed_json_is_rejected_with_path(tmp_path):
    bad = tmp_path / "bad.json"
    bad.write_text("{oops", encoding="utf-8")
    store = Store(tmp_path)
    with pytest.raises(InvalidDataError) as excinfo:
        store.read_json(bad, "test file")
    assert str(bad) in str(excinfo.value)


def test_empty_json_file_reads_as_empty_object(tmp_path):
    empty = tmp_path / "empty.json"
    empty.write_text("   ", encoding="utf-8")
    assert Store(tmp_path).read_json(empty, "test file") == {}


def test_installed_state_rejects_mismatched_names(tmp_path):
    store = Store(tmp_path)
    data = {
        "alpha": {
            "name": "beta",
            "version": "1.0.0",
            "repo": "main",
            "dependencies": [],
        }
    }
    (tmp_path / "installed.json").write_text(json.dumps(data), encoding="utf-8")
    with pytest.raises(InvalidDataError) as excinfo:
        store.load_installed()
    assert "mismatched" in str(excinfo.value)


def test_installed_state_roundtrip_preserves_records(tmp_path):
    store = Store(tmp_path)
    record = InstalledRecord(
        name="alpha", version="1.0.0", repo="main", dependencies=["beta"]
    )
    store.save_installed({"alpha": record})
    loaded = store.load_installed()
    assert loaded["alpha"] == record


def test_repos_registry_rejects_wrong_shape(tmp_path):
    store = Store(tmp_path)
    (tmp_path / "repos.json").write_text(
        json.dumps({"repos": [{"name": "x"}]}), encoding="utf-8"
    )
    with pytest.raises(InvalidDataError):
        store.load_repos()


def test_unicode_and_spaces_in_data_dir(tmp_path):
    data_dir = tmp_path / "dâta dir"
    store = Store(data_dir)
    store.save_config({"default_repo": "maïn"})
    assert store.load_config() == {"default_repo": "maïn"}