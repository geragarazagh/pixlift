# Ideas for Pixlift, 22 Dec 2026

What people complain of and ask for in Mac screenshot and recording apps, what follows for Pixlift, and which of it is drafted. Read against main d90beef and the owner's earlier decisions.

## What people say

**What the counts rest on.** 325 posts, reviews and issues dated 22 Dec 2025 to 22 Dec 2026, by about 276 people. Collecting was stopped before it was finished, so the numbers show what is common, not how common.
- Where from: Hacker News 88, V2EX 50, Product Hunt 47, TidBITS Talk 33, Mac Power Users 14, Trustpilot 13, Apple Developer Forums 11, Setapp 11, Mac App Stores 10, everything else 48. Thin: GitHub 7, MacRumors 6, Apple Community 1. Reddit was closed to us.
- About what: macOS's own tool 104, CleanShot X 33, Snagit 26 (often no word on Mac or Windows), Screen Studio 14, Shottr 12, the rest one to a dozen each.
- "People" counts each name once per group; one post can be in several groups. A few threads were logged twice, which this evens out. Nobody here wrote about Pixlift.

| Group | People | On macOS's own tool | Pixlift today |
|---|---|---|---|
| Permission prompts, and things a macOS update broke | 43 | 12 | the same monthly question as every app |
| Price, subscriptions, licences, support | 43 | 0 | free |
| Crashes, slowness, memory | 41 | 1 | small, no window open |
| Too many steps, or too much app | 37 | 16 | one key each; this is what Pixlift is for |
| Where did it go: folder, name, clipboard, full Desktop | 36 | 26 | folder and clipboard set once |
| Editing and zooming a recording | 31 | 1 | turned down: no editor |
| Marking up, backgrounds, window corners | 27 | 9 | turned down: no editor |
| What a recording takes: area, size, GIF | 26 | 9 | whole display only |
| A recording that fails, stops or has no sound | 21 | 5 | partly covered |
| Shortcuts and menus | 20 | 15 | any key can be set |
| Colour, pixel size, several displays | 19 | 12 | the display's own pixels and profile |
| Scrolling capture | 17 | 3 | turned down |
| The floating thumbnail | 14 | 14 | none, on purpose |
| Cloud and secrets in pictures | 13 | 2 | nothing leaves the Mac |
| Text from the screen | 11 | 0 | Copy Text |
| History of captures | 11 | 3 | turned down: a clipboard manager's job |
| Black pictures of protected video | 7 | 7 | macOS's rule, not ours to change |

**Too many steps, or too much app**
- "[It's way too complex for such a simple task.](https://talk.macpowerusers.com/t/cleanshot-x-alternatives-anyone-using-macshot-io/45437/16)" (Bette, on Macshot)
- "[I moved away from CleanShotX (way too much stuff I didn't need)](https://talk.macpowerusers.com/t/cleanshot-x-alternatives-anyone-using-macshot-io/45437/5)" (fuchsr)
- "[I have to make 4 steps in order to take a screenshot and paste](https://news.ycombinator.com/item?id=49161607)" (eliseinicolae, on macOS's tool)

**Where did it go**
- "[クリップボードにコピーしたつもりが、できてなかった！いやできていた？](https://note.com/keimasuda/n/nc0a4f2a01753)" (thought it was on the clipboard; it wasn't; or was it?)
- "[Screenshot -> Find the file -> Drag into chat -> Switch back](https://news.ycombinator.com/item?id=47494932)" (al_borland)
- "[My desktop has around 200 "Screenshot at..." files right now](https://www.producthunt.com/products/nameshot-2)" (Tina Chhabra)
- Two people could not save to an [external disk](https://note.com/mofp/n/nd850743f90e9) with macOS's tool.

**What a recording takes**
- "[最希望能截取一小块区域为 gif 动图](https://cn.v2ex.com/t/1257886)" (most wants to take a small area as a GIF; iThink)
- "[I retake the same screenshot two or three times when I'm trying to get the crop right](https://www.producthunt.com/products/caplio)" (Gal Dayan)
- Of the 26 people only two or three want to record a part of the screen; the rest write about window captures, size, codecs and GIFs.

**A recording that fails, stops or has no sound**
- One post: macOS's own recording [ends by itself after 10 to 15 minutes](https://developer.apple.com/forums/thread/822439), with no warning.
- "[some minutes (or even hours) into the recording we'd stop receiving frames](https://developer.apple.com/forums/thread/812355)" (a developer; reliably so with under about 8 GB of free disk)
- "[It is capturing the video but not the internal sound.](https://forums.macrumors.com/threads/screen-recording-is-not-capturing-sound.2475174/?post=34351573)" (Cmd_Z_4ever)

**Text from the screen**
- "[还要弹出新的对话框来复制文字](https://fast.v2ex.com/t/1257886?p=2)" (it even opens another dialog to copy the text; Shawn01, on iShot)
- "[it takes up to a minute to recognise captured text](https://setapp.com/apps/cleanshot/customer-reviews)" (Neil MK, on CleanShot X)

**What follows.** The loudest wishes (an editor, zooms, scrolling capture) are what Pixlift decided not to be, and nothing in these posts answers those reasons: the same people leave apps for having too much. What fits is to do the few things Pixlift has more completely, with nothing to set.

## Candidates, best first

"Often" is my judgement of use, not a count. Lines are of app code, without tests.

### Drafted

1. **A wrapped paragraph is copied as one line** (`draft/copy-paragraphs`)
   - Does: Copy Text joins the lines that the window had wrapped; lists, code, tables and addresses keep theirs.
   - Helps: everyone who pastes copied text into a message or a note. Daily. Nobody in the posts asked for it: it comes from the code.
   - Costs: about 150 lines in a file of its own; nothing in the window.
   - Can go wrong: a list whose items all start with a small letter can be joined. Tried on made-up lines only, not on Vision's own boxes.
2. **Press the key twice: the same portion again** (`draft/same-portion`)
   - Does: a second press while the crosshair is up takes the portion selected last, as a picture or, with Copy Text, as text.
   - Helps: before and after, charts, subtitles, documentation. Several times a week; daily for some.
   - Costs: about 110 lines; a tooltip, no key and no row.
   - Can go wrong: rests on an attribute that macOS writes on the picture (check it first); an accidental double press now takes a picture.
3. **Record Selected Portion** (`draft/record-portion`)
   - Does: Apple's crosshair, then a recording of just that portion.
   - Helps: anyone who shows one window or one corner. Weekly. Few posts ask for it outright, and no earlier decision rules it out.
   - Costs: about 120 lines and one more row and key in the window: the dearest in clutter.
   - Can go wrong: the same attribute; what lies outside the portion is gone for good.
4. **A recording is never quietly incomplete** (`draft/whole-recording`)
   - Does: no idle sleep while recording; an unplugged microphone is replaced by the default one; an alert when macOS ended the recording or no microphone was left.
   - Helps: long recordings: calls, lectures. Rarely, and then it saves the hour.
   - Costs: about 80 lines; nothing in the window.
   - Can go wrong: none of it could be compiled or run here; swapping the microphone is the riskiest part.

### Next

5. **Copied code keeps its indentation**
   - Does: Copy Text puts the spaces back in front of lines in a fixed-width font, from where each line starts.
   - Helps: everyone who copies code or a terminal from a picture or a video. Weekly. Vision gives every line without its margin, so Python comes out broken.
   - Costs: about 30 lines on top of draft 1, which already tells such a font apart; no clutter.
   - Can go wrong: a line number column or a prompt taken for text; one space too many where Vision's box is off.
6. **A cancelled recording goes to the Trash**
   - Does: Command-Esc moves the movie to the Trash instead of deleting it at once.
   - Helps: whoever presses it by mistake. Rarely, and then it saves the whole recording.
   - Costs: about 10 lines; no clutter.
   - Can go wrong: a long recording takes up disk until the Trash is emptied, and something meant to be gone is still there.
   - Decided otherwise on 9 Dec (delete, keep nothing). What that didn't weigh: the same keys cancel a dictation in STT, so a press that comes a moment late lands on the recording, with no way back.
7. **Area screenshots in full resolution on macOS 27**
   - Does: if macOS writes a selected area at half its pixels, takes the same place again in full through ScreenCaptureKit.
   - Helps: every area screenshot and Copy Text of small print, if it is true. [One developer reports it](https://github.com/mstallone/retinashot); not verified. Check: `/usr/sbin/screencapture -i -x /tmp/a.png`, then `sips -g pixelWidth /tmp/a.png`: twice the points on a Retina display, or not. If not, this goes to the top.
   - Costs: about 30 lines with portion.swift from draft 2; no clutter.
   - Can go wrong: the second picture is a moment later than the first.
8. **A sound when it is ready to paste**
   - Does: Copy Text and a finished recording play the screenshot sound when they are on the clipboard or saved; the alert sound when no text was found.
   - Helps: anyone who pastes too early and gets the old clipboard. Daily.
   - Costs: about 8 lines; no clutter. Silent when the system's interface sounds are off, as the screenshot's is.
   - Can go wrong: one more sound for people who like quiet.
9. **A copied screenshot can also be pasted as text**
   - Does: the clipboard item offers the picture's text too, read only when an app that takes no pictures asks for it.
   - Helps: one key less to think about. Nobody has it.
   - Costs: about 20 lines; no clutter.
   - Can go wrong: an app that takes both may choose the text, and clipboard managers ask for everything, so every screenshot would be read. That breaks "the same way every time" unless a trial shows otherwise.

### Looked at and left
- **A recording that follows its window** when it is moved: real, but a second way to pick what is recorded. See how draft 3 is used first.
- **Say it when the disk is nearly full** before a recording: two posts; draft 4's alert covers the end of it.
- **The app's name in the file name:** several people have files by the hundred that they can't tell apart. The names were decided as plain time, and a name would tell others which app was open.
- **Scrolling capture, an editor, zooms, GIF, history, pinning, a timer:** turned down before. The posts add numbers, not a new argument; scrolling capture is also the function people most often call broken.
