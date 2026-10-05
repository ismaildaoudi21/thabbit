import importlib.util
import json
from pathlib import Path

import pytest


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "research" / "scripts" / "audit_full_tajweed.py"
PACK = ROOT / "assets" / "quran" / "warsh" / "warsh_quran_v10.json"


def _load_auditor():
    spec = importlib.util.spec_from_file_location("audit_full_tajweed", SCRIPT)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@pytest.fixture(scope="module")
def audit_result():
    module = _load_auditor()
    return module.audit(json.loads(PACK.read_text(encoding="utf-8")))


def _word_ids(audit_result, rule):
    return {site["word_id"] for site in audit_result["sites"][rule]}


def test_known_noon_and_tanwin_rules(audit_result):
    assert "1:6:3" in _word_ids(audit_result, "izhar_halqi")  # an'amta
    assert "2:2:8" in _word_ids(audit_result, "ikhfa_haqiqi")  # yunfiqun
    assert "2:7:3" in _word_ids(audit_result, "idgham_with_ghunnah")
    assert "3:144:10" in _word_ids(audit_result, "idgham_with_ghunnah")
    assert "4:99:14" in _word_ids(audit_result, "iqlab")
    assert "2:1:7" in _word_ids(audit_result, "idgham_without_ghunnah")


def test_known_mim_and_other_rules(audit_result):
    assert "2:7:10" in _word_ids(audit_result, "ikhfa_shafawi")
    assert "2:9:2" in _word_ids(audit_result, "idgham_shafawi")
    assert "1:1:1" in _word_ids(audit_result, "izhar_shafawi")
    assert "2:2:7" in _word_ids(audit_result, "qalqalah_explicit_sukun")
    assert "1:2:1" in _word_ids(audit_result, "lam_shamsiyyah")
    assert "1:1:1" in _word_ids(audit_result, "lam_qamariyyah")


def test_madd_candidates_exclude_shaddah_false_positive(audit_result):
    badal_ids = _word_ids(audit_result, "warsh_madd_badal_candidate")
    assert "1:4:1" not in badal_ids  # iyyaka: the ya is mushaddadah, not badal
    assert "2:5:4" in _word_ids(audit_result, "madd_muttasil_source_marked")
    assert "2:3:3" in _word_ids(audit_result, "madd_munfasil_source_marked")


def test_inventory_has_no_unclassified_noon_rule(audit_result):
    assert "unclassified" not in audit_result["summary"]
    assert audit_result["status"] == "source_derived_inventory_pending_qualified_warsh_review"
