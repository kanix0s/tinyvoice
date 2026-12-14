"""Black-box tests for the packaged worker. Use --apple for on-device inference."""
from pathlib import Path
import json
import os
import statistics
import subprocess
import sys
import tempfile
import time
import re

root = Path(__file__).resolve().parents[2]
app = root / 'build/TinyVoice.app'
helpers = app / 'Contents/Helpers'
apple = helpers / 'apple-cleanup'
model = root / 'build/Models/ggml-tiny-q5_1.bin'
sample = (root / 'tests/testdata/speech-model-check.pcm').read_bytes()

def run(audio, recognition, cleanup=None, pcm=False, language="en"):
    args = [helpers/'tinyvoice-core', '-json', '-model', model, '-whisper', recognition, '-lang', language]
    if cleanup:
        args.extend(['-cleanup', cleanup])
    if pcm:
        args.append('-pcm')
    result = subprocess.run(args, input=audio, capture_output=True, check=True, timeout=12)
    return json.loads(result.stdout)

def script(directory, name, command):
    path = Path(directory) / name
    path.write_text('#!/bin/sh\n' + command + '\n')
    path.chmod(0o700)
    return path

def apple_suite(recognizer):
    subprocess.run([apple, '--available'], check=True)
    cases = [
        ('Um can you send the report to Priya on Tuesday sorry Thursday by five', 'Can you send the report to Priya on Thursday by five?'),
        ('Uh the price is fifteen dollars no fifty dollars.', 'The price is $50.'),
        ('Please do not deploy until Friday.', 'Please do not deploy until Friday.'),
        ('Uh I I think it works', 'I think it works.'),
        ('Um bring apples bananas and pears', 'Bring apples, bananas and pears.'),
        ('Please keep the order number A402.', 'Please keep the order number A402.'),
        ('Um email taylor@example.org now', 'Email taylor@example.org now.'),
        ('Uh send the file to Alex not Jamie', 'Send the file to Alex, not Jamie.'),
        ('Um the function is `read_config`', 'The function is `read_config`.'),
        ('Um thanks rocket emoji', 'Thanks 🚀.'),
    ]
    for name in ['Sam', 'Priya', 'Jane', 'Taylor', 'Morgan']:
        for text, expected in [
            ('Um ask {} to call back', 'Ask {} to call back.'),
            ('Uh tell {} Monday sorry Tuesday', 'Tell {} Tuesday.'),
            ('Tell {} the total is $10 no $12', 'Tell {} the total is $12.'),
            ('Do not call {} today', 'Do not call {} today.'),
            ('Uh send {} the ID AX123', 'Send {} the ID AX123.'),
            ('Um send {} bread coffee and tea', 'Send {} bread, coffee and tea.'),
            ('Uh {} said visit https://example.org/docs', '{} said visit https://example.org/docs.'),
            ('Um can {} check the build', 'Can {} check the build?'),
            ('I I told {} to wait', 'I told {} to wait.'),
            ('Please tell {} never to share the key', 'Please tell {} never to share the key.'),
        ]:
            cases.append((text.format(name),expected.format(name)))
    times = []
    passed = skipped = 0
    for text, expected in cases:
        start = time.monotonic()
        result = run(text.encode(), recognizer, apple)
        times.append(time.monotonic()-start)
        skipped += result['fallback']
        def words(s):
            return re.findall(r'[\w$]+|🚀', s.lower())
        if words(result['text']) == words(expected):
            passed += 1
        else:
            print('Mismatch:',text,'=>',result['text'],flush=True)
    print(f'{passed}/{len(cases)} matched expected words, {skipped} fallbacks, median {statistics.median(times):.2f}s')
    if passed < 0.9 * len(cases):
        raise SystemExit('Below cleanup acceptance threshold')

subprocess.run(['codesign','--verify','--deep','--strict',app],check=True)
with tempfile.TemporaryDirectory() as tmp:
    echo = script(tmp,'recognize','cat')
    for command in ['exit 1','exit 0',"echo 'Pay $200'",'exec sleep 6']:
        cleanup = script(tmp,'cleanup',command)
        assert run(b'Pay five euros', echo, cleanup) == dict(text='Pay €5', original='Pay €5', fallback=True)
    cleanup = script(tmp,'cleanup','echo "Hello."')
    assert run(b'Um hello',echo,cleanup) == dict(text='Hello.', original='Um hello', fallback=False)
    # A canceled job must produce no fallback and must reap the active child.
    marker = Path(tmp)/'started'
    slow = script(tmp, 'slow', f'echo $$ > "{marker}"\nexec sleep 10')
    for stage in ['recognition','cleanup']:
        marker.unlink(missing_ok=True)
        args = [helpers/'tinyvoice-core','-model',model,'-whisper',slow if stage=='recognition' else echo,
                '-cleanup',slow,'-json']
        with subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as job:
            job.stdin.write(b'Hello there')
            job.stdin.close()
            for _ in range(200):
                if marker.exists() and marker.stat().st_size:
                    break
                time.sleep(.01)
            job.terminate()
            assert job.wait(timeout=2) != 0 and not job.stdout.read()
            pid = int(marker.read_text())
            try:
                os.kill(pid, 0)
            except ProcessLookupError:
                continue
            raise AssertionError(f'{stage} child survived cancellation')
    if model.exists():
        auto = run(sample, helpers/'whisper-cli', pcm=True, language="auto")
        assert "lazy dog" in auto["text"].lower() and auto["text"] == auto["original"], auto
        check = run(sample,helpers/'whisper-cli',apple if '--apple' in sys.argv else None,True)
        print(check,flush=True)
        assert 'lazy dog' in check['text'].lower()
    if '--apple' in sys.argv:
        apple_suite(echo)
