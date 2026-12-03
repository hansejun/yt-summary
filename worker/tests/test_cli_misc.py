"""intake-token 마스킹·복사, doctor의 Supabase 점검 테스트."""

import json
import subprocess

import pytest
from typer.testing import CliRunner

from ytsum import cli
from ytsum.config import Settings, get_settings
from ytsum.db.postgres import DatabaseConfigError, connect, redact

TOKEN = "abcd1234efgh5678ijkl9012mnop3456"


@pytest.fixture
def config_path(tmp_path, monkeypatch):
    path = tmp_path / "config.json"
    monkeypatch.setenv("YTSUM_CONFIG_PATH", str(path))
    get_settings.cache_clear()
    return path


def test_마스킹은_앞뒤_4자만_남긴다():
    assert cli.mask_token(TOKEN) == "abcd…3456"
    assert cli.mask_token("short") == "*****"


def test_intake_token은_마스킹해서_보여준다(config_path):
    config_path.write_text(json.dumps({"api_token": "old", "intake_token": TOKEN}))
    result = CliRunner().invoke(cli.app, ["intake-token"])
    assert result.exit_code == 0, result.output
    assert "abcd…3456" in result.output and TOKEN not in result.output
    assert str(config_path) in result.output.replace("\n", "")


def test_intake_token_copy는_pbcopy로_전체_값을_넘기고_출력하지_않는다(config_path, monkeypatch):
    config_path.write_text(json.dumps({"intake_token": TOKEN}))
    calls = []

    def fake_run(cmd, **kwargs):
        calls.append((cmd, kwargs["input"]))
        return subprocess.CompletedProcess(cmd, 0)

    monkeypatch.setattr(cli.subprocess, "run", fake_run)
    result = CliRunner().invoke(cli.app, ["intake-token", "--copy"])
    assert result.exit_code == 0, result.output
    assert calls == [(["pbcopy"], TOKEN.encode())]
    assert TOKEN not in result.output and "복사" in result.output


def test_intake_token이_없으면_오류(config_path):
    config_path.write_text(json.dumps({"api_token": "old"}))
    result = CliRunner().invoke(cli.app, ["intake-token"])
    assert result.exit_code == 1 and "intake_token" in result.output
    config_path.unlink()
    assert CliRunner().invoke(cli.app, ["intake-token"]).exit_code == 1


def test_DB_URL이_없으면_한국어_오류(monkeypatch):
    monkeypatch.setattr("ytsum.db.postgres.get_settings", lambda: Settings(database_url=None))
    with pytest.raises(DatabaseConfigError, match="YTSUM_DATABASE_URL"):
        connect()


def test_redact는_비밀번호를_가린다():
    url = "postgresql://user:secret@host:5432/db"
    assert "secret" not in redact(f"connection failed: {url}", url)
    assert "secret" not in redact("could not connect to postgres://u:secret@h/db")


def test_doctor는_Supabase_연결과_용량을_보여준다(repo, monkeypatch):
    monkeypatch.setattr(cli, "connect", connect)
    monkeypatch.setattr(cli, "_check_cli", lambda name, args: (True, "ok"))
    result = CliRunner().invoke(cli.app, ["doctor"])
    assert result.exit_code == 0, result.output
    assert "Supabase 연결" in result.output and "500.0 MB" in result.output


def test_doctor는_테이블이_없으면_실패한다(pg_conn, monkeypatch):
    monkeypatch.setattr(cli, "connect", connect)
    monkeypatch.setattr(cli, "_check_cli", lambda name, args: (True, "ok"))
    monkeypatch.setattr(cli, "REQUIRED_TABLES", (*cli.REQUIRED_TABLES, "no_such_table"))
    result = CliRunner().invoke(cli.app, ["doctor"])
    assert result.exit_code == 1 and "no_such_table" in result.output
