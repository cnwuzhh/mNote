#!/usr/bin/env python3
"""Builds mNote's offline dictionaries (assets/dict/*.idx / *.dat).

Sources (download them into DATA, default ~/dictdata):
  ecdict.csv                 ECDICT (MIT) https://github.com/skywind3000/ECDICT
  jmdict-eng.json.zip        JMdict via jmdict-simplified (CC BY-SA 4.0, EDRDG)
                             https://github.com/scriptin/jmdict-simplified/releases
  ja_zh.jsonl                Chinese Wiktionary, Japanese entries, via kaikki.org
                             (CC BY-SA 4.0) https://kaikki.org/zhwiktionary/日語/
Needs: opencc (pip install opencc-python-reimplemented) for 繁→简.

Format of each dictionary (little endian):
  NAME.dat  concatenated UTF-8 JSON records
  NAME.idx  b"MDX1", u32 n, then n × (u32 keyOffset, u32 recOffset, u32 recLen,
            u8 form), then the key area (UTF-8 keys, each followed by 0).
            Entries are sorted by key bytes, so the app binary-searches without
            loading the dictionary. Several entries may share a key.
"""
import csv, json, os, re, struct, sys, zipfile
from collections import defaultdict

DATA = os.path.expanduser(os.environ.get("DICT_DATA", "~/dictdata"))
OUT = sys.argv[1] if len(sys.argv) > 1 else "assets/dict"
os.makedirs(OUT, exist_ok=True)

# ECDICT exchange codes → index form codes (the app explains them).
EN_FORMS = {"p": 1, "d": 2, "i": 3, "3": 4, "s": 5, "r": 6, "t": 7}


def write_dict(name, entries):
    """entries: list of (key, record_json_str, form)."""
    recs, rec_pos, dat = {}, {}, bytearray()
    for _, rec, _ in entries:
        if rec not in rec_pos:
            b = rec.encode("utf-8")
            rec_pos[rec] = (len(dat), len(b))
            dat += b
    items = sorted({(k.encode("utf-8"), rec, f) for k, rec, f in entries}, key=lambda x: (x[0], x[2]))
    keys = bytearray()
    key_pos = {}
    table = bytearray()
    for k, rec, f in items:
        if k not in key_pos:
            key_pos[k] = len(keys)
            keys += k + b"\0"
        o, l = rec_pos[rec]
        table += struct.pack("<IIIB", key_pos[k], o, l, f)
    with open(f"{OUT}/{name}.idx", "wb") as fh:
        fh.write(b"MDX1" + struct.pack("<I", len(items)) + table + keys)
    with open(f"{OUT}/{name}.dat", "wb") as fh:
        fh.write(dat)
    print(f"{name}: {len(items)} keys, {len(rec_pos)} records, idx {os.path.getsize(f'{OUT}/{name}.idx')/1e6:.1f} MB, dat {len(dat)/1e6:.1f} MB")


# ---------------- English → Chinese (ECDICT) ----------------
def build_en():
    entries = []
    kept = 0
    for r in csv.DictReader(open(f"{DATA}/ecdict.csv", encoding="utf-8")):
        w = r["word"].strip()
        tr = r["translation"].strip()
        if not tr or not re.fullmatch(r"[A-Za-z][A-Za-z'\-]*( [A-Za-z][A-Za-z'\-]*){0,3}", w):
            continue
        tagged = bool(r["tag"].strip()) or (r["collins"] or "0") != "0" or (r["oxford"] or "0") != "0"
        freq = int(r["frq"] or 0) > 0 or int(r["bnc"] or 0) > 0
        phrase = " " in w
        if phrase and not (tagged or (int(r["frq"] or 0) > 0 and int(r["bnc"] or 0) > 0)):
            continue
        if not phrase and not (tagged or freq):
            continue
        lines = [l.strip() for l in tr.replace("\\n", "\n").split("\n") if l.strip()]
        lines = [l for l in lines if not l.startswith("[网络]")][:6] or lines[:2]
        ex = dict(p.split(":", 1) for p in r["exchange"].split("/") if ":" in p)
        rec = {"w": w, "t": lines}
        if r["phonetic"].strip():
            rec["p"] = r["phonetic"].strip()
        if ex.get("0") and ex["0"].lower() != w.lower():
            rec["l"] = ex["0"]  # this entry is itself a form of …
        recj = json.dumps(rec, ensure_ascii=False, separators=(",", ":"))
        entries.append((w.lower(), recj, 0))
        for code, form in EN_FORMS.items():
            for f in (ex.get(code) or "").split(","):
                f = f.strip().lower()
                if f and f != w.lower() and re.fullmatch(r"[a-z'\-]+", f):
                    entries.append((f, recj, form))
        kept += 1
    print("EN entries kept", kept)
    write_dict("en_zh", entries)


# ---------------- Japanese → Chinese (JMdict + Wiktionary zh) ----------------
def build_ja():
    import opencc
    t2s = opencc.OpenCC("t2s")
    zh = defaultdict(list)
    for line in open(f"{DATA}/ja_zh.jsonl", encoding="utf-8"):
        e = json.loads(line)
        if e.get("pos") in ("soft-redirect", "unknown", "character", "romanization", "name"):
            continue
        for s in e.get("senses", []):
            if "form-of" in (s.get("tags") or []):
                continue
            for g in s.get("glosses", []):
                g = g.strip().strip("。")
                if not g or "\n" in g or "【" in g or len(g) > 30 or re.search(r"[ぁ-んァ-ン]", g):
                    continue
                g = t2s.convert(g)
                if g not in zh[e["word"]]:
                    zh[e["word"]].append(g)
    print("wiktionary zh words", len(zh))

    with zipfile.ZipFile(f"{DATA}/jmdict-eng.json.zip") as z:
        jm = json.loads(z.read(z.namelist()[0]))
    tags = jm.get("tags", {})
    entries, with_zh, kept = [], 0, 0
    for w in jm["words"]:
        kanji = [k["text"] for k in w["kanji"]]
        kana = [k["text"] for k in w["kana"]]
        common = any(k.get("common") for k in w["kanji"] + w["kana"])
        has_zh = any(k in zh for k in kanji + kana)
        short_kanji = bool(kanji) and len(kanji[0]) <= 4
        katakana = not kanji and all(re.fullmatch(r"[ァ-ヶー・]+", k) for k in kana)
        # Common words, words with a Chinese sense, short kanji words and
        # katakana loanwords: 24/25 technical terms sampled, a third smaller.
        if not (common or has_zh or short_kanji or katakana):
            continue
        senses, last_pos = [], None
        for s in w["sense"][:3]:
            gl = [g["text"] for g in s["gloss"] if g.get("lang", "eng") == "eng"][:3]
            if not gl:
                continue
            pos = list(s.get("partOfSpeech", []))[:1]  # JMdict code, e.g. n, v5k, adj-i
            sense = {"g": gl}
            if pos and pos != last_pos:
                sense["pos"] = pos
                last_pos = pos
            senses.append(sense)
        if not senses:
            continue
        kept += 1
        zhg = []
        for k in kanji + kana:
            for g in zh.get(k, []):
                if g not in zhg:
                    zhg.append(g)
        rec = {"k": kanji[:3], "r": kana[:3], "en": senses}
        if zhg:
            rec["zh"] = zhg[:6]
            with_zh += 1
        if common:
            rec["c"] = 1
        # verb / adjective class for de-inflection (godan-ru, ichidan, i-adj …)
        cls = sorted({p for s in w["sense"] for p in s.get("partOfSpeech", []) if p.startswith(("v1", "v5", "vs", "vk", "adj-i", "adj-na"))})
        if cls:
            rec["v"] = cls[:4]
        recj = json.dumps(rec, ensure_ascii=False, separators=(",", ":"))
        for key in dict.fromkeys(kanji + kana):
            entries.append((key, recj, 0 if common else 8))
    print("JA records", len(jm["words"]), "kept", kept, "with zh", with_zh)
    print("JA common entries with zh", sum(1 for k, r, f in entries if f == 0 and '"zh"' in r), "of", sum(1 for k, r, f in entries if f == 0))
    write_dict("ja_zh", entries)


if __name__ == "__main__":
    build_en()
    build_ja()
    with open(f"{OUT}/SOURCES.md", "w", encoding="utf-8") as fh:
        fh.write("""# mNote 离线词典来源

- 英→中：ECDICT（skywind3000/ECDICT），MIT License。
- 日→中：JMdict（Electronic Dictionary Research and Development Group，EDRDG），CC BY-SA 4.0，经 jmdict-simplified 转换；
  中文释义来自中文维基词典日语词条（kaikki.org 提取），CC BY-SA 4.0，已转为简体并做了清洗。
- 由 scripts/build_dicts.py 生成。对这些数据的修改同样以 CC BY-SA 4.0 提供。
""")
