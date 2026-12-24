#!/usr/bin/env python3
"""licenses.py collect|check <App.app>: the licence texts of everything the app carries, in Contents/Resources/Licenses.

licenses.json lists the components. "covers" says which packed files are its own, as patterns over
    app/...       the app's files, from Contents/
    toolkit/...   what setup/toolkit.tar.xz holds (the compiler and Python)
    source/...    the folders of third_party/, compiled into the app's programs
less "except"; "texts" (name in the app: file, from this folder or toolkit/...) and "folder" (every file in it) are its
licence. collect copies the texts in and writes the list a person reads (Read Me.txt). check fails when a packed file
belongs to no component, a component covers nothing, a text is missing from the app or differs from its source, or one of
the toolkit's programs contains a library (PARTS) without a text."""
import fnmatch, json, os, shutil, sys, tarfile

S = os.path.dirname(os.path.abspath(__file__))
OUT = "Resources/Licenses"
# Libraries inside the toolkit's programs: bytes that give one away, and its text under Licenses/.
PARTS = [
    (b"-polly-", "LLVM/Polly.txt"), (b"/External/isl/", "LLVM/isl.txt"), (b"sioimath", "LLVM/imath.txt"), (b"ZSTD_CCtx", "LLVM/zstd.txt"),
    (b"XXH3", "LLVM/xxHash.txt"), (b"llvm_blake3", "LLVM/BLAKE3.txt"), (b"llvm_regcomp", "LLVM/regex.txt"),
    (b"ConvertUTF", "LLVM/ConvertUTF.txt"), (b"OPENSSL_init_ssl", "Python/openssl-3.txt"), (b"SQLite format 3", "Python/sqlite.txt"),
    (b"expat_2.", "Python/expat.txt"), (b"ffi_call", "Python/libffi.txt"), (b"mpd_qadd", "Python/mpdecimal.txt"),
    (b"libbzip2: internal error", "Python/bzip2.txt"), (b"lzma_code", "Python/liblzma.txt"),
    (b"__uuid_generate_time", "Python/libuuid.txt"), (b"Hacl_Hash", "Python/HACL.txt"), (b"blake2b_", "Python/BLAKE2.txt"),
]


def read(path):
    with open(path, "rb") as f:
        return f.read()


class Pack:
    def __init__(self, app):
        self.contents = os.path.join(app, "Contents")
        self.components = json.loads(read(os.path.join(S, "licenses.json")))["components"]
        self.items, self.toolkit, self.parts = [], {}, {}
        for here, _, files in os.walk(self.contents):
            rel = os.path.relpath(here, self.contents)
            self.items += [os.path.normpath(os.path.join("app", rel, f)) for f in files
                           if not (rel + "/").startswith((OUT + "/", "_CodeSignature/"))]
        want = [t[8:] for c in self.components for t in list(c.get("texts", {}).values()) + [c.get("folder", "")] if t.startswith("toolkit/")]
        with tarfile.open(os.path.join(self.contents, "Resources/setup/toolkit.tar.xz")) as tar:
            for m in tar:
                if m.isdir():
                    continue
                self.items.append("toolkit/" + m.name)
                if m.isfile() and m.size > 1 << 20:   # clang, lld and Python: what is inside them
                    data, kind = tar.extractfile(m).read(), "LLVM/" if m.name.startswith("llvm/") else "Python/"
                    self.parts.update({text: m.name for mark, text in PARTS if text.startswith(kind) and mark in data})
                if m.isfile() and any(m.name == w or m.name.startswith(w + "/") for w in want):
                    self.toolkit[m.name] = tar.extractfile(m).read()
        third = os.path.join(S, "..", "third_party")
        self.items += ["source/" + d for d in os.listdir(third) if os.path.isdir(os.path.join(third, d))]

    def texts(self, c):
        """{path under Licenses/: its text}, None for one whose source is gone."""
        found = {}
        def add(name, src):
            if src.startswith("toolkit/"):
                data = self.toolkit.get(src[8:])
            else:
                p = os.path.join(S, src)
                data = read(p) if os.path.isfile(p) else None
            found[os.path.join(c["name"], name)] = data
        folder = c.get("folder", "")
        if folder.startswith("toolkit/"):
            for name in sorted(self.toolkit):
                if name.startswith(folder[8:] + "/"):
                    add(name[len(folder) - 7:], "toolkit/" + name)
        elif folder:
            for name in sorted(os.listdir(os.path.join(S, folder))):
                if not name.startswith("."):
                    add(name, folder + "/" + name)
        for name, src in c.get("texts", {}).items():
            add(name, src)
        return found

    def read_me(self):
        lines = ["What this app is made of, and the licence of each part. The texts are in the folders here.", ""]
        lines += [f"{c['name']} ({c['licence']}): {c['what']}." for c in self.components]
        return ("\n".join(lines) + "\n").encode()

    def collect(self):
        out = os.path.join(self.contents, OUT)
        if os.path.isdir(out):
            shutil.rmtree(out)
        for c in self.components:
            for rel, data in self.texts(c).items():
                if data:
                    os.makedirs(os.path.dirname(os.path.join(out, rel)), exist_ok=True)
                    with open(os.path.join(out, rel), "wb") as f:
                        f.write(data)
        with open(os.path.join(out, "Read Me.txt"), "wb") as f:
            f.write(self.read_me())

    def check(self):
        problems, covered = [], set()
        match = lambda item, pats: any(fnmatch.fnmatchcase(item, p) for p in pats)
        for c in self.components:
            own = [i for i in self.items if match(i, c["covers"]) and not match(i, c.get("except", []))]
            covered.update(own)
            if not own:
                problems.append(f"licenses.json lists {c['name']}, which the app doesn't carry")
            texts = self.texts(c)
            if not texts:
                problems.append(f"no licence text for {c['name']}")
            for rel, data in texts.items():
                p = os.path.join(self.contents, OUT, rel)
                if not data or not data.strip():
                    problems.append(f"licence text without a source: {rel}")
                elif not os.path.isfile(p) or read(p) != data:
                    problems.append(f"licence text missing or changed in the app: {rel}")
        for text, program in sorted(self.parts.items()):
            if not os.path.isfile(os.path.join(self.contents, OUT, text)):
                problems.append(f"{program} contains a library whose licence text is missing: {text}")
        p = os.path.join(self.contents, OUT, "Read Me.txt")
        if not os.path.isfile(p) or read(p) != self.read_me():
            problems.append("the list of licences is missing or changed in the app: Read Me.txt")
        problems += [f"no licence entry covers {i}" for i in sorted(set(self.items) - covered)]
        return problems


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("collect", "check"):
        sys.exit(__doc__)
    pack = Pack(sys.argv[2])
    if sys.argv[1] == "collect":
        pack.collect()
    found = pack.check()
    for p in found[:40]:
        print("LICENCE CHECK FAILED:", p)
    print(f"licence check: {len(pack.components)} components, {len(found)} problems")
    sys.exit(1 if found else 0)
