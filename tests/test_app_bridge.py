import json
import sys
import tempfile
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import codex_bridge as bridge

with tempfile.TemporaryDirectory() as root, patch.object(bridge, 'JOBS', Path(root)/'jobs'), patch.object(bridge.subprocess, 'run') as run:
    policy = Path(root)/'apps.json'
    allowed = 'a'*24
    packet = dict(action='open', id='b'*24, mode='all', allowed=[], path='untrusted', args='untrusted')
    assert bridge.app_command(packet)['error'] == 'appsOff'
    policy.write_text(json.dumps(dict(mode='selected', allowed=[allowed])))
    assert bridge.app_command(packet)['error'] == 'appsDenied'
    assert bridge.app_command(dict(action='catalog'))['error'] == 'appsDenied'
    assert not run.called
    run.return_value.returncode = 0
    run.return_value.stdout = b'{"opened":"App A"}'
    assert bridge.app_command(packet | dict(id=allowed)) == dict(opened='App A')
    assert json.loads(run.call_args.kwargs['input']) == dict(action='open', id=allowed, mode='selected', allowed=[allowed])
    assert 'untrusted' not in str(run.call_args)
    policy.write_text('{"mode":"all"}')
    assert bridge.app_command(packet | dict(id='..'))['error'] == 'appsDenied'
    policy.write_text('{"mode":"off"}')
    assert bridge.app_command(dict(action='running'))['error'] == 'appsOff'
    assert run.call_count == 1
print('PASS local app policy enforced, no arbitrary path, arguments or permissions')
