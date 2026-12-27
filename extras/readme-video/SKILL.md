---
name: readme-video
description: Make or update the presentation video at the top of a repo's README, in the user's own look (words at the left, the real thing at the right, a monitor at both ends), from a storyboard kept in that repo. Use when the user asks for a README video, tour or demo clip, or to show a new feature in one that exists. Not for the room site's demo, DJ videos or a screen recording as it is.
---

# README video

One look for every repo. This folder has the look (`look.css`) and the tool (`film.py`); each repo has its
**storyboard**, a `.toml` with its sections, words and shots. dots-hyprland's is `demo/tour/tour.toml`: read it
as the example. Takes, covers and footage are heavy or not ours, so they stay out of git, in the storyboard's
`material` folder (`~/readme-video/REPO`).

Below, `film.py` is `python3 THIS_FOLDER/film.py`. It needs ffmpeg, npx, ImageMagick, `img2webp`, tesseract, Chrome, and
Python's numpy and Pillow.

## Make or update one

1. **Agree on the change** in words: which sections, in which order, what each one shows.
2. **Record** what is new, with invented data only. In dots: add moves to `demo/tour/moves/`, then
   `python3 demo/tour/record.py NAME` (about 6 times the take's length). A web app: Playwright's video, on a demo
   account. Never the user's real desktop, accounts or phone data.
3. **Edit the storyboard.** `STORYBOARD.md` has the format.
4. `film.py plan S.toml`: the times. `film.py stills S.toml 3,8.5,12`: pictures; look at each shot's start, middle
   and end, and at every change of section, before you render.
5. `film.py render S.toml` (about 4 minutes for a minute of film; run it in the background), then `film.py verify
   S.toml` and look at its contact sheet yourself.
6. **Show the user the mp4** and wait for their yes. Only then `film.py webp S.toml` and a pull request with the
   WebP and its credits: each one adds about 8 MB to the repo's history for good, so never one per try.
7. Copy the material (not `build` or `review`) to the user's other machine, if their memory or rules name one.

For options, make one 15-second sample each and compare them, not three whole films.

## What the user settled on

- About a minute, silent, dark. The words stand still, never over the desktop; only pressed keys go over it.
- In the order things are on screen, left to right. A sidebar is always whole, at full height.
- Each section shows one thing being used, and what opens (a film, a photo, a page) grows out of its place.
- One pace, about 1.2 to 1.5. The pointer arrives about 0.4 s before each click and the result stays at least 0.8 s.
  Only a row of similar cards goes faster (2).
- Zoom only where there is something to read, once per section, and hold it. No motion without a reason.
- A shot starts on what the one before left on screen: a tab recorded in another order flashes the wrong page.
- The real wallpaper, solid windows. It starts and ends on the same monitor, so it loops.

## Before it leaves the PC

- Nothing personal: no names, addresses, machine names, real photos, money or papers. `verify` reads two
  frames of every shot for this machine's private terms ("NOT CHECKED" is a failure); you still look at every picture.
- Covers and wallpapers belong to others: say so under the video. Footage under CC BY needs its author, licence and
  link there too.
- The README's `alt` text says what the video shows.
