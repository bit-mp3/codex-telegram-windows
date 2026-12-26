"""Only a definite pre-submit Desktop writer conflict may redirect a new turn."""
from pathlib import Path
import subprocess
import sys
import tempfile
from unittest.mock import patch

sys.path.insert(0,sys.argv[1])
import codex_bridge as b

thread = "00000000-0000-0000-0000-000000000022"
prompt = "--extra\nnew text"
server = """
import json,sys
for line in sys.stdin:
    r=json.loads(line)
    if r['method']=='initialized':
        continue
    if r['id']==FAIL_ID:
        print(json.dumps(dict(id=r['id'],error=dict(code=-32600,message='ERROR_TEXT'))),flush=True)
        break
    print(json.dumps(dict(id=r['id'],result=dict(thread=dict(id='THREAD')))),flush=True)
""".replace("THREAD",thread)

with tempfile.TemporaryDirectory() as temp:
    def test(number, error, expected, queue_code=0, fresh=False):
        code=server.replace("FAIL_ID",str(number)).replace("ERROR_TEXT",error)
        options=dict(cwd=temp,config={})
        if not fresh:
            options['threadId']=thread
        with patch.object(b.subprocess,'run',return_value=subprocess.CompletedProcess([],queue_code)) as send:
            ok=b.interactive_job([sys.executable,'-c',code],options,prompt,None)
            assert send.call_count==expected,(number,error,send.call_count)
            assert ok==bool(expected and not queue_code)
            if expected:
                assert send.call_args.args[0]==[sys.executable,'queue','--thread',thread,'--message='+prompt]
                assert not send.call_args.kwargs.get('shell')
    conflict='thread already has an active writer'
    test(2,conflict,1)
    test(2,conflict,1,1)
    test(2,'permission denied',0)
    test(2,conflict,0,fresh=True)
    test(3,conflict,0)
    test(1,conflict,0)
print("PASS Desktop writer conflict, queue rejection, no retry after turn/start")
