#!/usr/bin/env python3
"""فحص كلمات لعبة «متخفّي»: python3 tool/check_words.py [ملف]. بيرجع 1 إذا في غلط."""
import json
import re
import sys
from pathlib import Path

PATH = Path(__file__).resolve().parent.parent / "android/app/src/main/assets/mutakhaffi.json"
CATS = [
    ("object", "جماد"), ("country", "بلاد"), ("plant", "نبات"), ("job", "وظيفة"),
    ("history", "شخصيات تاريخية"), ("famous", "شخصيات مشهورة"), ("food", "طعام"), ("animal", "حيوان"),
]
GROUPS, WORDS, MIN_CAT, MAX_WORD, MAX_HINT = (6, 9), (10, 16), 70, 22, 26
OK = re.compile(r"[ء-غف-ي]+(?: [ء-غف-ي]+)*")  # حروف عربية ومسافة وحدة، بلا تشكيل ولا تطويل
STOP = {"في", "من", "على", "ما", "لها", "غير", "بلا", "بعدها", "عرب"}


def norm(s):
    """نفس الكلمة بإملاء تاني = نفس النتيجة (همزات، ة/ه، ى/ي، ال التعريف، المسافات)."""
    s = re.sub("[أإآٱ]", "ا", s).replace("ة", "ه").replace("ى", "ي").replace("ؤ", "و").replace("ئ", "ي").replace("ء", "")
    return [t[2:] if t.startswith("ال") and len(t) > 4 else t for t in s.split()]


def hint_tokens(s):
    out = set()
    for t in s.split():
        if t in STOP:
            continue
        out.update(norm(t))
        if t.startswith("و") and len(t) > 3:
            out.update(norm(t[1:]))
    return out


def check(data):
    errs = []
    if not isinstance(data, dict) or set(data) != {"v", "cats"} or data["v"] != 1 or not isinstance(data["cats"], list):
        return ["الشكل العام غلط"], []
    got = [(c.get("key"), c.get("label")) for c in data["cats"]]
    if got != CATS:
        errs.append(f"الفئات أو ترتيبها غلط: {got}")
    all_words = {"".join(norm(w)) for c in data["cats"] for g in c["groups"] for w in g["words"]}
    hints, counts = set(), []
    for c in data["cats"]:
        key, seen, n = c["key"], {}, 0
        if set(c) != {"key", "label", "groups"}:
            errs.append(f"{key}: حقول غلط")
        if not GROUPS[0] <= len(c["groups"]) <= GROUPS[1]:
            errs.append(f"{key}: عدد المجموعات {len(c['groups'])}")
        for g in c["groups"]:
            hint, words = g["hint"], g["words"]
            at = f"{key}/{hint}"
            if set(g) != {"hint", "words"}:
                errs.append(f"{at}: حقول غلط")
            if not OK.fullmatch(hint) or len(hint) > MAX_HINT:
                errs.append(f"{at}: تلميح فيه حرف ممنوع أو طويل")
            hk = "".join(norm(hint))
            if hk in hints:
                errs.append(f"{at}: تلميح مكرر")
            hints.add(hk)
            if hk in all_words:
                errs.append(f"{at}: التلميح نفسه كلمة باللعبة")
            if not WORDS[0] <= len(words) <= WORDS[1]:
                errs.append(f"{at}: عدد الكلمات {len(words)}")
            for w in words:
                n += 1
                if not isinstance(w, str) or not OK.fullmatch(w) or not 2 <= len(w) <= MAX_WORD:
                    errs.append(f"{at}: كلمة غير مسموحة «{w}»")
                    continue
                k = "".join(norm(w))
                if k in seen:
                    errs.append(f"{at}: «{w}» مكررة مع «{seen[k]}»")
                seen[k] = w
                if hint_tokens(hint) & set(norm(w)):
                    errs.append(f"{at}: التلميح بيفضح «{w}»")
        if n < MIN_CAT:
            errs.append(f"{key}: {n} كلمة بس")
        counts.append((key, len(c["groups"]), n))
    return errs, counts


def main():
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else PATH
    try:
        errs, counts = check(json.loads(path.read_text(encoding="utf-8")))
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as e:
        errs, counts = [f"ما انقرا الملف: {e!r}"], []
    for key, groups, n in counts:
        print(f"{key:8} {groups} groups {n:4} words")
    print(f"total    {sum(c[2] for c in counts)}")
    for e in errs:
        print("ERROR", e)
    return 1 if errs else 0


if __name__ == "__main__":
    sys.exit(main())
