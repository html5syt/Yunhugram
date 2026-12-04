"""从 Unicode CLDR release-48 生成与 Telegram 图集编号对应的检索词。"""
import json
import shutil
import sys
import xml.etree.ElementTree as ET
from pathlib import Path


root = Path(__file__).resolve().parents[1]
source = Path(sys.argv[1])
output = root / 'assets/emoji_search'
output.mkdir(exist_ok=True)
index = json.loads((root / 'assets/telegram/emoji/index.json').read_text('utf-8'))
normalize = lambda symbol: symbol.replace('\ufe0f', '').replace('\ufe0e', '')
bases = {normalize(index['symbols'][i]): i for group in index['groups'] for i in group}
for lang in ('en', 'zh'):
    terms = {}
    for name in (f'{lang}.xml', f'{lang}-derived.xml'):
        for node in ET.parse(source / name).iterfind('.//annotation'):
            emoji = bases.get(normalize(node.attrib['cp']))
            if emoji is None or not node.text or '↑↑↑' in node.text:
                continue
            titles, keys = terms.setdefault(emoji, ([], []))
            if node.get('type') == 'tts':
                titles.append(node.text.strip())
            else:
                keys.extend(term.strip() for term in node.text.split('|'))
    entries = [
        [emoji, next(iter(titles), ''), *dict.fromkeys(keys)]
        for emoji, (titles, keys) in sorted(terms.items())
    ]
    (output / f'{lang}.json').write_text(
        json.dumps(entries, ensure_ascii=False, separators=(',', ':')) + '\n',
        encoding='utf-8', newline='\n',
    )
shutil.copyfile(source / 'LICENSE', output / 'LICENSE')
