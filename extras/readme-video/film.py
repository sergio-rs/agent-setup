#!/usr/bin/env python3
"""A README's video from its storyboard: film.py COMMAND STORYBOARD.toml [...]

plan            the sections and shots with their times; needs only the takes' .times files
build           cuts the clips and writes the page (material/build/page)
stills T,T,...  pictures of those seconds, side by side (material/review/stills.jpg)
render          out/NAME.mp4
verify          frozen or black stretches, a contact sheet, and a search for anything private
webp [WIDTH FPS QUALITY]   out/NAME.webp for the README (1600 12 60)

STORYBOARD.md beside this file has the storyboard's format."""

import hashlib, json, os, pathlib, re, shutil, subprocess, sys, tomllib, urllib.request
from concurrent.futures import ThreadPoolExecutor

HERE = pathlib.Path(__file__).resolve().parent
HYPERFRAMES = "hyperframes@0.10.63"
GSAP = (
    "https://cdn.jsdelivr.net/npm/gsap@3.15.1/dist/gsap.min.js",
    "3d1bea374ab1b703cc5c4105358eec63c4465efdc573931dc116e34a0a190c1b",
)  # Its license isn't ours to pass on
W, H = 2560, 1440
FADE, TAIL = 0.2, 1.0  # a crossfade; what each clip holds past its end
PANE_X, CARD_X, MID = 1840, 1770, 720  # the middles of a sidebar and of a card, at the right of the words
PANE_H = 1370  # a sidebar always shows its full height
IN_OUT, OUT = "power3.inOut", "power4.out"
VIDEO = [
    "-c:v",
    "libx264",
    "-preset",
    "veryfast",
    "-threads",
    "3",
    "-crf",
    "14",
    "-g",
    "15",
    "-pix_fmt",
    "yuv420p",
    "-color_range",
    "tv",
    "-colorspace",
    "bt709",
    "-color_primaries",
    "bt709",
    "-color_trc",
    "bt709",
]


def ff(*a):
    subprocess.run(["ffmpeg", "-v", "error", "-y", *map(str, a)], check=True)


class Film:
    def __init__(self, path):
        self.path = pathlib.Path(path).resolve()
        self.b = tomllib.loads(self.path.read_text())
        b = self.b
        self.dir = pathlib.Path(os.environ.get("MATERIAL", b["material"])).expanduser()
        self.slow, self.lead = b.get("slow", 1), b.get("lead", 0)
        self.marks, self.clicks = {}, {}
        self.plan()

    # --- The takes' own notes: when each thing happened, in seconds at normal speed
    def notes(self, take):
        if take in self.marks:
            return
        lines = (self.dir / f"takes/{take}.times").read_text().splitlines()
        zero = float(lines[0].split()[0])
        at = None
        self.marks[take], self.clicks[take] = {}, []
        for l in lines:
            t = (float(l.split()[0]) - zero) / self.slow + self.lead
            if m := re.match(r"\S+ to (\d+) (\d+)", l):
                at = int(m[1]), int(m[2])
            elif re.match(r"\S+ click", l) and at:
                self.clicks[take].append((t, *at))
            elif m := re.match(r"\S+ .*?mark (\w+)", l):
                self.marks[take][m[1]] = t

    def mark(self, take, name):
        self.notes(take)
        if name not in self.marks[take]:
            sys.exit(f"{take} has no mark {name!r}; it has {', '.join(self.marks[take])}")
        return self.marks[take][name]

    def plan(self):
        b = self.b
        self.shots, self.secs = [], []
        at = self.start = 3.35 if "start" in b else 0.3
        for j, sec in enumerate(b["section"]):
            a = at
            for raw in sec["shots"]:
                s = dict(raw, i=len(self.shots), sec=j, at=at, pace=raw.get("pace", 1))
                s["kind"] = next((k for k in ("pane", "grow", "card") if k in s), None)
                if not s["kind"]:
                    sys.exit(f"{sec['title']}: a shot needs pane, grow or card: {raw}")
                if "take" in s:
                    s["t0"] = self.mark(s["take"], s["mark"]) + s["from"]
                    s["d"] = (self.mark(s["take"], s.get("until", s["mark"])) + s["to"] - s["t0"]) / s["pace"]
                elif "clip" in s and "to" in s:
                    s["t0"] = s.get("from", 0)
                    s["d"] = (s["to"] - s["t0"]) / s["pace"]
                else:
                    s["d"] = s["seconds"]
                    s["t0"] = s.get("from", 0)
                if s["kind"] == "pane" and "image" in s:
                    sys.exit(f"{sec['title']}: a pane shows a take, a clip or stills, not an image: {raw}")
                if s["d"] < 0.3:
                    sys.exit(f"{sec['title']}: a shot of {s['d']:.2f} s is too short to see: {raw}")
                if s["kind"] == "card":
                    s["size"] = tuple(s.get("size", (1480, 832.5)))
                    s["view"] = tuple(s.get("view", (0, 0, s["size"][0] / W)))
                for k in s.get("keys", []):
                    if not s["t0"] <= self.mark(s["take"], k["mark"]) <= s["t0"] + s["d"] * s["pace"] - 0.3:
                        sys.exit(f"{sec['title']}: the key at {k['mark']!r} is pressed outside its shot")
                self.shots.append(s)
                at += s["d"]
            self.secs.append(dict(title=sec["title"], line=sec["line"], a=a, b=at))
            nxt = b["section"][j + 1]["shots"][0] if j + 1 < len(b["section"]) else None
            if nxt and self.stage(sec["shots"][-1]) != self.stage(nxt):
                at += 0.35  # One thing leaves before another comes
        self.done = at
        self.inst = at + 0.3 if "installer" in b else None
        states = b.get("installer", {}).get("shown", [1.35, 2.0, 2.5, 3.0, 3.6])
        self.shown = states
        self.close = self.inst + states[-1] + 0.7 if self.inst else at + 0.2
        self.len = self.close + 4.3 if "end" in b else self.close + 0.8

    @staticmethod
    def stage(s):
        return "card" if "card" in s else s.get("pane") or s["over"]

    # --- Clips
    def still_list(self, s):
        return sorted(self.dir.glob(s["stills"]))[s.get("skip", 0) :] or sys.exit(
            f"no pictures in {self.dir / s['stills']} after skip = {s.get('skip', 0)}"
        )

    def clip(self, s):
        """The shot's clip in the page's assets, cut once and kept until its take or its times change."""
        if "image" in s or s.get("grow") == "stills":
            return None
        src = self.dir / (f"takes/{s['take']}.mkv" if "take" in s else s["clip"] if "clip" in s else "")
        name = re.sub(
            r"\W+",
            "-",
            f"{s.get('take') or s.get('clip') or s['stills']}-{s['i'] if 'stills' in s else ''}-{s['t0']:.2f}-{s['d']:.2f}-{s['pace']}",
        )
        f = self.dir / f"build/clips/{name}.mp4"
        s["f"] = name
        if (
            "stills" in s or not f.is_file() or f.stat().st_mtime < src.stat().st_mtime
        ):  # Stills are quick: always made again
            f.parent.mkdir(parents=True, exist_ok=True)
            part = f.with_suffix(".part.mp4")
            if "stills" in s:
                rows = "".join(f"file '{p}'\nduration {s.get('every', 0.25)}\n" for p in self.still_list(s))
                lst = f.with_suffix(".txt")
                lst.write_text(rows)
                ff(
                    "-f",
                    "concat",
                    "-safe",
                    0,
                    "-i",
                    lst,
                    "-t",
                    s["d"] + TAIL,
                    "-vf",
                    f"fps=60,scale={W}:{H}:force_original_aspect_ratio=increase,crop={W}:{H}",
                    *VIDEO,
                    part,
                )
            elif "take" in s:
                ff(
                    "-ss",
                    f"{s['t0'] * self.slow:.3f}",
                    "-t",
                    f"{(s['d'] + TAIL) * s['pace'] * self.slow:.3f}",
                    "-i",
                    src,
                    "-vf",
                    f"setpts=(PTS-STARTPTS)/{self.slow * s['pace']},fps=60,scale=3840:2160:in_color_matrix=bt601:out_color_matrix=bt709",
                    *VIDEO,
                    part,
                )
            else:
                ff(
                    "-ss",
                    s["t0"],
                    "-t",
                    (s["d"] + TAIL) * s["pace"],
                    "-i",
                    src,
                    "-vf",
                    f"setpts=(PTS-STARTPTS)/{s['pace']},fps=60,scale={W}:{H}:force_original_aspect_ratio=decrease,pad={W}:{H}:(ow-iw)/2:(oh-ih)/2",
                    *VIDEO,
                    part,
                )
            part.replace(f)
            f.with_suffix(".jpg").unlink(missing_ok=True)
        if s["kind"] == "pane" and not f.with_suffix(".jpg").is_file():
            ff("-ss", f"{s['d'] - 0.03:.3f}", "-i", f, "-frames:v", 1, "-q:v", 2, f.with_suffix(".jpg"))

    def screen(self, name, spec):
        """What the monitor shows at one end: a picture, or a moment of a take."""
        f = self.dir / f"build/clips/screen-{name}.jpg"
        f.parent.mkdir(parents=True, exist_ok=True)
        if "image" in spec:
            ff("-i", self.dir / spec["image"], "-frames:v", 1, "-q:v", 2, f)
        else:
            ff(
                "-ss",
                (self.mark(spec["take"], spec["mark"]) + spec.get("from", 0)) * self.slow,
                "-i",
                self.dir / f"takes/{spec['take']}.mkv",
                "-frames:v",
                1,
                "-vf",
                "scale=in_color_matrix=bt601",
                "-q:v",
                2,
                f,
            )

    # --- The page
    def use(self, src, as_=None):
        as_ = as_ or pathlib.Path(src).name
        o = self.page / "assets" / as_
        o.parent.mkdir(parents=True, exist_ok=True)
        if not o.exists():
            try:
                os.link(src, o)
            except OSError:
                shutil.copy(src, o)
        return f"assets/{as_}"

    def video(self, s, dur, track, id_=None):
        return (
            f'<video class="clip" id="{id_ or "v%d" % s["i"]}" data-start="{s["at"]:.3f}" data-duration="{dur:.3f}" data-track-index="{track}" data-media-start="0" '
            f'src="{self.use(self.dir / "build/clips" / (s["f"] + ".mp4"), "clips/" + s["f"] + ".mp4")}" muted playsinline></video>'
        )

    def rings(self, s):
        h = ""
        for t, x, y in self.clicks.get(s.get("take"), []):
            if s["t0"] - 0.13 <= t < s["t0"] + s["d"] * s["pace"] - 0.02:
                r = f"k{len(self.js)}"
                h += f'<div class="ring" id="{r}" style="left:{x}px;top:{y}px"></div>'
                self.js.append(
                    f'tl.fromTo("#{r}", {{scale: .35, opacity: .9}}, {{scale: 1, opacity: 0, duration: .55, ease: "power2.out", immediateRender: false}}, {s["at"] + (t - s["t0"]) / s["pace"]:.3f});'
                )
        return h

    def fade(self, q, t, d=FADE):
        self.js.append(f'tl.fromTo("{q}", {{opacity: 0}}, {{opacity: 1, duration: {d}, ease: "none"}}, {t:.3f});')

    def rise(self, q, t, y, d=0.75):
        self.js.append(
            f'tl.fromTo("{q}", {{y: {y}, opacity: 0}}, {{y: 0, opacity: 1, duration: {d}, ease: "{OUT}"}}, {t:.3f});'
        )

    def panes(self):
        """The sidebars: each comes in once, and stays under what opens over it."""
        html = ""
        runs = []
        for s in self.shots:
            if s["kind"] == "card":
                runs.append(None)
                continue
            name = s.get("pane") or s["over"]
            if not runs or runs[-1] is None or runs[-1][0] != name:
                runs.append((name, []))
            runs[-1][1].append(s)
        for n, (name, all_) in enumerate(r for r in runs if r):
            x, y, w, h = self.b["pane"][name]
            z = PANE_H / h
            mine = [s for s in all_ if s["kind"] == "pane"]
            inner = ""
            leave = all_[-1]["at"] + all_[-1]["d"]
            q = f"#p{n}"
            if not mine or all_[0]["kind"] != "pane":
                sys.exit(f"the {name} pane has to be seen before something grows out of it")
            for k, s in enumerate(mine):
                end = mine[k + 1]["at"] + FADE if k + 1 < len(mine) else leave + 0.7
                inner += self.video(s, s["d"] + FADE, 2 + k % 2)
                if k:
                    self.fade(f"#v{s['i']}", s["at"])
                if end > s["at"] + s["d"] + FADE + 0.01:
                    inner += f'<img class="hold" id="h{s["i"]}" src="{self.use(self.dir / "build/clips" / (s["f"] + ".jpg"), "clips/" + s["f"] + ".jpg")}" alt="">'
                    self.js.append(
                        f'tl.set("#h{s["i"]}", {{opacity: 0}}, 0); tl.set("#h{s["i"]}", {{opacity: 1}}, {s["at"] + s["d"]:.3f}); tl.set("#h{s["i"]}", {{opacity: 0}}, {end:.3f});'
                    )
                inner += self.rings(s)
            a = mine[0]["at"]
            html += f'<div class="pane" id="p{n}" style="left:{PANE_X - w / 2}px;top:{MID - h / 2}px;width:{w}px;height:{h}px;transform:scale({z:.4f})"><div class="desk" style="left:{-x}px;top:{-y}px">{inner}</div></div>'
            self.js.append(
                f'tl.fromTo("{q}", {{x: 900}}, {{x: 0, duration: .9, ease: "{OUT}"}}, {a:.3f}); tl.set("{q}", {{opacity: 0}}, 0); tl.set("{q}", {{opacity: 1}}, {a:.3f}); tl.to("{q}", {{x: 900, duration: .5, ease: "power3.in"}}, {leave - 0.1:.3f}); tl.set("{q}", {{opacity: 0}}, {leave + 0.45:.3f});'
            )
            for s in all_:
                if s["kind"] == "grow":
                    html += self.grow(s, q, (x, y, w, h, z))
        return html

    def grow(self, s, pane, box):
        """Something that leaves the sidebar and becomes a card, then goes back to its place."""
        px, py, pw, ph, z = box
        cw = s.get("width", 1440)
        ch = cw * s.get("ratio", 0.5625)
        q = f"#g{s['i']}"
        a, b = s["at"] - 0.02, s["at"] + s["d"]
        if ch > H - 80:
            sys.exit(f"a card of {cw}x{ch:.0f} doesn't fit: give it a smaller width")
        place = lambda f: (PANE_X + (f[0] - px - pw / 2) * z - CARD_X, (f[1] - py - ph / 2) * z, f[2] * z / cw)
        (x, y, k), (bx, by, bk) = place(s["place"]), place(s.get("back", s["place"]))
        if "image" in s:
            inner = f'<img src="{self.use(self.dir / s["image"], s["image"])}" alt="">'
        elif s["grow"] == "stills":
            step = s.get("every", 0.14)
            fr = self.still_list(s)[: int(s["d"] / step) + 1]
            inner = "".join(
                f'<img id="m{s["i"]}x{j}" src="{self.use(f, str(f.relative_to(self.dir)))}" alt="" style="opacity:{int(j == 0)}">'
                for j, f in enumerate(fr)
            )
            self.js += [f'tl.set("#m{s["i"]}x{j}", {{opacity: 1}}, {a + j * step:.3f});' for j in range(1, len(fr))]
        else:
            inner = self.video(s, s["d"] + FADE, 6)
        self.js.append(
            f'tl.set("{q}", {{opacity: 0}}, 0); tl.fromTo("{q}", {{x: {x:.0f}, y: {y:.0f}, scale: {k:.4f}}}, {{x: 0, y: 0, scale: 1, duration: .7, ease: "{IN_OUT}", immediateRender: false}}, {a:.3f}); tl.fromTo("{q}", {{opacity: 0}}, {{opacity: 1, duration: .14, immediateRender: false}}, {a:.3f}); '
            f'tl.to("{q}", {{x: {bx:.0f}, y: {by:.0f}, scale: {bk:.4f}, duration: .5, ease: "{IN_OUT}"}}, {b - 0.45:.3f}); tl.to("{q}", {{opacity: 0, duration: .12}}, {b - 0.04:.3f});'
            f'tl.fromTo("{pane}", {{filter: "brightness(1)"}}, {{filter: "brightness(.45)", duration: .5, immediateRender: false}}, {a:.3f}); tl.to("{pane}", {{filter: "brightness(1)", duration: .4}}, {b - 0.4:.3f});'
        )
        return f'<div class="big" id="g{s["i"]}" style="left:{CARD_X - cw / 2}px;top:{MID - ch / 2:.0f}px;width:{cw}px;height:{ch:.0f}px">{inner}</div>'

    def cards(self):
        """The desktop, or anything, in a card. Neighbours of one size share it, and its camera glides between their views."""
        html = ""
        runs = []
        for s in self.shots:
            if s["kind"] != "card":
                continue
            if runs and runs[-1][-1]["i"] == s["i"] - 1 and runs[-1][-1]["size"] == s["size"]:
                runs[-1].append(s)
            else:
                runs.append([s])
        pose = lambda v: f"x: {-v[0] * v[2]:.0f}, y: {-v[1] * v[2]:.0f}, scale: {v[2]:.5f}"
        for n, r in enumerate(runs):
            (cw, ch), inner, a, b = r[0]["size"], "", r[0]["at"], r[-1]["at"] + r[-1]["d"]
            keys = ""
            for m, s in enumerate(r):
                dur = s["d"] + (FADE if s is not r[-1] else 0.6)
                follows = (
                    m
                    and s.get("take")
                    and s["take"] == r[m - 1].get("take")
                    and abs(r[m - 1]["t0"] + r[m - 1]["d"] * r[m - 1]["pace"] - s["t0"]) < 0.05
                )
                if "image" in s:
                    inner += f'<img class="clip shot" id="v{s["i"]}" data-start="{s["at"]:.3f}" data-duration="{dur:.3f}" data-track-index="{8 + m % 2}" src="{self.use(self.dir / s["image"], s["image"])}" alt="">'
                    if "closer" in s:
                        self.js.append(
                            f'tl.fromTo("#v{s["i"]}", {{scale: 1}}, {{scale: {s["closer"]}, transformOrigin: "35% 30%", duration: {dur:.2f}, ease: "sine.inOut"}}, {s["at"]:.3f});'
                        )
                    if "becomes" in s:  # Another picture opens over it, as a new wallpaper does
                        cx, cy = s.get("origin", (W / 2, MID))
                        inner += f'<img class="clip shot" id="w{s["i"]}" data-start="{s["at"]:.3f}" data-duration="{dur:.3f}" data-track-index="{10 + m % 2}" src="{self.use(self.dir / s["becomes"], s["becomes"])}" alt="">'
                        self.js.append(
                            f'tl.fromTo("#w{s["i"]}", {{clipPath: "circle(0px at {cx}px {cy}px)"}}, {{clipPath: "circle(2600px at {cx}px {cy}px)", duration: 1.15, ease: "power2.inOut"}}, {s["at"] + 0.1:.3f});'
                        )
                        if m:
                            self.fade(f"#w{s['i']}", s["at"], 0.35)
                else:
                    inner += self.video(s, dur, 8 + m % 2)
                if m:
                    self.fade(
                        f"#v{s['i']}", s["at"], FADE if s.get("take") and s["take"] == r[m - 1].get("take") else 0.35
                    )
                if m and s["view"] != r[m - 1]["view"]:
                    self.js.append(
                        f'tl.fromTo("#e{n}", {{{pose(r[m - 1]["view"])}}}, {{{pose(s["view"])}, duration: .9, ease: "{IN_OUT}", immediateRender: false}}, {s["at"] - (0 if follows else 0.4):.3f});'
                    )
                inner += self.rings(s)
                keys += self.keys(s, r)
            self.js.append(
                f'tl.set("#e{n}", {{{pose(r[0]["view"])}}}, 0); tl.set("#c{n}", {{opacity: 0}}, 0); tl.set("#c{n}", {{opacity: 1}}, {a:.3f}); tl.fromTo("#c{n}", {{y: 1250, rotationX: 14}}, {{y: 0, rotationX: 0, duration: .95, ease: "{OUT}"}}, {a:.3f}); tl.to("#c{n}", {{y: -80, opacity: 0, duration: .4, ease: "power3.in"}}, {b - 0.05:.3f});'
            )
            html += f'<div class="big" id="c{n}" style="left:{CARD_X - cw / 2}px;top:{MID - ch / 2:.0f}px;width:{cw}px;height:{ch}px"><div class="desk" id="e{n}">{inner}</div>{keys}</div>'
        return html

    def keys(self, s, run):
        """The keys pressed, a moment before what they do."""
        h = ""
        ks = s.get("keys", [])
        when = [s["at"] + (self.mark(s["take"], k["mark"]) - s["t0"]) / s["pace"] for k in ks]
        end = max(r["at"] + r["d"] for r in run if r.get("take") == s["take"]) if ks else 0  # Never over the next thing
        for n, (k, t) in enumerate(zip(ks, when)):
            q = f"y{s['i']}x{n}"
            b = min(t + 1.15, when[n + 1] - 0.48 if n + 1 < len(ks) else end)
            h += (
                f'<div class="keys" id="{q}">'
                + "".join(f"<kbd>{c}</kbd>" for c in k["press"])
                + f"<span>{k['does']}</span></div>"
            )
            self.js.append(
                f'tl.fromTo("#{q}", {{opacity: 0, y: 10}}, {{opacity: 1, y: 0, duration: .35, ease: "power2.out"}}, {max(s["at"], t - 0.46):.3f}); tl.to("#{q}", {{opacity: 0, duration: .23, ease: "sine.inOut"}}, {b - 0.23:.3f});'
                f'tl.to("#{q} kbd", {{y: 3, backgroundColor: "#59617d", duration: .08, ease: "sine.out"}}, {t - 0.06:.3f}); tl.to("#{q} kbd", {{y: 0, backgroundColor: "#33363f", duration: .3, ease: "sine.out"}}, {t + 0.11:.3f});'
            )
        return h

    def words(self):
        h = ""
        for j, c in enumerate(self.secs):
            a, b = c["a"] + (0.15 if j else 0), c["b"] + 0.12
            h += f'<div class="cap" id="t{j}"><h2>{c["title"]}</h2><p>{c["line"]}</p></div>'
            self.rise(f"#t{j} h2", a, 44)
            self.rise(f"#t{j} p", a + 0.1, 34)
            self.js.append(f'tl.to("#t{j}", {{y: -40, opacity: 0, duration: .3, ease: "power2.in"}}, {b - 0.3:.3f});')
        return h

    def installer(self):
        if not self.inst:
            return ""
        c, t = self.b["installer"], self.inst
        states = json.loads((self.dir / c["states"]).read_text())
        if len(states) != len(self.shown):
            sys.exit(f"{c['states']} has {len(states)} states and 'shown' {len(self.shown)} times")
        term = "".join(f'<pre class="state" id="term{i}">{s}</pre>' for i, s in enumerate(states))
        js = self.js
        js.append(
            f'tl.set("#install", {{opacity: 0}}, 0); tl.set("#install", {{opacity: 1}}, {t:.3f}); tl.fromTo("#term", {{y: 900}}, {{y: 0, duration: .95, ease: "{OUT}"}}, {t:.3f}); tl.set(".state", {{opacity: 0}}, 0); tl.set("#caret", {{opacity: 0}}, {t + self.shown[0]:.3f}); tl.to("#install", {{opacity: 0, duration: .4}}, {self.close:.3f});'
        )
        self.rise("#install h2", t, 44)
        self.rise("#install > p", t + 0.1, 34)
        js.append(
            f'const command = {json.dumps(c["command"])}, typing = {{n: 0}}; tl.to(typing, {{n: command.length, duration: .6, ease: "none", onUpdate: () => {{ document.getElementById("typed").textContent = command.slice(0, Math.round(typing.n)); }}}}, {t + 0.6:.3f});'
        )
        js += [
            f'tl.set("#term{i}", {{opacity: 1}}, {t + s:.3f});'
            + (f' tl.set("#term{i - 1}", {{opacity: 0}}, {t + s:.3f});' if i else "")
            for i, s in enumerate(self.shown)
        ]
        return f'<div id="install"><h2>{c["title"]}</h2><p>{c["line"]}</p><div id="tw"><div id="term"><pre id="prompt">$ <span id="typed"></span><span id="caret"></span></pre>{term}</div></div></div>'

    def monitor(self):
        """The same monitor opens and closes the film, so that it loops."""
        mw, mh = 1880, 1057.5
        full = W / mw
        near, far = f"x: 0, y: {50 * full:.1f}, scale: {full:.4f}", "x: 470, y: 32, scale: .64"
        html, js, b = "", self.js, self.b
        logo = self.use(self.path.parent / b["logo"], "logo" + pathlib.Path(b["logo"]).suffix)
        big = min(
            150, int(700 / 0.555 / max(map(len, re.split(r"(?<=-)|\s", b["name"]))))
        )  # A name breaks at its hyphens; its longest part stays clear of the monitor
        for e, name in ((0, "start"), (1, "end")):
            if name not in b:
                continue
            c = b[name]
            self.screen(name, c["screen"])
            lines = f'<p class="line">{c["line"]}</p>' + (f'<p class="small">{c["small"]}</p>' if "small" in c else "")
            html += (
                f'<div class="stage" id="s{e}"><div class="room" id="r{e}"><div class="tilt" id="i{e}"><div class="neck"></div><div class="foot"></div><div class="mon"><img src="{self.use(self.dir / f"build/clips/screen-{name}.jpg")}" alt=""></div></div></div>'
                f'<div class="hello" id="o{e}"><div class="lock"><img src="{logo}" alt=""><p class="name" style="font-size:{big}px">{b["name"]}</p></div>{lines}</div></div>'
            )
        if "start" in b:
            js.append(
                f'tl.fromTo("#r0", {{{far}}}, {{{near}, duration: 1.3, ease: "{IN_OUT}"}}, 2.05); tl.fromTo("#i0", {{rotationY: -30, rotationX: 6}}, {{rotationY: -20, rotationX: 3, duration: 2.1, ease: "sine.out"}}, 0); tl.fromTo("#i0", {{rotationY: -20, rotationX: 3}}, {{rotationY: 0, rotationX: 0, duration: 1.25, ease: "{IN_OUT}", immediateRender: false}}, 2.05);'
                f'tl.to("#o0", {{x: -160, opacity: 0, duration: .4, ease: "power2.in"}}, 2.0); tl.to("#s0", {{opacity: 0, duration: .45, ease: "sine.inOut"}}, {self.start - 0.3:.3f});'
            )
            self.rise("#o0 .line", 0.1, 30, 0.8)
        if "end" in b:
            t = self.close
            js.append(
                f'tl.set("#s1", {{opacity: 0}}, 0); tl.fromTo("#s1", {{opacity: 0}}, {{opacity: 1, duration: .45, ease: "sine.inOut", immediateRender: false}}, {t:.3f}); tl.fromTo("#r1", {{{near}}}, {{{far}, duration: 1.4, ease: "{IN_OUT}"}}, {t + 0.35:.3f}); tl.fromTo("#i1", {{rotationY: 0, rotationX: 0}}, {{rotationY: -20, rotationX: 3, duration: 1.4, ease: "{IN_OUT}"}}, {t + 0.35:.3f});'
                f'tl.fromTo("#i1", {{rotationY: -20, rotationX: 3}}, {{rotationY: -26, rotationX: 5, duration: {self.len - t - 1.75:.2f}, ease: "sine.out", immediateRender: false}}, {t + 1.75:.3f});'
            )
            self.rise("#o1", t + 1.3, 40, 0.8)
        return html

    def build(self):
        with ThreadPoolExecutor(4) as ex:
            list(ex.map(self.clip, self.shots))
        self.page = self.dir / "build/page"
        shutil.rmtree(self.page, ignore_errors=True)
        self.page.mkdir(parents=True)
        self.js = []
        for f in (HERE / "assets").iterdir():
            self.use(f)
        gsap = self.dir / "build/gsap.min.js"
        if not gsap.exists():
            data = urllib.request.urlopen(GSAP[0], timeout=30).read()
            if hashlib.sha256(data).hexdigest() != GSAP[1]:
                sys.exit(f"{GSAP[0]} isn't the file expected")
            gsap.write_bytes(data)
        self.use(gsap)
        html = self.panes() + self.cards()
        caps = self.words()
        inst = self.installer()
        ends = self.monitor()
        wall = self.use(self.dir / self.b["wall"])
        (
            self.page / "index.html"
        ).write_text(f'''<!doctype html><html lang="en"><head><meta charset="UTF-8"><meta name="viewport" content="width={W}, height={H}"><script src="assets/gsap.min.js"></script><style>
{(HERE / "look.css").read_text()}</style></head><body><div id="root" data-composition-id="main" data-start="0" data-duration="{self.len:.2f}" data-width="{W}" data-height="{H}"><img id="wall" src="{wall}" alt=""><div id="dim"></div>
{html}{ends}{caps}{inst}</div>
<script>const tl = gsap.timeline({{ paused: true }}); tl.fromTo("#wall", {{scale: 1.12}}, {{scale: 1, duration: {self.len:.2f}, ease: "none"}}, 0);
{chr(10).join(self.js)}
window.__timelines = {{ main: tl }};</script></body></html>''')

    # --- What comes out
    def hyperframes(self, *a, cwd=None):
        tmp = self.dir / "build/tmp"
        tmp.mkdir(parents=True, exist_ok=True)
        r = subprocess.run(
            ["npx", "--yes", HYPERFRAMES, *map(str, a)],
            cwd=cwd or self.page,
            env=dict(os.environ, HYPERFRAMES_NO_TELEMETRY="1", TMPDIR=str(tmp)),
            capture_output=True,
            text=True,
        )
        if r.returncode:
            sys.exit((r.stdout + r.stderr)[-3000:])

    def out(self, ext):
        d = self.dir / "out"
        d.mkdir(exist_ok=True)
        return d / f"{self.b['name']}.{ext}"

    def show(self):
        print(f"{self.b['name']}: {self.len:.1f} s")
        for c, j in zip(self.secs, range(99)):
            print(f"{c['a']:6.2f}  {c['title']}")
            [
                print(
                    f"{s['at']:12.2f}  {s['d']:.2f} s  {s['kind']} {s.get('take') or s.get('clip') or s.get('image') or s.get('stills')} {s.get('mark', '')}"
                )
                for s in self.shots
                if s["sec"] == j
            ]
        if self.inst:
            print(f"{self.inst:6.2f}  {self.b['installer']['title']}")

    def stills(self, times):
        self.build()
        parts = [times[i::3] for i in range(3) if times[i::3]]
        shots = {}

        def go(k):
            d = self.dir / f"build/stills-{k}"
            shutil.rmtree(d, ignore_errors=True)
            shutil.copytree(self.page, d, copy_function=os.link)
            self.hyperframes("snapshot", ".", "--no-end", "--at", ",".join(parts[k]), cwd=d)
            for t, f in zip(
                parts[k],
                sorted(
                    d.glob(".hyperframes/artifacts/snapshots/*/frame-*.png"),
                    key=lambda p: int(re.search(r"frame-(\d+)", p.name)[1]),
                ),
            ):
                shots[t] = f

        with ThreadPoolExecutor(3) as ex:
            list(ex.map(go, range(len(parts))))
        o = self.dir / "review/stills.jpg"
        o.parent.mkdir(exist_ok=True)
        subprocess.run(
            [
                "magick",
                "montage",
                *[shots[t] for t in times],
                "-resize",
                "800x",
                "-tile",
                "4x",
                "-geometry",
                "+4+4",
                "-background",
                "#444",
                o,
            ],
            check=True,
        )
        print(o)

    def render(self):
        self.build()
        raw = self.dir / "build/raw.mp4"
        self.hyperframes(
            "render",
            ".",
            "-f",
            60,
            "-q",
            "high",
            "-w",
            5,
            "--frames-cache-dir",
            self.dir / "build/frames",
            "--quiet",
            "-o",
            raw,
        )
        ff(
            "-i",
            raw,
            "-c:v",
            "libx264",
            "-preset",
            "medium",
            "-threads",
            8,
            "-crf",
            20,
            "-pix_fmt",
            "yuv420p",
            "-movflags",
            "+faststart",
            "-an",
            self.out("mp4"),
        )
        print(self.out("mp4"))

    def verify(self):
        f = self.out("mp4")
        sheet = self.dir / "review/sheet.jpg"
        sheet.parent.mkdir(exist_ok=True)
        ff("-i", f, "-vf", f"fps=1,scale=480:-2,tile=8x{int(self.len) // 8 + 1}", "-frames:v", 1, sheet)
        r = subprocess.run(
            [
                "ffmpeg",
                "-nostats",
                "-hide_banner",
                "-i",
                f,
                "-vf",
                "scale=640:-2,freezedetect=n=0.0003:d=0.9,blackdetect=d=0.05:pix_th=0.03",
                "-an",
                "-f",
                "null",
                "-",
            ],
            capture_output=True,
            text=True,
        ).stderr
        found = re.findall(r"(?:freeze_start|freeze_duration|black_start|black_duration): ?[\d.]+", r)
        print("frozen or black:", found or "none")
        print("contact sheet:", sheet)
        d = self.dir / "build/private"
        shutil.rmtree(d, ignore_errors=True)
        d.mkdir(parents=True)
        dots = pathlib.Path.home() / "dots-hyprland"
        at = sorted(
            {round(t, 2) for s in self.shots for t in (s["at"] + 0.45 * s["d"], s["at"] + s["d"] - 0.1)}
            | {self.start / 2, self.done - 0.1, self.len - 0.5}
            | ({self.inst + self.shown[-1]} if self.inst else set())
        )  # Each shot, however short
        if not (dots / "cli/demo.py").is_file():
            print("private: NOT CHECKED, the reader is in ~/dots-hyprland; read the contact sheet closely")
            return True
        sys.path.insert(0, str(dots))
        from cli import demo

        if not demo.private_terms():
            print("private: NOT CHECKED, this machine has no list of private terms")
            return True

        def frame(n):
            o = d / f"{n:03d}.png"
            ff("-ss", at[n], "-i", f, "-frames:v", 1, o)
            return o

        terms = {**demo.machine_terms(), **demo.private_terms()}
        with ThreadPoolExecutor(3) as ex:
            shots = list(ex.map(frame, range(len(at))))
            hits = [x for r in ex.map(lambda p: demo.leaks([p], terms, [p]), shots) for x in r]
        print(f"private: {len(shots)} frames read,", hits or "nothing found")
        return bool(found or hits)

    def webp(self, width=1600, fps=12, quality=60):
        import numpy as np
        from PIL import Image

        d = self.dir / "build/webp"
        shutil.rmtree(d, ignore_errors=True)
        d.mkdir(parents=True)
        ff("-i", self.out("mp4"), "-vf", f"fps={fps},scale={width}:-1:flags=lanczos", d / "%04d.png")
        files = sorted(d.glob("*.png"))
        prev, runs = None, []
        for f in files:
            a = np.asarray(Image.open(f).convert("RGB")).astype(np.int16)
            a[(np.abs(a - 10) <= 2).all(axis=2)] = 10  # The background is exactly #0a0a0a
            if prev is not None and np.abs(a - prev).max() <= 12:
                runs[-1][1] += 1
                continue
            Image.fromarray(a.astype(np.uint8)).save(f)
            runs.append([f, 1])
            prev = a
        args, t = [], 0
        for f, n in runs:
            ms = round((t + n) * 1000 / fps) - round(t * 1000 / fps)
            t += n
            args += ["-lossy", "-q", str(quality), "-m", "4", "-d", str(ms), str(f)]
        # A partial lossy frame leaves traces of the one before in the dark, so every frame is written whole
        o = self.out("webp")
        subprocess.run(
            ["img2webp", "-loop", "0", "-kmin", "0", "-kmax", "1", *args, "-o", str(o)],
            check=True,
            stdout=subprocess.DEVNULL,
        )
        print(f"{o}: {o.stat().st_size / 1e6:.1f} MB")


if __name__ == "__main__":
    if len(sys.argv) < 3 or sys.argv[1] not in ("plan", "build", "stills", "render", "verify", "webp"):
        sys.exit(__doc__)
    what, rest = sys.argv[1], sys.argv[3:]
    film = Film(sys.argv[2])
    if what == "plan":
        film.show()
    elif what == "stills":
        film.stills(rest[0].split(","))
    elif what == "webp":
        film.webp(*map(int, rest))
    elif what == "verify":
        sys.exit(film.verify())
    else:
        getattr(film, what)()
