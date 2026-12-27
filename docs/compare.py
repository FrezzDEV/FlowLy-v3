"""Build the standalone comparison from the Flutter layout captures."""
import base64
from pathlib import Path
import sys

root = Path(__file__).resolve().parent
editions = [
    ('Classic', '#f5f5f5', 'Сетка и управление из PR 29'),
    ('Refreshed', '#b49aff', 'Персональная подборка и новая палитра'),
    ('Reimagined', '#c8ff56', 'Поток и жесты полного плеера'),
]
screens = [
    ('home', 'Главная', '360 × 780'),
    ('player', 'Плеер', '360 × 780'),
    ('compact', 'Компактный плеер', '320 × 640'),
]
page = """<!doctype html><html lang="ru"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>FlowLy 3.0 — сравнение Android</title>
<style>
*{box-sizing:border-box}body{background:#101115;color:#f5f5fa;font:15px/1.45 system-ui,sans-serif;margin:0}
main{width:min(1160px,95%);margin:auto;padding:32px 12px}header{display:flex;flex-wrap:wrap;justify-content:space-between;align-items:center;border-bottom:1px solid #33353e;padding-bottom:18px;gap:14px}
h1,h2,p{margin:0}h1{letter-spacing:-1px;font-size:clamp(28px,3vw,38px)}small,p{color:#babbc6}
nav{display:flex;flex-wrap:wrap;gap:6px}label{cursor:pointer;padding:9px 14px;border-radius:28px;background:#252630;font-size:14px;font-weight:600}
input{position:absolute;opacity:0}label:has(:checked){background:#eae9f5;color:#16151b}label:has(:focus-visible){outline:3px solid #75dccb}
section{display:none;grid-template-columns:repeat(3,1fr);gap:30px;margin:18px 0}
article{text-align:center;min-width:0}h2{color:var(--tone);font-size:20px}p{font-size:13px;margin:2px 0 14px}
img{display:block;max-width:100%;max-height:72vh;width:auto;height:auto;margin:auto;border:1px solid #40414b;border-radius:20px}
footer{margin:24px 0;border-top:1px solid #33353e;padding:14px 0;color:#aaaebb;font-size:13px}
@media(max-width:720px){section{grid-template-columns:1fr}header{position:sticky;top:0;background:#101115;padding-top:10px}main{padding-top:0}label{padding:7px 8px;font-size:12px}}
@media print{section{display:grid;page-break-after:always}nav{display:none}}
"""
for key,_,_ in screens:
    page += f"main:has(#{key}:checked) .{key}" + "{display:grid}"
page += """</style><main><header><div><small>ANDROID &nbsp; / &nbsp; СРАВНЕНИЕ ИНТЕРФЕЙСОВ</small>
<h1>FlowLy 3.0</h1></div><nav aria-label="Экран">"""
for key,title,size in screens:
    selected = 'checked' if key=='home' else ''
    page+=f'<label><input type="radio" id="{key}" name="screen" {selected}>{title}</label>'
page+='</nav></header>'
for key,title,size in screens:
    page+=f'<section class="{key}">'
    for edition,color,note in editions:
        png=(root/'screens'/f'{edition.lower()}-{key}.png').read_bytes()
        data=base64.b64encode(png).decode()
        page+=f'<article style="--tone:{color}"><h2>{edition}</h2><p>{note}</p><img alt="{edition} · {title}, {size}" src="data:image/png;base64,{data}"><small>{size}</small></article>'
    page+='</section>'
page+='''<footer>Снимки Flutter с тестовыми данными. Главная показана до импорта музыки. В плеере использованы тестовое название и заглушка обложки. Реальное воспроизведение и движения можно проверить в APK.</footer></main></html>'''
Path(sys.argv[1]).write_text(page, encoding='utf-8')
