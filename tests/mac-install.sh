#!/bin/bash
# Offline installer checks. No token, user launchctl job or network needed.
set -eu
cd "$(dirname "$0")/.."
for script in macos/*.command; do /bin/bash -n "$script"; done
"${PYTHON:-python3}" -B - <<'PY'
import importlib.util
import io
import json
import os
import sys
from pathlib import Path
import plistlib
import subprocess as sp
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('setup_mac', 'macos/setup.py')
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

with TemporaryDirectory(dir=Path.cwd()) as temp:
    root = Path(temp) / 'Support test' / 'CodexTelegram'
    root.mkdir(parents=True)
    m.ROOT, m.APP, m.PYTHON, m.CONFIG = root, root/'app', root/'venv/bin/python', root/'config.json'
    m.CODEX, m.PLIST = root/'profile', root/'Agents/test.plist'
    old = b'Keep this line\n'
    rules = m.CODEX/'AGENTS.md'
    m.atomic(rules, old)
    cfg = dict(allowResume=True, allowFiles=True, botToken="777:fixture")
    m.set_guidance(cfg)
    m.set_guidance(cfg)
    assert rules.read_bytes().startswith(old) and rules.read_bytes().count(b'--preview-path') == 1
    assert b'--wait-answer 15' in rules.read_bytes()
    m.set_guidance(None)
    assert rules.read_bytes().strip() == old.strip()

    chat = dict(chat=dict(type='private', id=123), text='/start demo', **{'from':dict(id=123)})
    assert m.owner_id(chat,'demo') == '123'
    assert not m.owner_id(chat,'other')
    assert not m.owner_id(dict(chat,chat=dict(type='group', id=123)),'demo')
    assert not m.owner_id(dict(chat,chat=dict(type='private', id=987)),'demo')
    assert not m.owner_id(dict(chat,**{'from':dict(id=123,is_bot=True)}),'demo')
    response = SimpleNamespace(returncode=0, stdout=b'{"ok":true,"result":true}')
    with patch.object(m.sp, 'run', return_value=response) as run:
        assert m.api(cfg['botToken'], 'getMe')
        assert cfg['botToken'] not in str(run.call_args.args)
        assert cfg['botToken'].encode() in run.call_args.kwargs['input']
    with patch.object(m, 'api', side_effect=[{'id':777,'username':'sample'}, {},
            [{'update_id':5, 'message':chat}, {'update_id':6, 'message':dict(chat, chat=dict(type="private",id=456), **{'from':dict(id=456)})}]]), \
         patch.object(m.secrets,'token_hex',return_value='demo'), patch.object(m,'confirm',return_value=True), \
         patch('sys.stdout', new=io.StringIO()):
        paired = m.pair('777:fixture','456')
        assert paired['codexChatId']=='456' and paired['initialOffset']==7

    # First launch must obtain a personal token. No fallback to a bundled identity.
    with patch('builtins.input', return_value=''), patch.object(m,'confirm',return_value=True), \
         patch.object(m.getpass,'getpass',return_value='') as ask, patch.object(m.sp,'run') as network:
        try:
            m.settings({})
            raise AssertionError('Empty token accepted')
        except SystemExit as exc:
            assert 'token' in str(exc).lower() or 'токен' in str(exc).lower()
        ask.assert_called_once()
        network.assert_not_called()
        assert not m.CONFIG.exists()
    with patch('builtins.input', return_value=''), patch.object(m,'confirm',return_value=False), \
         patch.object(m.getpass,'getpass') as ask:
        assert m.settings(paired)['botToken'] == paired['botToken']
        ask.assert_not_called()
    with patch.object(m, 'api', side_effect=[{'id':777,'username':'sample'}, {},
            [{'update_id':5, 'message':chat}]]), patch.object(m.secrets,'token_hex',return_value='demo'), \
         patch.object(m,'confirm',return_value=False):
        try:
            m.pair('777:fixture','')
            raise AssertionError('Unconfirmed owner accepted')
        except SystemExit as exc:
            assert str(exc) == 'Cancelled'

    agent_calls = []
    def agent(command, check=True):
        agent_calls.append(command)
        return SimpleNamespace(stdout=b'state = running', returncode=0)

    folder = root/'temp'
    stage = folder/'stage'
    stage.mkdir(parents=True)
    m.stage_files(stage)
    pwsh = '/Applications/PowerShell 7/pwsh'
    with patch.object(m, 'agent', agent), patch.object(m, 'loaded', return_value=False), \
         patch.object(m.sp, 'run') as check, patch.object(m.time, 'sleep'):
        m.activate(stage, cfg, pwsh)
        assert agent_calls == ['bootstrap', 'print']
        assert check.call_args.args[0][-1]=='-Check'
    job = plistlib.loads(m.PLIST.read_bytes())
    assert job['RunAtLoad'] and job['KeepAlive']=={'SuccessfulExit':False} and job['Umask']==0o077
    assert job['ProgramArguments'][0]==pwsh and job['ProgramArguments'][-1]==str(root)
    assert job['EnvironmentVariables']['CODEX_TELEGRAM_AGENT']=='1'
    assert cfg['botToken'].encode() not in m.PLIST.read_bytes()
    assert json.loads(m.CONFIG.read_bytes())==cfg
    if os.name=='posix':
        assert not m.CONFIG.stat().st_mode & 0o077
    assert (m.APP/'Bot.ps1').is_file()
    stage.mkdir()
    with patch.object(m,'agent',agent), patch.object(m,'loaded',return_value=True), \
         patch.object(m.sp,'run',side_effect=sp.CalledProcessError(1,'probe')):
        try:
            m.activate(stage,dict(cfg,botToken='new'),'pwsh2')
            raise AssertionError('Expected launch validation failure')
        except sp.CalledProcessError:
            pass
    assert agent_calls[-1]=='bootstrap' and json.loads(m.CONFIG.read_bytes())==cfg
    assert (m.APP/'Bot.ps1').is_file() and plistlib.loads(m.PLIST.read_bytes())==job
if sys.platform == 'darwin':
    # Real venv, dependency install, generated property list and pwsh startup.
    # Do not register a login job or talk to Telegram in CI.
    with TemporaryDirectory() as temp:
        root = Path(temp)/'Application Support'/'CodexTelegram'
        m.ROOT, m.APP, m.PYTHON, m.CONFIG = root, root/'app', root/'venv/bin/python', root/'config.json'
        m.CODEX, m.PLIST = root/'profile', root/'Agents/test.plist'
        agent_calls.clear()
        responses = [{'id':777, 'username':'sample'}, {}, [{'update_id':5, 'message':chat}]]
        with patch.object(m,'agent',agent), patch.object(m,'loaded',return_value=False), \
             patch.object(m,'api',side_effect=responses), patch.object(m.secrets,'token_hex',return_value='demo'), \
             patch.object(m.getpass,'getpass',return_value='777:fixture') as prompt, \
             patch.object(m.sys.stdin,'isatty',return_value=True), patch('builtins.input',side_effect=['en','']), \
             patch.object(m,'confirm',side_effect=[True,True,True,False,False,False,False,False]):
            m.install()
        prompt.assert_called_once()
        assert agent_calls == ['bootstrap','print']
        assert json.loads(m.CONFIG.read_bytes())['codexChatId']=='123'
        assert (m.CONFIG.stat().st_mode & 0o777)==0o600
        sp.run(['/usr/bin/plutil','-lint',str(m.PLIST)],check=True)
        assert not any(b'777:fixture' in p.read_bytes() for p in m.APP.iterdir() if p.is_file())
print('PASS macOS installer pairing, LaunchAgent, private data, AGENTS, rollback')
PY
