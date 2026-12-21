"""Pretendard 글꼴을 앱에 필요한 글자만 남겨 줄인다 (13MB → 약 3MB).

남기는 것: 라틴·기호·한글 자모, KS X 1001 한글 2,350자, 그리고 lib/에 적힌 한글 전부.
없는 글자(드문 음절)는 기기 글꼴로 대신 그려진다 (Android·Windows 시스템 글꼴, 웹은 Noto).

사용: pip install fonttools
      python tool/subset_fonts.py <원본 Pretendard ttf 폴더>
원본: https://github.com/orioncactus/pretendard 릴리스의 public/static/*.ttf
"""
import pathlib, re, subprocess, sys

root = pathlib.Path(__file__).resolve().parent.parent
src = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else root / 'assets/fonts'
out = root / 'assets/fonts'

chars = set(range(0x20, 0x250)) | set(range(0x2000, 0x2C00)) | set(range(0x3000, 0x3040))
chars |= set(range(0x3131, 0x318F)) | set(range(0x3200, 0x3400)) | set(range(0xFF00, 0xFFEF))
for hi in range(0xB0, 0xC9):
    for lo in range(0xA1, 0xFF):
        try:
            chars.add(ord(bytes([hi, lo]).decode('euc-kr')))
        except UnicodeDecodeError:
            pass
for p in list((root / 'lib').rglob('*.dart')) + list((root / 'test').rglob('*.dart')):
    chars |= {ord(c) for c in re.findall('[\uac00-\ud7a3]', p.read_text(encoding='utf-8'))}

uni = root / 'build' / 'font_unicodes.txt'
uni.parent.mkdir(exist_ok=True)
uni.write_text('\n'.join('U+%04X' % c for c in sorted(chars)))
for w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']:
    f = src / f'Pretendard-{w}.ttf'
    tmp = out / f'.Pretendard-{w}.tmp.ttf'
    subprocess.run(['pyftsubset', str(f), f'--unicodes-file={uni}', f'--output-file={tmp}',
                    '--layout-features=*', '--no-hinting', '--desubroutinize'], check=True)
    tmp.replace(out / f'Pretendard-{w}.ttf')
    print(w, (out / f'Pretendard-{w}.ttf').stat().st_size)
