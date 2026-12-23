# FastSwipe

**Switch desktops on your MacBook faster, and keep it smooth.**

macOS takes its time when you swipe between desktops (Spaces): the screen slides over, then slows down and settles for most of a second. FastSwipe is a small, handy menu bar app that fixes this. The animation is still there and still smooth, but it is much faster and no longer drags at the end.

<img src="docs/menu.png" width="290" alt="FastSwipe menu: a checkbox and a speed slider for the trackpad, Mission Control, Control + arrows and Command + Tab">

## What it speeds up

Each one has its own switch and its own speed slider.

| | On by default |
|---|---|
| Trackpad swipe between desktops | Yes |
| Trackpad swipe into and out of Mission Control | Yes |
| Control + ← / → | No |
| Command + Tab to an app on another desktop | No |

**Recommended speed: ×12.** At this speed switching feels the smoothest and most comfortable. This was judged on a 120 Hz MacBook Pro display; on a 60 Hz display you may prefer a slightly different value. A swipe faster than the slider setting keeps the speed of your fingers.

## Install

Requires macOS 11 or later. Built for Apple silicon (M1 and newer) and Intel.

1. Download **FastSwipe.zip** from the [latest release](../../releases/latest), unzip it and move **FastSwipe** to Applications.
2. Open it. The app is not notarized by Apple, so macOS will block it the first time. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
3. Turn on **FastSwipe** in **System Settings → Privacy & Security → Accessibility**. Without this, macOS does not let an app change swipes.
4. Click the hare in the menu bar and choose your speed. **We recommend ×12**: it feels the smoothest and most comfortable.

To start it automatically, choose **Open at Login** in the menu (macOS 13 or later).

Prefer to build it yourself? Install the Xcode command line tools and run `./build.sh`. The app appears in `build/`.

## Privacy

- No network code, no analytics, no logs.
- The only thing it saves is your own settings: which modes are on and their speeds.
- With the default settings it receives trackpad swipe events only.
- **Control + arrows** and **Command + Tab** need to see key presses. While either one is on, FastSwipe checks each key against the few it needs and passes everything else on. Keys are never saved or sent. With both off, it does not listen to the keyboard at all.

## Good to know

- Tested on a MacBook Pro with M1 Pro and macOS 15.5. Reports from other Macs and macOS versions are welcome in Issues.
- It relies on swipe events that Apple does not document, so a macOS update could break it.
- With several displays, Command + Tab uses the normal macOS animation when the app is on a display other than the one under the pointer. Multiple displays have not been tested.
- System Integrity Protection stays on, and no system settings are changed.

**The menu says "Needs Accessibility access" after an update?** macOS treats a new version as a different app. In the Accessibility list, remove FastSwipe with the **−** button, then open the app and turn it on again.

## Problems, bugs, ideas

Something does not work, or you do not like how it feels? Please [open an issue](https://github.com/dredd-png/FastSwipe/issues/new) and describe it. I will do my best to fix it.

It helps to include your Mac model, macOS version, FastSwipe version and the speed you use. Issues are public, so please leave out personal information.

## How it works

While your fingers are on the trackpad, the Dock moves the screen exactly with them. The slow part starts when you let go. FastSwipe holds back the "let go" event, carries the screen the rest of the way itself, one step per display refresh, and only then releases it. There is almost nothing left for the Dock to slow down.

**Does the screen jump or bounce slightly at the end?** The travel distance was measured on one Mac. You can adjust it in Terminal, with no restart needed: raise the number a little if the screen jumps forward at the end, lower it if it goes too far and comes back. Small steps such as 0.02 are enough.

```sh
defaults write io.github.dredd-png.fastswipe screenProgress -float 1.3125
```

## Languages

English, Chinese (Simplified), French, German, Italian, Japanese, Portuguese (Brazil), Russian, Spanish and Ukrainian. The app follows your system language.

## License

[MIT](LICENSE)
