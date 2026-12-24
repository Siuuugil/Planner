import os, re, subprocess, time, html
PKG = 'com.siuuugil.game_planner'
os.makedirs('shots', exist_ok=True)
def adb(*a, text=True): return subprocess.run(['adb', *a], capture_output=True, text=text, timeout=120).stdout
n = 0
def shot(name):
    global n; n += 1
    open(f'shots/{n:02d}-{name}.png', 'wb').write(adb('exec-out', 'screencap', '-p', text=False))
def nodes():
    adb('shell', 'uiautomator', 'dump', '/sdcard/d.xml')
    x = adb('shell', 'cat', '/sdcard/d.xml')
    out = []
    for m in re.finditer(r'<node [^>]*>', x):
        g = lambda k: html.unescape((re.search(rf' {k}="([^"]*)"', m[0]) or [0, ''])[1])
        b = list(map(int, re.findall(r'\d+', g('bounds'))))
        out.append((g('text') or g('content-desc'), b))
    return out
def find(pat, wait=60):
    end = time.time() + wait
    while True:
        l = nodes()
        for t, b in l:
            if re.search(pat, t): return t, b
        if time.time() > end:
            shot('못찾음'); print('보이는 것:', [t for t, _ in l if t]); raise SystemExit(f'없음: {pat}')
        time.sleep(1)
def tap(pat, wait=60):
    t, b = find(pat, wait); print('누름', repr(t)); adb('shell', 'input', 'tap', str((b[0]+b[2])//2), str((b[1]+b[3])//2))
def version(): return int(re.search(r'versionCode=(\d+)', adb('shell', 'dumpsys', 'package', PKG))[1])
try:
    print(adb('install', 'build/app/outputs/flutter-apk/app-release.apk'))
    adb('shell', 'pm', 'grant', PKG, 'android.permission.POST_NOTIFICATIONS')
    print('처음 번호', version()); assert version() == 1
    # 화면 글을 읽을 수 있게 접근성을 켠다
    adb('shell', 'monkey', '-p', PKG, '-c', 'android.intent.category.LAUNCHER', '1'); time.sleep(12); shot('켜짐')
    find('새 버전이 나왔어요'); shot('아래줄')
    tap(r'^업데이트$'); time.sleep(1.5); shot('받는중')
    find('처음 한 번만', 180); shot('허용안내')
    tap('허용하러 가기'); time.sleep(4); shot('허용화면')
    tap(r'Allow from this source|허용'); time.sleep(2); shot('허용켬')
    if adb('shell', 'pidof', PKG).strip() == '': print('허용을 켜면서 앱이 꺼짐')
    adb('shell', 'input', 'keyevent', 'BACK'); time.sleep(4); shot('돌아옴')
    if not any(re.fullmatch('Update|Install|업데이트|설치', t) and b[1] > 0 for t, b in nodes()):
        adb('shell', 'monkey', '-p', PKG, '-c', 'android.intent.category.LAUNCHER', '1'); time.sleep(10); tap('^(업데이트|설치)$')
    tap(r'^(Update|Install)$', 60); time.sleep(3); shot('설치중')
    end = time.time() + 90
    while version() == 1 and time.time() < end: time.sleep(2)
    print('뒤 번호', version()); assert version() > 1, '안 바뀜'
    time.sleep(3); shot('설치됨')
    adb('shell', 'monkey', '-p', PKG, '-c', 'android.intent.category.LAUNCHER', '1'); time.sleep(12); shot('새버전')
    assert adb('shell', 'pidof', PKG).strip(), '새 버전이 안 켜짐'
finally:
    open('shots/log.txt', 'w').write(adb('logcat', '-d', '-t', '1500', '*:W', 'flutter:V'))
