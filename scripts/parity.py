#!/usr/bin/env python3
"""Check that the Swift converters give the same results as the Python/Node scripts.

  python3 scripts/parity.py [files.svp/.vfp ...] [--scripts DIR] [--inst audio] [--fuzz N]

DIR is a checkout of https://github.com/mint3100/svp-vfp-converter with `npm install` done
(default: $SVPVFP_SCRIPTS, or a svp-vfp-converter folder next to this repository).

- syllables: random Japanese words and syllable lists through `node vf_syllable.js` and `svpvfp vf-syllable`
- the self-test project (selftest.py's build_svp) and every file given: converted by both, then compared
  - svp -> vfp: printed report, zip entry names, project.json byte for byte (the random id prefix is masked)
  - vfp -> svp: printed report, .svp byte for byte (random uuids masked), extracted audio files
Build the Swift tool first:  swift build -c release --product svpvfp
"""
import argparse, glob, json, os, random, re, subprocess, sys, tempfile, zipfile

APP = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.environ.get("SVPVFP_SCRIPTS") or os.path.join(os.path.dirname(APP), "svp-vfp-converter")


def swift_tool():
    for p in (os.path.join(APP, "build", "svpvfp"), os.path.join(APP, ".build", "release", "svpvfp"),
              os.path.join(APP, ".build", "debug", "svpvfp")):
        if os.path.exists(p): return p
    sys.exit("svpvfp not built: swift build -c release --product svpvfp")


def run(cmd, stdin=None):
    r = subprocess.run(cmd, input=stdin, capture_output=True, text=True, cwd=REPO)
    return r.returncode, r.stdout, r.stderr


# ---------------------------------------------------------------- syllables
HIRA = [chr(c) for c in range(0x3041, 0x3097)]
KATA = [chr(c) for c in range(0x30A1, 0x30FD)]
EXTRA = list("ーッンっんゃゅょぁぃぅぇぉ・/+＋-") + list("abcdefghijklmnopqrstuvwxyz'") + ["漢", "字", "ʔ", "ɴ", "ゔ", "ヴ", "ヶ", "ヵ"]


def fuzz_syllables(tool, n, seed=1):
    rnd = random.Random(seed)
    pool = HIRA * 3 + KATA * 2 + EXTRA
    words = sorted({"".join(rnd.choice(pool) for _ in range(rnd.randint(1, 4))) for _ in range(n)})
    words += ["きょう", "かった", "はーる", "ん", "ーか", "カー", "ヴァ", "ゔぁ", "おう", "えい", "つう", "ふゅ", "しぇ", "っか", "あっ"]
    bad = 0
    for mode, data in (("ja", words), ("finalize", finalize_cases(rnd, n))):
        payload = json.dumps(data, ensure_ascii=False)
        _, a, ea = run(["node", os.path.join(REPO, "vf_syllable.js"), mode], payload)
        _, b, eb = run([tool, "vf-syllable", mode], payload)
        if ea or eb: print(ea, eb); bad += 1; continue
        a, b = json.loads(a), json.loads(b)
        diff = [(x, y, z) for x, y, z in zip(data, a, b) if y != z] if mode == "ja" else ([1] if a != b else [])
        print(f"  syllables {mode}: {len(data)} cases, {len(diff)} differ")
        for d in diff[:10]: print("    ", d)
        bad += len(diff)
    return bad


def finalize_cases(rnd, n):
    sym = ["k", "g", "s", "sh", "ch", "t", "n", "ng", "m", "r", "l", "y", "w", "h", "p", "b", "a", "i", "u", "e", "o", "eu",
           "ah", "ae", "yah", "kk", "tt", "'", "x", "ㅓ", "q", ""]
    items = []
    for _ in range(n):
        if rnd.random() < 0.35: items.append({"name": "-", "syllable": "-"})
        else: items.append({"name": "x", "syllable": "".join(rnd.choice(sym) for _ in range(rnd.randint(0, 4)))})
    return items


# ---------------------------------------------------------------- projects
def mask_sid(text):
    m = re.search(r'"trackOrder":\["([a-z0-9]{11})-', text)
    return text.replace(m.group(1), "SID") if m else text


def mask_uuids(text):
    seen = {}
    def sub(m):
        return f'"{m.group(1)}":"U{seen.setdefault(m.group(2), len(seen))}"'
    return re.sub(r'"(uuid|groupID)":"([0-9a-f-]{16,36})"', sub, text)


def compare_svp2vfp(tool, src, tmp, extra):
    outs = {}
    for who, cmd in (("py", [sys.executable, os.path.join(REPO, "svp2vfp.py")]), ("swift", [tool, "svp2vfp"])):
        d = os.path.join(tmp, who); os.makedirs(d, exist_ok=True)
        out = os.path.join(d, "out.vfp")
        code, so, se = run(cmd + [src, "-o", out, "--force"] + extra)
        outs[who] = (code, re.sub(r"[a-z0-9]{11}-cl", "SID-cl", so.replace(d, "OUT")), se, out)
    (c1, s1, e1, o1), (c2, s2, e2, o2) = outs["py"], outs["swift"]
    probs = []
    if c1 != c2: probs.append(f"exit code {c1} vs {c2}: {e1.strip()[-300:]} | {e2.strip()[-300:]}")
    if s1 != s2: probs.append("report differs:\n" + diff_text(s1, s2))
    if os.path.exists(o1) and os.path.exists(o2):
        z1, z2 = zipfile.ZipFile(o1), zipfile.ZipFile(o2)
        n1 = [re.sub(r"^resources/[a-z0-9]{11}-", "resources/SID-", n) for n in z1.namelist()]
        n2 = [re.sub(r"^resources/[a-z0-9]{11}-", "resources/SID-", n) for n in z2.namelist()]
        if n1 != n2: probs.append(f"zip entries {n1} vs {n2}")
        j1, j2 = mask_sid(z1.read("project.json").decode()), mask_sid(z2.read("project.json").decode())
        if j1 != j2: probs.append("project.json differs:\n" + diff_text(j1.replace(",", ",\n"), j2.replace(",", ",\n")))
        for a, b in zip(z1.namelist(), z2.namelist()):
            if a.endswith(".wav") and z1.read(a) != z2.read(b): probs.append(f"audio {a} differs")
    elif os.path.exists(o1) != os.path.exists(o2):
        probs.append("only one side wrote a file")
    return probs


def compare_vfp2svp(tool, src, tmp, extra):
    outs = {}
    for who, cmd in (("py", [sys.executable, os.path.join(REPO, "vfp2svp.py")]), ("swift", [tool, "vfp2svp"])):
        d = os.path.join(tmp, who); os.makedirs(d, exist_ok=True)
        out = os.path.join(d, "out.svp")
        code, so, se = run(cmd + [src, "-o", out, "--force"] + extra)
        outs[who] = (code, so.replace(d, "OUT"), se, d)
    (c1, s1, e1, d1), (c2, s2, e2, d2) = outs["py"], outs["swift"]
    probs = []
    if c1 != c2: probs.append(f"exit code {c1} vs {c2}: {e1.strip()[-300:]} | {e2.strip()[-300:]}")
    if s1 != s2: probs.append("report differs:\n" + diff_text(s1, s2))
    f1, f2 = sorted(os.listdir(d1)), sorted(os.listdir(d2))
    if f1 != f2: probs.append(f"files {f1} vs {f2}")
    for f in set(f1) & set(f2):
        a, b = open(os.path.join(d1, f), "rb").read(), open(os.path.join(d2, f), "rb").read()
        if f.endswith(".svp"):
            a, b = mask_uuids(a.decode().replace(d1, "OUT")), mask_uuids(b.decode().replace(d2, "OUT"))
            if a != b: probs.append(f"{f} differs:\n" + diff_text(a.replace(",", ",\n"), b.replace(",", ",\n")))
        elif a != b: probs.append(f"{f} differs")
    return probs


def diff_text(a, b, n=12):
    import difflib
    return "\n".join(list(difflib.unified_diff(a.splitlines(), b.splitlines(), "python", "swift", lineterm="", n=1))[:n * 4])


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("files", nargs="*")
    ap.add_argument("--inst", help="also convert each svp with this instrumental (--inst)")
    ap.add_argument("--fuzz", type=int, default=3000, help="random syllable cases (default 3000, 0 = skip)")
    ap.add_argument("--scripts", help="svp-vfp-converter checkout with the Python scripts")
    a = ap.parse_args()
    global REPO
    REPO = os.path.abspath(a.scripts or REPO)
    if not os.path.exists(os.path.join(REPO, "svp2vfp.py")):
        sys.exit(f"Python scripts not found in {REPO}: pass --scripts DIR (a svp-vfp-converter checkout)")
    sys.path.insert(0, REPO)
    tool = swift_tool()
    bad = fuzz_syllables(tool, a.fuzz) if a.fuzz else 0

    tmp = tempfile.mkdtemp(prefix="svpvfp-parity-")
    import selftest
    test_svp = os.path.join(tmp, "selftest.svp"); selftest.build_svp(test_svp)
    cases = [(test_svp, [])]
    for f in a.files: cases.append((f, []))
    if a.inst: cases += [(f, ["--inst", a.inst]) for f in [test_svp] + a.files if f.endswith(".svp")]
    # the self-test's own round trip: the vfp made by Python, back to svp
    for k, (f, extra) in enumerate(cases):
        work = os.path.join(tmp, f"case{k}")
        conv = compare_svp2vfp if f.lower().endswith(".svp") else compare_vfp2svp
        probs = conv(tool, f, work, extra)
        if f.lower().endswith(".svp") and not extra:                  # and the vfp it made, back to svp
            py_vfp = os.path.join(work, "py", "out.vfp")
            if os.path.exists(py_vfp): probs += compare_vfp2svp(tool, py_vfp, os.path.join(work, "back"), [])
        label = os.path.basename(f) + (" " + " ".join(extra) if extra else "")
        print(f"  {'OK  ' if not probs else 'DIFF'} {label}")
        for p in probs: print("      " + p.replace("\n", "\n      "))
        bad += len(probs)
    print("parity:", "OK" if not bad else f"{bad} difference(s)")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
