import sys, json, io
from datetime import datetime, timezone
sys.path.insert(0,sys.argv[1])
import codex_bridge as b

class Log:
    data = b""
    def open(self, mode):
        return io.BytesIO(self.data)
    def add(self,t,kind,**payload):
        self.data += json.dumps(dict(timestamp=datetime.fromtimestamp(t,timezone.utc).isoformat(),
            type="event_msg",payload=dict(type=kind,**payload))).encode()+b"\n"
    def report(self,t):
        return b.active_turn(self,t)

p=Log()
p.add(100,"task_started")
p.add(120,"item_completed",item=dict(type="AgentMessage",phase="commentary",
    content=[dict(type="Text",text="Готово 2 из 5 этапов. token=hidden")]))
p.add(130,"item_completed",item=dict(type="Reasoning",text="hidden"))
detail=p.report(220)[1]
assert "40%" in detail and "3 мин" in detail and "hidden" not in detail
assert "неизвестен" in p.report(800)[1]
p.add(100000,"thread_settings_applied")
assert not p.report(100001)
p.add(100002,"turn_aborted")
assert not p.report(100003)
q=Log()
for i in range(5):
    q.add(1000+i*500,"task_started")
    q.add(1300+i*500,"task_complete")
assert not q.report(3500)
q.add(3500,"task_started")
assert "4 мин" in q.report(3560)[1]
assert "▰▰▱▱▱▱▱▱▱▱ ≈20%" in q.report(3560)[1]
for seconds in (0, 60, 300, 3600):
    live=b.live_fields({"start":100}, [300], None, 100+seconds, True)
    assert 0 <= live["estimate_pct"] < 100 and live["remaining"] > 0
assert b.live_fields({"start":100}, [], None, 160, True)["remaining"] is None
assert b.live_fields({"start":100}, [300], None, 160, False)["estimate_pct"] is None
assert b.live_fields({"start":100}, [300], (0, 4), 160, True)["remaining"] == 240
q.add(3560,"plan_update",plan=[dict(status="completed"),dict(status="pending")])
q.data+=b'{"incomplete"'
assert "▰▰▰▰▰▱▱▱▱▱ 50%" in q.report(3561)[1]
b.titles=lambda:{}
b.session_paths=lambda:[]
assert "нет активных" in b.active_chats()["pages"][0]
b.session_paths=lambda:[q]*50
b.metadata=lambda path:dict(id="abc",cwd="chat")
b.time.time=lambda:3561
pages=b.active_chats()["pages"]
assert len(pages)>1 and sum(page.count("50%") for page in pages)==50
print("Active chat tests passed")
import string
import voice
for translations in b.LABELS.values():
    assert set(translations) == {"ru", "en", "es", "de", "fr", "pt", "uk"}
    assert all(value.strip() for value in translations.values())
    fields = [sorted(k for _, k, _, _ in string.Formatter().parse(t) if k is not None)
              for t in translations.values()]
    assert fields[0] == fields[1] == fields[2]
for lang,note,expected in [('en','Completed 2 of 5 steps','Plan progress'),
                           ('es','Completados 2 de 5 pasos','Progreso del plan')]:
    b.LANGUAGE=lang
    p=Log()
    p.add(100,'task_started')
    p.add(120,'item_completed',item=dict(type='AgentMessage',phase='commentary',
          content=[dict(type='Text',text=note)]))
    assert expected in p.report(220)[1] and '40%' in p.report(220)[1]
for data in [b'',b'not an audio file',b'OggS'+bytes(voice.MAX_BYTES)]:
    try:
        voice.decode(data)
    except ValueError:
        continue
    raise AssertionError('Invalid recording accepted')
for code, word in [('de','Passwort'),('fr','Mot de passe'),('pt','Senha'),('uk','Пароль')]:
    b.LANGUAGE=code
    assert b.brief_result(word + '=hidden123') == word + ' ' + b.label('redacted')
    assert 'hidden123' not in str(b.result_content('ID|'+word+'\n---|---\n1|hidden123'))
print('Translation and audio bounds tests passed')
latest={}
b.track_usage(latest, {"info":{"model_context_window":10000,"last_token_usage":{"total_tokens":9501}},
    "rate_limits":{"primary":{"window_minutes":300,"used_percent":95},
                   "secondary":{"window_minutes":10080,"used_percent":99}}}, {"title":"Demo","id":"one"}, 100)
assert latest["account/300"]["left"]==5 and latest["account/10080"]["left"]==1
assert latest["context/one"]["left"]==4.99
print("Usage sample tests passed")

import importlib, tempfile
from pathlib import Path
from unittest.mock import patch, Mock
importlib.reload(b)
with tempfile.TemporaryDirectory() as root:
    directory = Path(root)
    thread = '11111111-2222-4333-8444-555555555555'
    other = '22222222-3333-4444-8555-666666666666'
    log = directory / f'rollout-{thread}_{other}.jsonl'
    def append(kind, **payload):
        with log.open('a', encoding='utf8') as stream:
            print(json.dumps(dict(type=kind, payload=payload)), file=stream)
    append('session_meta', id=thread, cwd=root, thread_source='chatgpt_handoff')
    append('event_msg', type='task_started', turn_id='a')
    append('response_item', role='user', content=[dict(text='Build a calendar')])
    append('response_item', role='developer', content=[dict(text='internal')])
    append('response_item', type='function_call_output', output='private output')
    misleading = directory / f'rollout-{other}_{thread}.jsonl'
    misleading.write_text(json.dumps(dict(type='session_meta', payload=dict(id=other, cwd=root)))+'\n', encoding='utf8')
    b.session_paths = lambda: [misleading, log]
    assert b.session_path(thread) == log
    assert b.session_path(other) == misleading
    b.session_paths = lambda: [log]
    assert b.session_path(other) is None
    b.titles = lambda: {thread:'Project'}
    b.find_codex = lambda: 'codex.exe'
    b.JOBS = directory / 'jobs'
    request = dict(op='fresh', thread=thread, message=101)
    with patch.object(b.subprocess,'Popen') as runner:
        runner.return_value.stdin = Mock(wraps=io.BytesIO())
        runner.return_value.stdin.__enter__ = Mock()
        runner.return_value.stdin.__exit__ = Mock(return_value=False)
        assert b.resume(request)['waiting']
        data = json.loads(runner.return_value.stdin.write.call_args.args[0])
        assert 'error' in b.resume(request) and runner.call_count == 1
    def finish(seconds):
        append('event_msg', type='task_complete', turn_id='a', last_agent_message='Calendar ready')
    with patch.object(b.time,'sleep',side_effect=finish) as wait, patch.object(b,'interactive_job',return_value=True) as cli, patch.object(b.subprocess,'run') as legacy:
        assert b.deliver(data) and wait.call_count == 1 and cli.call_count == 1 and not legacy.called
        args, options, text, save = cli.call_args.args
        assert args == ['codex.exe','app-server'] and 'threadId' not in options and options['cwd']==root
        assert options['sandbox']=='read-only' and options['approvalPolicy']=='never'
        assert options['config']['sandbox_workspace_write']==dict(writable_roots=[],network_access=False)
        assert 'Build a calendar' in text and 'Calendar ready' in text
        assert 'private output' not in text and 'internal' not in text
    with patch.object(b.subprocess,'Popen') as runner:
        assert b.resume(dict(op='resume',thread=other,message=102,prompt='test'))['error']==b.label('noChat')
        assert not runner.called
        assert b.resume(dict(op='resume',thread=thread,message=103,prompt='test'))['accepted']
        job = json.loads(runner.return_value.stdin.write.call_args.args[0])
        assert job['thread']==thread and job['args'][-2]==thread and job['prompt']=='test'
print('Fresh chat handoff tests passed')
