#!/usr/bin/env python3
"""The setup scripts' own checks, on made-up folders: no game files, compiler or app needed.

GTA III's radio and cutscene audio sits outside the game folder in the Mac Steam release; every updater points at the
repository the downloads are in; a licence text missing from an app fails the release check, and so does the builder's
home folder or account name anywhere in it."""
import io, json, os, subprocess, sys, tarfile, tempfile, unittest

SETUP = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "setup")
sys.path.insert(0, SETUP)
import licenses, setup


def put(root, *paths, data=b"x"):
    for p in paths:
        p = os.path.join(root, p)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "wb") as f:
            f.write(data)


def config(name):
    with open(os.path.join(SETUP, name)) as f:
        return json.load(f)


class QuietBar(setup.Bar):
    def at(self, fraction):
        pass


class Audio(unittest.TestCase):
    """GTA III's wrapper: the game folder's audio/ holds the sound effects, c_drive/Audio the rest."""

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.drive = os.path.join(self.temp.name, "Grand Theft Auto 3.app/Contents/Resources/transgaming/c_drive")
        self.game = os.path.join(self.drive, "Program Files/Rockstar Games/GTAIII")
        self.cfg = config("gta3.json")
        put(self.game, "gta3.exe", "Mss32.dll", "data/a", "models/a", "txd/a", "anim/a", "audio/sfx.RAW", "audio/sfx.SDT")
        self.cfg["exe_sha256"] = {setup.sha256(os.path.join(self.game, "gta3.exe")): "test"}

    def test_found_in_the_app(self):
        self.assertEqual(setup.locate_game(os.path.join(self.temp.name, "Grand Theft Auto 3.app"), self.cfg), self.game)

    def test_merged(self):
        put(self.drive, "Audio/HEAD.wav", "Audio/CLASS.wav", "Audio/SFX.raw", data=b"disc")
        setup.check_game(self.game, self.cfg)
        dest = os.path.join(self.temp.name, "home/game-files")
        setup.copy_game(self.game, dest, QuietBar())
        setup.merge_addons(self.game, dest, self.cfg)
        self.assertEqual(sorted(os.listdir(os.path.join(dest, "audio"))), ["CLASS.wav", "HEAD.wav", "sfx.RAW", "sfx.SDT"])
        with open(os.path.join(dest, "audio/sfx.RAW"), "rb") as f:
            self.assertEqual(f.read(), b"x")                    # the game's own file is kept
        setup.check_game(dest, self.cfg, in_place=True)

    def test_missing(self):
        for in_place in (False, True):
            with self.assertRaisesRegex(setup.Stop, "drop the whole Grand Theft Auto 3 app"):
                setup.check_game(self.game, self.cfg, in_place)


class Updater(unittest.TestCase):
    def test_one_repository(self):
        suite = config("suite.json")
        repos = {suite["release_repo"]} | {config(g["json"])["release_repo"] for g in suite["games"]}
        self.assertEqual(repos, {"Joshspeakman/gta-classics-mac"})


def app(folder, toolkit={}, owner=""):
    """a made-up app with a file for each part licenses.json lists; toolkit: more files in its archive; returns its Contents"""
    contents = os.path.join(folder, "T.app/Contents")
    put(contents, "Info.plist", "MacOS/GTA3", "Resources/bin/unshield", "Resources/setup/setup.py", "Resources/setup/lists/a.json")
    lib = "python/lib/python3.12/"
    files = {n: b"x" for n in ("llvm/bin/clang", "python/bin/python3.12", lib + "LICENSE.txt", lib + "site-packages/capstone/__init__.py",
                               lib + "site-packages/capstone-5.0.7.dist-info/LICENSE.TXT")}
    with tarfile.open(os.path.join(contents, "Resources/setup/toolkit.tar.xz"), "w:xz") as tar:
        for n, data in {**files, **toolkit}.items():
            info = tarfile.TarInfo(n)
            info.size, info.uname = len(data), owner
            tar.addfile(info, io.BytesIO(data))
    licenses.Pack(os.path.dirname(contents)).collect()
    return contents


class Licences(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.contents = app(self.temp.name)
        self.app = os.path.dirname(self.contents)

    def problems(self):
        return licenses.Pack(self.app).check()

    def test_complete(self):
        self.assertEqual(self.problems(), [])

    def test_each_text_is_needed(self):
        out = os.path.join(self.contents, licenses.OUT)
        texts = [os.path.join(here, f) for here, _, files in os.walk(out) for f in files]
        self.assertGreater(len(texts), 25)
        for p in texts:
            os.rename(p, p + ".away")
            self.assertEqual(len(self.problems()), 1, p)
            os.rename(p + ".away", p)

    def test_a_new_part_needs_an_entry(self):
        put(self.contents, "Resources/bin/newtool")
        self.assertEqual(self.problems(), ["no licence entry covers app/Resources/bin/newtool"])


class ReleaseCheck(unittest.TestCase):
    HOME = os.path.expanduser("~")

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        put(self.temp.name, "game/g.exe", data=os.urandom(4096))
        put(self.temp.name, "game.json", data=b'{"exe": "g.exe"}')

    def check(self, contents):
        r = subprocess.run([sys.executable, os.path.join(SETUP, "check_release.py"), os.path.dirname(contents),
                            os.path.join(self.temp.name, "game"), os.path.join(self.temp.name, "game.json")], capture_output=True, text=True)
        return r.returncode, r.stdout

    def test_clean(self):
        self.assertEqual(self.check(app(self.temp.name))[0], 0)

    def test_builder(self):
        path = b"\0" + os.path.join(self.HOME, "Projects/x/main.c").encode() + b"\0"
        for name in ("MacOS/GTA3", "Resources/setup/lists/a.json"):
            contents = app(self.temp.name)
            put(contents, name, data=path)
            code, said = self.check(contents)
            self.assertEqual(code, 1)
            self.assertIn(f"names {self.HOME}, a folder of the Mac it was built on", said)
        code, said = self.check(app(self.temp.name, {"llvm/bin/lld": path}))
        self.assertEqual((code, "toolkit.tar.xz: llvm/bin/lld" in said), (1, True))
        code, said = self.check(app(self.temp.name, owner=os.path.basename(self.HOME)))
        self.assertEqual((code, "files' owner" in said), (1, True))

    def test_contents(self):
        with open(os.path.join(self.temp.name, "game/g.exe"), "rb") as f:
            game = f.read()
        newer = b"\xcf\xfa\xed\xfe" + bytes(12) + (1).to_bytes(4, "little") + bytes(12) + b"\x32\0\0\0\x18\0\0\0" + bytes(4) + b"\0\0\x0f\0" + bytes(8)
        for data, why in ((game, "contains the game's code"), (b"\x89PNG\r\n", "a picture, sound or video"), (newer, "needs a macOS newer than 14.0")):
            contents = app(self.temp.name)
            put(contents, "MacOS/GTA3", data=data)
            code, said = self.check(contents)
            self.assertEqual((code, why in said), (1, True), why)


if __name__ == "__main__":
    unittest.main()
