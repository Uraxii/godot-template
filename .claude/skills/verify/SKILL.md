---
name: verify
description: Capture screenshots or video of the running game as proof for a PR body. Use before you add evidence to a PR.
---

# Verify

Run the story in the game and record it with Godot's Movie Maker (`--write-movie`). Tests are not a substitute: the proof shows what a player sees.

## Make a playtest scene

A gameplay change has a scene `src/levels/playtest/<story>.tscn` that stages the story. Its script performs the player's actions, for example with `Input.action_press()` at set frames, so the recording needs no hands. Drive the same input path a player uses, not a debug call or a setter.

## Capture

Run from the repo root. Movie Maker needs a display, so do not pass `--headless`. On a Linux machine with no display, put `xvfb-run -a` in front.

```sh
mkdir -p .godot-evidence/<task>
mise exec -- godot --path src res://levels/playtest/<story>.tscn \
  --write-movie "$PWD/.godot-evidence/<task>/frame.png" --fixed-fps 30 --quit-after 150
```

- `frame.png` writes one numbered PNG per frame. Use `capture.avi` for video.
- `--quit-after` is the number of frames: 150 at 30 FPS is 5 seconds.
- The movie path is absolute, because `--path src` changes the base folder. Git ignores `.godot-evidence/`.
- GitHub does not play AVI. Convert it: `ffmpeg -i capture.avi capture.mp4`.

## Networked stories

Run the scene twice at the same time, once as `-- host <port>` and once as `-- client <port>`, each with its own movie path. The scene reads the role from `OS.get_cmdline_user_args()`. Movie Maker fixes the frame step, but the network runs in real time, so the two frame numbers do not match. Choose frames by what they show.

## Check the evidence

- Open each image that you attach and look at it.
- Show the action and its result: one shot before and one after.
- For a networked story, show each peer's view of the same event.
- Read the output. A `SCRIPT ERROR:` line means the capture does not count.
- When a story needs sound, check the audio in the video.

Then attach the files with the `ship-task` skill. When you cannot reach or render a story, say so in the PR with the command you ran.
