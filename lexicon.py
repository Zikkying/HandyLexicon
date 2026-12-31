"""Extract, review and store short corrections for the Handy transcription hook."""

import difflib
import fcntl
import http.client
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time

BASE = Path.home() / "Library/Application Support/org.handylexicon.HandyLexicon"
PROTECT = re.compile(
    r"[0-9０-９零〇一二两三四五六七八九十百千万亿年月日时秒分点周刻晨晚否非不未莫勿没无别暂禁免增减强弱升降高低大小冷热开关正负]"
    r"|上午|下午|今天|明天|昨天|删除|保留|提交|停止|同意|拒绝|成功|失败"
)
WORD = re.compile(r"[A-Za-z\u4e00-\u9fff]+(?:[ .-][A-Za-z\u4e00-\u9fff]+)*")
TOKEN = re.compile(r"[A-Za-z]+(?:[.-][A-Za-z]+)*|.", re.DOTALL)
ENABLED = ("manual", "active")


def pair(src, dst):
    for word in (src, dst):
        if not isinstance(word, str) or not 2 <= len(word) <= 24 or not WORD.fullmatch(word):
            return False
        if len(word.split()) > 3 or (not word.isascii() and len(word) > 9):
            return False
    return src != dst


def needs_review(src, dst):
    return bool(PROTECT.search(src + dst)) or sorted(src) == sorted(dst)


def edits(old, new, words):
    """Keep Latin words intact and expand Chinese differences to a known word."""
    if any(c in old + new for c in "@/\\:=\n"):
        return set()
    before, after = TOKEN.findall(old), TOKEN.findall(new)
    terms = sorted({w for w in words if 2 <= len(w) <= 9 and not w.isascii()},
                   key=lambda w: (-len(w), w))
    changes = set()
    for tag, i, j, k, end in difflib.SequenceMatcher(
            None, before, after, autojunk=False).get_opcodes():
        if tag != "replace":
            continue
        src, dst = "".join(before[i:j]), "".join(after[k:end])
        if not dst.isascii():
            left, right = "".join(after[:k]), "".join(after[end:])
            for word in terms:
                pos = word.find(dst)
                if pos < 0:
                    continue
                prefix, suffix = word[:pos], word[pos + len(dst):]
                if (left.endswith(prefix) and right.startswith(suffix)
                        and "".join(before[:i]).endswith(prefix)
                        and "".join(before[j:]).startswith(suffix)):
                    src, dst = prefix + src + suffix, word
                    break
        if abs(len(src) - len(dst)) <= 4 and pair(src, dst):
            changes.add((src, dst))
    return changes


def find_or_add(entries, src, dst):
    for entry in entries:
        if (entry["src"], entry["dst"]) == (src, dst):
            return entry
    entry = dict(src=src, dst=dst, n=0, status="seen")
    entries.append(entry)
    return entry


def register(entries, old, new, words):
    for src, dst in sorted(edits(old, new, words)):
        item = find_or_add(entries, src, dst)
        if item["status"] in ENABLED or item["status"] == "blocked":
            continue
        item["n"] += 1
        if needs_review(src, dst):
            item["status"] = "review"
        elif item["n"] >= 2 and item["status"] == "seen":
            item["status"] = "pending"


def approve(entries, item):
    for other in entries:
        if other["src"] == item["src"] and other["status"] in ENABLED:
            other["status"] = "review"
    item["status"] = "manual"


def ask_model(model, src, dst):
    # Only the candidate pair leaves this process. Do not follow HTTP redirects.
    prompt = ("仅当下列词对是明确的同音误写或拼写错误，且目标是专名或术语时，返回 learn。"
              "如果存在歧义、改意或不确定，返回 review。只返回一个英文标签。\n")
    body = json.dumps(dict(model=model, stream=False, options={"temperature": 0, "num_predict": 8},
                           messages=[dict(role="user", content=prompt + src + " → " + dst)]))
    conn = http.client.HTTPConnection("127.0.0.1", 11434, timeout=15)
    try:
        conn.request("POST", "/api/chat", body, {"Content-Type": "application/json"})
        reply = conn.getresponse()
        if reply.status == 200 and json.load(reply)["message"]["content"].strip() == "learn":
            return "active"
    finally:
        conn.close()
    return "review"


def judge(item, model="", exe=None):
    src, dst = item["src"], item["dst"]
    if not pair(src, dst) or needs_review(src, dst) or len(dst) < 3:
        return "review"
    if src.isascii() and src.lower() == dst.lower() and any(c.isupper() for c in dst[1:]):
        return "active"
    if not model or "cloud" in model.lower():
        return "review"
    if not (src + dst).isascii():
        if not exe:
            return "review"
        check = subprocess.run([exe, "--same-sound"], input=json.dumps([src, dst]).encode(),
                               capture_output=True, timeout=5)
        if check.returncode or check.stdout.strip() != b"yes":
            return "review"
    return ask_model(model, src, dst)


def sync(entries, model, exe):
    for item in entries:
        if item["status"] != "pending":
            continue
        if any(e is not item and e["src"] == item["src"] and e["status"] != "blocked"
               for e in entries):
            item["status"] = "review"
            continue
        try:
            item["status"] = judge(item, model, exe)
        except (OSError, ValueError, KeyError, TypeError, AttributeError,
                http.client.HTTPException, subprocess.TimeoutExpired):
            item["status"] = "review"


def write_state(path, state):
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, encoding="utf-8",
                                     delete=False) as tmp:
        json.dump(state, tmp, ensure_ascii=False, indent=2)
        tmp.write("\n")
    os.replace(tmp.name, path)


def enabled_words(entries):
    return list(dict.fromkeys(e["dst"] for e in entries if e["status"] in ENABLED))


def sync_handy(path, state):
    """Explicitly merge managed words only while Handy is closed."""
    result = subprocess.run(["/usr/bin/pgrep", "-ix", "handy"], stdout=subprocess.DEVNULL)
    if result.returncode != 1:
        raise SystemExit("请先完全退出 Handy，再同步自定义词汇")
    doc = json.loads(path.read_text(encoding="utf-8"))
    words = doc["settings"]["custom_words"]
    if not isinstance(words, list) or not all(isinstance(w, str) for w in words):
        raise ValueError("无法识别 Handy 的自定义词汇格式")
    original = words.copy()
    owned = state.setdefault("owned", [])
    terms = enabled_words(state["entries"])
    for word in owned.copy():
        if word not in terms:
            if word in words:
                words.remove(word)
            owned.remove(word)
    for word in terms:
        if word not in words:
            words.append(word)
            if word not in owned:
                owned.append(word)
    if original != words:
        write_state(path, doc)


def main(cmd, exe=None):
    os.umask(0o077)
    BASE.mkdir(parents=True, exist_ok=True)
    path = BASE / "lexicon.json"
    with (BASE / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        state = json.loads(path.read_text(encoding="utf-8")) if path.exists() else {"entries": []}
        entries = state["entries"]
        if cmd == "observe":
            old, new, *words = json.load(sys.stdin)
            register(entries, old, new, words)
        elif cmd == "add":
            for src, dst in json.load(sys.stdin):
                if not pair(src, dst):
                    raise ValueError("无效词对")
                approve(entries, find_or_add(entries, src, dst))
        elif cmd in ("approve", "forget"):
            src, dst = json.load(sys.stdin)
            item = next(e for e in entries if (e["src"], e["dst"]) == (src, dst))
            if cmd == "approve":
                approve(entries, item)
            else:
                item["status"] = "blocked"
        elif cmd == "sync":
            config = BASE / "model.txt"
            model = config.read_text(encoding="utf-8").strip() if config.exists() else ""
            sync(entries, model, exe)
            state["lastSync"] = time.strftime("%Y-%m-%d")
        elif cmd == "sync-handy":
            sync_handy(BASE.parent / "com.pais.handy/settings_store.json", state)
        elif cmd == "export":
            for term in enabled_words(entries):
                print(term)
            return
        else:
            raise SystemExit("Usage: lexicon.py {add|observe|sync|approve|forget|export|sync-handy}")
        write_state(path, state)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "", sys.argv[2] if len(sys.argv) > 2 else None)
