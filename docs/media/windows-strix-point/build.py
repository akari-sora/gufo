"""Puts the recordings into replay.html, so that the page works without a server. Run in this folder: python build.py"""
import json, pathlib
d = {p.stem: json.loads(p.read_text('utf-8')) for p in sorted(pathlib.Path('.').glob('*-*.json'))}
s = pathlib.Path('replay.template.html').read_text('utf-8').replace('/*DATA*/', json.dumps(d, ensure_ascii=False).replace('</', '<\\/'))
pathlib.Path('replay.html').write_text(s, 'utf-8'); print(len(s) // 1024, 'KB', list(d))
