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
q.add(3560,"plan_update",plan=[dict(status="completed"),dict(status="pending")])
q.data+=b'{"incomplete"'
assert "50%" in q.report(3561)[1]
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
    assert set(translations) == {"ru", "en", "es"}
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
print('Translation and audio bounds tests passed')
latest={}
b.track_usage(latest, {"info":{"model_context_window":10000,"last_token_usage":{"total_tokens":9501}},
    "rate_limits":{"primary":{"window_minutes":300,"used_percent":95},
                   "secondary":{"window_minutes":10080,"used_percent":99}}}, {"title":"Demo","id":"one"}, 100)
assert latest["account/300"]["left"]==5 and latest["account/10080"]["left"]==1
assert latest["context/one"]["left"]==4.99
print("Usage sample tests passed")
