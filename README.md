<img src="App/Assets.xcassets/AppIcon.appiconset/Hanzi.png" width="84" alt="The Hanzi seal, 字 drawn with six curling brush strokes">

# Hanzi

An iPhone reader for people who can hear more Mandarin than they can read. Start with a real task, like ordering noodles, then follow a sound, a shape or a story as far as you like.

<p>
  <img src="Docs/menu.png" width="30%" alt="A large 饭 above three dishes on a small handwritten menu">
  <img src="Docs/sound.png" width="30%" alt="The 反 in 饭 lights up and explains the sound change">
  <img src="Docs/family.png" width="30%" alt="Five related characters with the 青 strokes highlighted">
</p>

## Your first five minutes

1. **Tap the left of 饭.** The three red strokes are 饣, the short form of 食. Tap the right. Say 反 *fǎn* with a falling tone to get 饭 *fàn*. Open the linked history or step through the strokes.
2. **Follow the menu.** Try 蛋炒饭. Find 炒饭 inside the dish, then follow 火 into other ways to cook. Open 牛肉面 to remember the noodles.
3. **Start from a sound.** In Places, open At a noodle shop and choose Listen first. With 牛肉面 already in your notebook, you’ll see three spaces followed by 牛肉面. Listen at normal speed or slow it down. Tap one space or show the whole line.
4. **Wander.** The Atlas places similar expressions near one another. Tap a neighbor to move the center, then tap the center to read. The grid button opens the larger map.
5. **Keep a thread.** Bookmark what you like. If you want to practice, choose a recall rating. FSRS-6 brings the item back alongside your reading. Looking around never creates a score.

<p>
  <img src="Docs/voice.png" width="30%" alt="The familiar 牛肉面 remains visible with three spaces before it">
  <img src="Docs/atlas.png" width="30%" alt="A grid of related foods around 米饭">
  <img src="Docs/story.png" width="30%" alt="The story of drawing feet on a snake and when to say 画蛇添足">
</p>

## How far the first library goes

The bundled edition includes **841 simplified characters, 788 words, 175 practical phrases and 60 four-character expressions**. Each expression has a usage example and translation. Some common four-character wishes sit alongside traditional chengyu. Short usage and memory cues are separate from linked form histories and source stories. A visible shape can help you remember a character even if its historical role is uncertain.

| Try these walks | Distinct characters encountered so far |
| --- | ---: |
| 1–8 · menus, metro, shops, streets, rail, airports, prices and signs | 275 |
| 9–16 · breakfast, tea, markets, taxis, hotels, time and payments | 448 |
| 17–24 · deliveries, family, weather, sightseeing, errands and celebrations | 607 |
| 25–36 · reading, conversation, visiting relatives and changing trains | 759 |
| Add the four collections of sayings | 841 |

Everything is open on day one. A first pass takes about 71, 106 or 169 days at 12, 8 or 5 new characters a day. The notebook counts characters you’ve explored. Remembering them takes further encounters.

Under Places, the viewfinder accepts a photo from Photos or text you paste. You can edit the recognized text and follow the parts that appear in this edition. Check prices and directions against the original sign.

## Run on a Mac

Use Xcode 26 or later with an iPhone simulator runtime. The app targets iOS 17 and later. Open `Hanzi.xcodeproj`, select the **Hanzi** scheme and run on an iPhone or simulator. For a physical device, select your signing team and a bundle identifier you control. The project includes the offline edition and a pinned Swift package dependency. A first build needs network access to resolve SwiftFSRS.

```sh
bash Scripts/preflight.sh
swift test --disable-automatic-resolution -j 4
bash Scripts/ra.sh map
bash Scripts/ra.sh walk follow-the-rice
```

The headless walk uses XcodeGen, Node 22.18+ and a dedicated simulator. See [contributor instructions](AGENTS.md) for the environment, UI tests and the signed export path. The [library guide](Docs/Library.md) covers editing, optional model assistance, source pins and offline updates.

## Data and licensing

Hanzi works as a guest. Optional Vapor sign-in opens a separate notebook on this iPhone. Use Notebook → Settings to export or merge progress with Files. [Privacy and storage](Docs/Privacy.md) describes exactly what leaves the phone.

The app and original materials use the [Functional Source License 1.1 with Apache 2.0 as the future license](LICENSE). This is source-available. The license grants each version’s Apache 2.0 license on its second anniversary. Separate licenses apply to [stroke outlines, dictionary data and dependencies](Docs/Library.md#sources-and-rights).
