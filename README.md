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

## What you can read

Edition 4 includes **865 simplified characters, 1,630 words, 409 practical phrases and 75 four-character expressions**. Each character appears in at least two distinct expressions. Try 井 in 水井 (a well), reverse it to get 井水 (well water), then look up 井底之蛙, the frog at the bottom of a well.

**On TestFlight build 1**, open Notebook → Settings → Check for updates. Build 1 already works offline. One update adds 24 characters, 36 walks and a collection of sayings. That’s 1,091 more expressions. Your bookmarks and review dates stay in place.

Each of the 865 characters has a linked history note. Tap any part for a short clue about that particular shape. For example, the same three strokes appear beside water in 汤, soup, and earth in 场, a place. The note shows where the longer 昜 went. You can trace 785 characters in parts. The other 80 stay whole, with individual strokes available in both views.

Every saying has an example and translation. The five collections include chengyu and everyday four-character expressions. Open 画蛇添足 to read why giving a snake legs can ruin a good thing. There are 72 source links for the sayings. Common wishes like 心想事成 have a usage note without an origin story.

| Try these walks | Distinct characters encountered so far |
| --- | ---: |
| 1–8 · menus, metro, shops, streets, rail, airports, prices and signs | 275 |
| 9–16 · breakfast, tea, markets, taxis, hotels, time and payments | 448 |
| 17–24 · deliveries, family, weather, sightseeing, errands and celebrations | 607 |
| 25–36 · reading, conversation, visiting relatives and changing trains | 759 |
| 37–48 · dish names, transit changes, shopping, receipts and deliveries | 765 |
| 49–56 · family messages, weather, studying together and appointments | 778 |
| 57–64 · repairs, street food, old towns, stories and everyday warnings | 837 |
| 65–72 · Sichuan menus, library returns, station boards, family photos and songs | 861 |
| Add the five collections of sayings | 865 |

Everything is open on day one. A first pass takes about 73, 109 or 173 days at 12, 8 or 5 new characters a day. The notebook counts characters you’ve explored. Remembering them takes further encounters.

For an ear-first route, try **Borrowing and returning**. Listen for 还 twice in 我还没还书, “I still haven’t returned the book.” Reveal one 还 at a time. The first is *hái* in 还没, “still haven’t.” The second is *huán* in 还书, “return a book.” Then open **Looking through family photos** and try 长 in 长发, long hair, and 长大, grow up.

Try the [six practice pictures and printable guide](Docs/Practice/README.md). Start with a message from home, a Sichuan menu or a row of shops. You can save any image to Photos or paste its Chinese text into Hanzi.

Under Places, the viewfinder accepts a photo from Photos or text you paste. You can edit the recognized text and follow the parts that appear in this edition. Check prices and directions against the original sign.

## Run on a Mac

Use Xcode 26 or later with an iPhone simulator runtime. The app targets iOS 17 and later. Open `Hanzi.xcodeproj`, select the **Hanzi** scheme and run on an iPhone or simulator. For a physical device, select your signing team and a bundle identifier you control. The project includes the offline edition and a pinned Swift package dependency. A first build needs network access to resolve SwiftFSRS.

```sh
bash Scripts/preflight.sh
swift test --disable-automatic-resolution -j 4
bash Scripts/ra.sh map
bash Scripts/ra.sh walk follow-the-rice
```

The headless walk uses Node 22.18+ and a dedicated simulator. See [contributor instructions](AGENTS.md) for the environment, UI tests and the signed export path. The [library guide](Docs/Library.md) covers editing, optional model assistance, source pins and offline updates.

## Data and licensing

Hanzi works as a guest. Optional Vapor sign-in opens a separate notebook on this iPhone. Use Notebook → Settings to export or merge progress with Files. [Privacy and storage](Docs/Privacy.md) describes exactly what leaves the phone.

The app and original materials use the [Functional Source License 1.1 with Apache 2.0 as the future license](LICENSE). This is source-available. The license grants each version’s Apache 2.0 license on its second anniversary. Separate licenses apply to [stroke outlines, dictionary data and dependencies](Docs/Library.md#sources-and-rights).
