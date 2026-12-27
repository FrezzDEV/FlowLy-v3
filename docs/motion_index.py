"""Generate review links to explicit motion, input, and route sites in both trees."""
from pathlib import Path
import re
import subprocess

REFERENCE = "8f72a460432a2887b25ef5667d63f4c4176f4070"
PATH = Path("docs/MOTION_INDEX.md")
RULES = [
    ("Управление временем", r"AnimationController|createTicker|Ticker\(|\.repeat\(|\.forward\(|\.reverse\(|\.animateTo\(|AnimationStyle\(|Duration\(milliseconds|transitionDuration|reverseTransitionDuration"),
    ("Отрисовка и переходы", r"Animated[A-Z]\w*\(|CurvedAnimation\(|\w+Transition\(|Tween(?:Sequence)?(?:<[^>]+>)?\(|Transform\.|CustomPaint\(|ShaderMask\(|ClipPath\(|FractionalTranslation\(|Opacity\(|ImageFilter\.blur|Interval\(|\.lerp\(|lerpDouble\(|Curves\."),
    ("Жесты, списки и навигация", r"on(?:HorizontalDrag|VerticalDrag|LongPress|DoubleTap|Scale|Pan|Reorder|Dismissed|PopInvoked|Tap)\w*\s*:|Dismissible\(|Draggable\w*\(|\w*Reorderable\w*\(|showModalBottomSheet|showDialog|showGeneralDialog|showFlowLySheet|showOptionsSheet|pushCircleReveal|PageRouteBuilder|\.push\(|\.jumpTo\(|\.animateToPage|Scrollable\.ensureVisible"),
    ("Стандартные анимации Flutter", r"NavigationBar\(|Switch(?:ListTile)?\(|Slider\(|(?:Circular|Linear)ProgressIndicator\(|InkWell\(|IconButton\(|SnackBar\(|RefreshIndicator\(|\w*Chip\(|PageView\(|TextField\(|TextFormField\("),
]
RULES = [(name, re.compile(pattern)) for name,pattern in RULES]


def git(*args):
    return subprocess.check_output(["git", *args], text=True)


def rows(rev, repo):
    for path in git("ls-tree", "-r", "--name-only", rev, "lib").splitlines():
        if not path.endswith(".dart"):
            continue
        source = git("show", f"{rev}:{path}")
        for line,code in enumerate(source.splitlines(),1):
            code = code.strip()
            if code.startswith(("//", "*")):
                continue
            for label, regex in RULES:
                if regex.search(code):
                    url = f"https://github.com/FrezzDEV/{repo}/blob/{rev}/{path}#L{line}"
                    excerpt = code[:125].replace("|", "&#124;").replace(chr(96), "'")
                    yield label, f"| [{path[4:]} · {line}]({url}) | `{excerpt}` |"
                    break


if __name__ == "__main__":
    report = ["# Индекс анимаций и жестов", "",
              "Поиск по Dart-коду двух ревизий. Каждая ссылка ведёт к исходной строке. Для обновления запустите `python3 docs/motion_index.py` в корне с доступной локальной ревизией PR 29. "
              "Один эффект может занимать несколько строк. Часть таймеров обслуживает данные. "
              "Этот указатель дополняет [описание поведения](AUDIT.md). Он не измеряет кадры, "
              "внутренние переходы Android или сторонних компонентов. Каталог examples относится к демонстрациям.", ""]
    for title,rev,repo in [("Эталон PR 29", REFERENCE, "FlowLy-v2"), ("Клиент v3", git("log","-1","--format=%H","--","lib").strip(), "FlowLy-v3")]:
        entries = list(rows(rev,repo))
        report.append(f"## {title} · {len(entries)} строк\n")
        for category,_ in RULES:
            report.extend([f"### {category}", "", "| Место | Код |", "| --- | --- |"])
            report.extend(row for label,row in entries if category == label)
            report.append("")
    PATH.write_text("\n".join(report), encoding="utf-8")
