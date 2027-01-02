# Editing the library

Each edition runs from checked-in files. Normal app builds, tests and reading never invoke a model. A content release is a reviewed data change to this repository. A new iOS build is needed for changes to app behavior, schema (raise `schema` in `Tools/pack.py` so older builds stop at the manifest), the six bundled signs or the initial offline edition.

## Reading sources

| File under `Readings/` | Contents |
| --- | --- |
| `places.txt` | Ordered scenes, one anchor character and a mix of words and spoken phrases |
| `sayings.txt` | Five themed collections of common four-character expressions |
| `figures.txt` | Themed collections of expressions that read in pieces, from 东西 and 冰箱 to 吃醋 and 铁饭碗 |
| `literal.txt` | Scene words that also show their pieces before the meaning, as in 马上: horse + on |
| `characters.tsv`, `words.tsv` | Written form, pinyin, concise English gloss, usage or memory cue |
| `atlas-lines.txt` | Optional line breaks for longer expressions on small Atlas tiles |
| `groups.txt` | Stroke assignments for whole characters and hand-edited groups |
| `parts.txt`, `components.txt` | Character-specific roles and cues, component pronunciations, glosses and full forms |
| `context.txt` | Sense overrides within an expression or under a particular pronunciation |
| `examples.tsv` | An example in conversation and translation for every saying and figurative expression |
| `history.tsv` | Written form, lookup key and an original English historical note |
| `pictures.txt` | Ordered emoji or SF Symbol names, spoken descriptions and exact targets |
| `stamps.txt` | Seal, title and story with three expressions and a cue for each |

Each written form has one stable key. Keep expressions within 16 characters. Every character needs its own entry and at least two different expressions you can reach from it. A multi-character expression has one home scene or collection. Other connections are computed across all scenes. Use the underlying tones for 一, 不 and third-tone sequences before tone sandhi. Leave neutral syllables unmarked, including 不 in 看不懂 and 睡不着. Keep one syllable per written character for alignment. The packer starts with a syllable override, then applies matching subwords at the tapped index from shortest to longest. An exact term therefore takes priority. When two equally long matches disagree, add a longer context that disambiguates the occurrence. Remove any clue made redundant by more specific matches. Use a separate final `r` for 儿化 as in `nǎ r`. The line display joins this as *nǎr*.

Use a concrete clue someone can try on a sign or in conversation. If a visual trick is invented, present it as a memory aid. For a historical claim, check the corresponding scholarly entry and supply a reference. Character keys point to [CUHK’s Multi-function Chinese Character Database](https://humanum.arts.cuhk.edu.hk/Lexis/lexi-mf/) using the appropriate older form. A key like `moe380` identifies a numbered entry in the [Ministry of Education Dictionary of Chinese Idioms](https://dict.idioms.moe.edu.tw/idiomView.jsp?ID=380&la=0&webMd=2). Distinguish a traditional explanation from a secure reading. A radical used to index a character can have a different role in its history.

### Figurative expressions

A figurative expression shows its literal reading before its meaning: 吃 eat + 醋 vinegar = ?. Give every character a gloss in `context.txt`, preferably keyed by the whole expression so a shorter word can't override it, and give each one an example that contains it unchanged. Put register in the note: say when a word is rude, teasing, regional or dated, and warn about a second meaning a learner could stumble into, as with 下海 and 吃豆腐.

A scene word listed in `literal.txt` keeps its home and shows the same line. Give each figure a picture of the literal scene in `pictures.txt`, such as a horse and a tiger for 马马虎虎, so the hint before pinyin doesn't give the meaning away.

An origin story in `history.tsv` uses the source `zdic`, which links to the 汉典 entry, or `told` for a popular explanation the sources don't establish. The app labels a `told` story "A story people tell". Check a `zdic` story against the text it names, such as 史记, 晋书 or 新五代史, and keep a later retelling apart from the earliest version: the vinegar in 吃醋 is not in 隋唐嘉话. Each new character still needs a second expression, a CUHK-backed form note and its parts.

### Checking an everyday scene

Compare the vocabulary with public signs, menus and dictionaries. Write fresh explanations and examples. For the morning tea walk, check [Guangzhou’s account of dim sum](https://wglj.gz.gov.cn/gzdt/zwxx/content/post_11040948.html). Compare the cuts on [a hot pot menu](https://www.haidilao.com/cate/dish/specialty) with the dictionary reading [肚 dǔ for tripe](https://dict.concised.moe.edu.tw/dictView.jsp?ID=9297&la=0&powerMode=0). A table of departures has several different times. [Shanghai airport’s 截载时间](https://www.shanghaiairport.com/jzsj/) is a check-in cutoff. Keep schedules and operating rules out of the examples.

For an older writing, the lookup key can differ substantially from the modern form. The bronze inscription behind 糯 is discussed under [需](https://humanum.arts.cuhk.edu.hk/Lexis/lexi-mf/search.php?word=%E9%9C%80). The four dots under 蘸 are a useful way to picture dripping sauce. [The entry for 蘸](https://humanum.arts.cuhk.edu.hk/Lexis/lexi-mf/search.php?word=%E8%98%B8) leaves the original construction uncertain, so the four dots are labeled as a visual cue.

### From the train platform to a table

Compare [拿鐵 in a guide to ordering coffee](https://multilingual.mofa.gov.tw/web/web_UTF-8/out/4302/43-2.pdf#page=54) with the rail sense of 铁 on the other two signs. The 回 stamp follows pork back into the wok. [A description from Sichuan](https://www.scspc.gov.cn/dbfc/202305/154903.html) describes cooking and slicing the meat first. The story sticks to the cooking sequence and leaves out the origin legend.

For the 票 stamp compare [a shopper’s 小票 and 发票](https://liaoning.chinatax.gov.cn/art/2026/5/18/art_813_166669.html). A seal distinguishes the invoice in the hint. It’s a memory aid. You can also see 电子发票 on a phone. The 空 stamp uses *kōng fáng* for a vacant room, as in [the first page of this hotel dialogue](https://www.digmandarin.com/wp-content/uploads/2017/04/Hotel-Conversation-in-Chinese-PDF.pdf#page=1). The note also recognizes [the alternative *kòng fáng* in a hotel example](https://products.innovativelanguage.com/books/CORE2000/Chinese_CORE2000.pdf#page=115). In 有空常回来, 有空 means having time to spare.

### When a relative spells a name aloud

Names for visible pieces can differ from the history in the character entry. Compare the ways people identify surnames in [People’s Education Press’s 姓氏歌](https://www.pep.com.cn/xw/zt/hd/ywsd/sfsd/1x/201901/t20190103_1934991.shtml) with the historical discussion of [胡](https://humanum.arts.cuhk.edu.hk/Lexis/lexi-mf/search.php?word=%E8%83%A1). A speaker can call the right side 月. The ink group retains its flesh label ⺼. For [章](https://humanum.arts.cuhk.edu.hk/Lexis/lexi-mf/search.php?word=%E7%AB%A0), identify 立 and 早 as modern shapes. The interpretation of the early bronze form is uncertain.

For the short middle syllable in 听不懂, 行不行 and 等一等, follow the relaxed reading described in [Inner Mongolia Normal University’s phonetics guide](https://pc.imnu.edu.cn/info/1063/1097.htm). This edition uses *bu* and *yi* in those positions. People may stress the syllable in careful speech. 一 in 第一笔 and 不 in 不要辣 keep their lexical tones in the transcription. Check both occurrences in 眼睛的睛. The second syllable of 眼睛 is light. The final character carries its own tone.

## Read a character from the ink

Start with the outlines and matches in the pinned Make Me a Hanzi files. A group needs a readable label, a role and a short hint for this character. Use `meaning` or `sound` for a supported clue. Use `shape` for a visual resemblance, including modern shortcuts that only happen to sound alike. Use `whole` for a character learned as one unit. Each `character|symbol` pair gets one entry in `parts.txt`. The three 口 in 品 share a single cue and can still be tapped separately. The code takes every role and cue from these entries.

When a split would leave unnamed strokes or suggest a misleading relationship, add a row in `groups.txt`. Take `州|川丿丶丶|213141`. Part 1 is 川. In pen order, strokes 2, 4 and 6 belong to it. The three shorter marks are parts 2, 3 and 4. A single shape such as `毛|毛|1111` keeps all strokes together. Check the colored paths on the phone. For a variant without an available font glyph, use an identifiable full form and explain the visible difference in the hint. The three strokes on the right of 汤 and 场 share the label 昜 this way.

Run the preflight after repacking. It checks the edited ownership, exact coverage, labels and cue text. The Swift tests sample visible points on every group, call the same hit test used on the phone, and check the Chinese characters in the text with Core Text. For a new label or rare variant, also check the target iOS runtime.

## Edit a reading

Hanzi ships `Core/Passages.json` as a Swift package resource. The edition download updates the dictionary. New reading screens, passages, and fonts ship with the app.

Each passage ID identifies one version. Bookmarks refer to its zero-based line and character offsets. Give a changed line or answer a new ID and keep the previous ID reserved. Reuse the same written entry for scheduling. Never put a whole message, price, or personal excerpt in a journal event.

A bar in `words` marks a boundary in that occurrence. Preserve punctuation, speakers, and order. Check that the spans reconstruct the line, the intended character is selected after repeated occurrences, and the active syllable and sense agree. Compare the two 还 in 我还没还书. Test the correct action, a plausible mistake, and a changed line that reverses the action. Keep day 7 and day 28 items outside recommendations, ordinary practice, and saved sources.

`Core/CueFamilies.swift` assigns recurring memory cues. Keep a color paired with a symbol and an accessible name. Use a component as a fallback only for a documented meaning part. Check the cue in context and leave it out when the sense changes. Run the passage and practice tests, then follow the saved card back to its highlighted source in the simulator walk.

## Edit paired forms and the Taiwan course

Follow the [course coverage and verification guide](Taiwan.md). Each key in `Core/Taiwan/Forms.tsv` has one context-specific Traditional spelling, including words written the same way. A reading override, usage note, or search alias is optional. A word such as 捷運 has its own entry in the course. Avoid substituting it for 地铁 in saved lines. Use `Sentences.tsv` for complete examples. Match the length and verify both occurrences of repeated characters. Never convert a user's excerpt in place.

After reviewing the packed edition, update the edition and reader digest in `Core/Scripts.swift` to match `Library/current.json`. This binds the supplement to a specific reader. An unrecognized download falls back to the original script. Ship reviewed supplements with the app. Changes to quiz IDs or meanings also need a new `PublicQuiz.version` to invalidate pending invitations.

## Prepare a change

For a wording, pronunciation or history correction use Python 3. Check the largest edition already published in `Library/current.json`, then choose the next number.

```sh
python3 Tools/pack.py --edition 14
bash Scripts/preflight.sh
python3 Scripts/test.py origin/main
```

The last command runs the package tests and stages the five public files from the specified Git revision in a temporary directory. It opens the previous edition, exercises the real update code against the working copy, checks which files were fetched, and reopens the cache offline. CI runs this against the first parent of the merge commit. An unchanged library fetches only its manifest.

For a new chapter, first add the scene and review new terms, context clues and character entries. For a new component hint, label or form rebuild the dictionary too. Rebuild the Atlas when the list of expressions or their grouping changes. Run the final pack command only after rebuilding all affected resources.

The full preparation environment used Python 3.12. Set `SOURCES` to an empty directory outside the checkout and use a virtual environment.

```sh
python3.12 -m venv "$SOURCES/venv"
source "$SOURCES/venv/bin/activate"
python -m pip install -r Tools/requirements.txt
git clone https://github.com/skishore/makemeahanzi "$SOURCES/makemeahanzi"
git -C "$SOURCES/makemeahanzi" checkout --detach bddc96d41bef78427ed0e034e9f7e31d71fd1b92
model=https://huggingface.co/Xenova/bge-small-zh-v1.5/resolve/75c43b069aac4d136ba6bc1122f995fedcfd2781
curl -fL --max-time 600 "$model/onnx/model_quantized.onnx" -o "$SOURCES/bge.onnx"
curl -fL --max-time 120 "$model/tokenizer.json" -o "$SOURCES/tokenizer.json"

python Tools/forms.py "$SOURCES/makemeahanzi"
python Tools/review.py Readings
python Tools/map.py "$SOURCES"
python Tools/pack.py --edition 14
python Tools/taiwan_ink.py "$SOURCES/makemeahanzi"
python Tools/guides.py "$SOURCES/makemeahanzi"
bash Scripts/preflight.sh
```

`review.py` lists differences with pypinyin for a reader to resolve. It looks at each occurrence, including the two readings in 我还没还书. The numbers in brackets are one-based positions. With a packed dictionary it also compares component readings and flags possible conflicts between sound cues and the characters they describe. It never changes a reading by itself. Spoken neutral tones, context-dependent readings and erhua can differ from automatic suggestions. `forms.py` checks the two source digests and maps source stroke matches to component indices. Interleaved strokes in enclosing forms such as 国 stay with the correct part. Some forms stay whole where geometric cuts would imply a misleading origin. Each path belongs to exactly one selectable group.

Both writing tools use the same outlines and pen paths. The pinned source draws 内 and 內 with a short final mark. For 內, the generator keeps the frame and fits the two strokes of 入 from the same source to it. The right-falling stroke starts above the frame and passes through the top. Compare [Taiwan’s entry for 內](https://dict.variants.moe.edu.tw/dictView.jsp?ID=2683) and [the stroke order](https://stroke-order.learningweb.moe.edu.tw/dictMean.jsp?ID=20839&la=0).

Check the first stroke of 戶 in 開戶 and the top of 丟. The pinned drawings begin like 户 and 丢. The Taiwan drawing for 戶 uses the first four strokes of 所, scaled to fill the square. Its first two strokes fall to the left. The first stroke of 丟 comes from 王 and runs to the right. Check the [entry for 戶](https://dict.variants.moe.edu.tw/dictView.jsp?ID=16592), [its stroke order](https://stroke-order.learningweb.moe.edu.tw/dictMean.jsp?ID=25142), and the [entry for 丟](https://dict.variants.moe.edu.tw/dictView.jsp?ID=144). All of these adjustments use the same licensed graphics.

`guides.py` extracts the pen paths for those outlines. It rounds coordinates to the nearest unit and keys each group by the digest of its ordered outlines. If an update changes a shape, the reader compares its outlines without a direction hint until a matching guide ships. Run `HANZI_CHECK_INK=1 swift test --disable-automatic-resolution -j 4` to check missing, distorted, and reversed strokes across every bundled form.

Use `HANZI_CHECK_INK=1 HANZI_ALL_PAIRS=1 swift test -c release --disable-automatic-resolution -j 4 --filter similarLookingModelsRemainDistinct` for every pair of distinct reference forms with the same stroke count. The normal sweep checks the beginner set and selected look-alikes against the reader. Both use reference paths. Try independent handwriting as well.

When the pen reaches past a printed tip, the comparison measures length separately from shape. A complete drawing can stretch or shrink along one axis by up to a factor of 1.25. For [己](https://dict.variants.moe.edu.tw/dictView.jsp?ID=12656) and [已](https://dict.variants.moe.edu.tw/dictView.jsp?ID=12663), compare where stroke 3 starts relative to the two bars. For [八](https://dict.variants.moe.edu.tw/dictView.jsp?educode=A00285) and [入](https://dict.variants.moe.edu.tw/dictView.jsp?educode=A00281), check whether the first stroke meets the second. The app offers those cues only for a matching model with a complete, ordered drawing.

## Rebuild the book face

Regenerate the subset after changing the character inventory. Use the preparation environment above. Save the pinned [Noto Serif CJK SC Regular master](https://github.com/notofonts/noto-cjk/blob/f8d157532fbfaeda587e826d4cd5b21a49186f7c/Serif/OTF/SimplifiedChinese/NotoSerifCJKsc-Regular.otf) as `Song.otf` and the [Serif license](https://github.com/notofonts/noto-cjk/blob/f8d157532fbfaeda587e826d4cd5b21a49186f7c/Serif/LICENSE) as `OFL.txt` under `$SOURCES`. The script checks both input digests, renames the face, and verifies coverage against the packed dictionary.

```sh
python Tools/print.py "$SOURCES"
bash Scripts/preflight.sh
```

## Optional assisted drafting

The initial set used headless Devin with Astra and DeepSeek for drafts and language checks. Use an independent model to judge the drafts for spoken meaning, picture fit and context before publishing. No model is a source of historical evidence. Keep your own normal Devin login, permissions and budget. The tools print a request unless an explicit execution directory is supplied.

```sh
python3 Tools/draft.py menu
python3 Tools/senses.py 0
python3 Tools/character_drafts.py --missing 0
```

The middle command prepares a check of contextual glyph meanings. Each group covers up to 96 expressions. The last command takes zero-based groups of up to 36 new characters. Run it only when you have added characters. For a bounded pass, set `DRAFTS` to a fresh, trusted directory outside the checkout with mode 700. Never include notebook data, credentials or private examples. Use the chapter IDs from your change. The `--missing` flag skips every expression already in `Readings/words.tsv`. With the published chapters below this makes zero requests. Add new words to a scene first, then preview that selection with `python3 Tools/draft.py --missing menu`.

```sh
export HANZI_DEVIN_RESERVE=90
python3 Tools/draft.py --missing --execute "$DRAFTS" menu metro
python3 Tools/draft.py --missing --execute "$DRAFTS" --model deepseek-v4-1-flash-1214-low shops
```

Each command takes up to six groups. The default model is `gpt-6-3-astra-low`. Before each request the tool checks the visible Devin Max remaining percentage and stops if it is missing or at or below the reserve. The default reserve is 90%. The displayed number can be delayed or rounded. The tool checks between requests. A single request can consume more than the remaining margin. Each attempt leaves a receipt with model, time, prompt hash and starting percentage. Existing receipts prevent accidental reruns in that directory. Timeouts, malformed rows or a CLI trust prompt require review. There is no scheduled job, automatic retry or automatic publication. Move only reviewed rows into the source tables.

## Picture hints

Use the map preparation environment to propose hints offline. After downloading the pinned tokenizer and model, run the following from the checkout.

```sh
python Tools/suggest.py "$SOURCES" --limit 120
```

The command ranks unseen terms against existing illustrations with centered Chinese embeddings. It prints up to three different neighboring pictures and their glosses. It cannot write to the source tables. Use a model as judge for each proposed match. Compare the pronunciation, local meaning, negation, quantity and direction to the picture and to its closest alternative. A reviewer can accept, redraw or leave the word blank. The first pass paired 奶奶 (paternal grandmother) with 奶 (milk) and 下午好 (good afternoon) with 上午好 (good morning). Both had high similarity. Both needed different illustrations.

Check all three possible answers in each stamp as a set. A run also suggested an elevator for 电扶梯. In this scene it’s an escalator. 扶梯 and 电扶梯 share moving steps, 电梯 has a lift and 楼梯 has steps alone. Keep the model’s candidate out of the library until both readings and pictures agree. The test suite rejects identical images within a stamp and checks contrasts such as the four arrival and departure signs.

Use one to three space-separated emoji or system symbol names prefixed with `@`. Describe what a listener would perceive in the picture. Keep the pinyin and any explanation of the word for the reveal. Specify a complete entry or use a one-based position, as in `我还没还书#4`. That position gets a return arrow while the earlier 还 gets an hourglass. Without an explicit local choice, the reader can offer a labeled hint for the whole expression. It never guesses a character meaning from its standalone drawing. The simulator checks the SF Symbols. A missing symbol on a device suppresses the entire hint, since dropping a slash or minus could reverse its meaning.

## Printed signs and listening

The six signs under `Docs/Practice` also ship in the app. `Signs.json` lists tap regions in reading order. Each uses the 1080 × 1350 original image, with x and y measured from the upper left. A line is a single reading with an optional price. Keep each label in the transcript and check every rectangle when regenerating the images. The optional `spoken` label includes the printed text and context such as an arrow, a sender or a gate change. VoiceOver reads the context. The Mandarin prompt uses the expression alone. Preflight checks for overlap, clipped regions, missing characters and transcription order. The simulator looks for the actual artwork in its screenshots. TestFlight export checks the manifest and all six pictures.

Find by ear takes words of at least two characters from a sign. It leaves out repeated labels with conflicting prices. Matching pinyin after removing tone marks and spaces takes both spellings out of the listening choices. When the readings match even with the tones, the sign offers the pair to hear together. Try 闸机 and 炸鸡. The question points to 门 and 火. The package test tries each pair of matching readings in both orders. A shared picture is hidden for that question. A retry on 还没吃 and 还书 draws attention to the different sounds of 还. Choosing a line or revealing the answer replaces any earlier speech. A due word gets priority, then an unseen one. The exercise has no write access to the notebook. You can open any answer as a normal entry.

## Ink stamps

Give each stamp a stable lowercase identifier, a unique character for its seal and three distinct expressions. Give each expression a short scene that only one of those choices can answer. A stamp can connect a sound, a shape, an ambiguity or a cultural association. Keep anecdotes separate from source-backed form history. All three expressions can be read in any order. An existing reading counts. Readers can peek at the story or play before finishing any of the readings.

The notebook saves the first successful match for each term as `spot`. It also counts as reading the word because the answer opens. A shuffled set of three scenes starts with due items, then unrecognized words. A hint and an incorrect guess leave no notebook record. Only a deliberate rating changes a review date. Keeping the seal and three term keys stable across updates preserves the stamp without additional storage.

## Semantic grid

`Tools/map.py` computes Chinese phrase embeddings with the [quantized ONNX export](https://huggingface.co/Xenova/bge-small-zh-v1.5) of [BGE small Chinese v1.5](https://huggingface.co/BAAI/bge-small-zh-v1.5). It centers and normalizes the vectors. A scene centroid helps disambiguate short terms such as 换乘. Scene membership and shared characters add small additional weights. A seeded t-SNE projection is placed on a rectangular grid with [Kyle McDonald’s ShuffleSnap](https://arxiv.org/abs/2612.06808). Each 3 × 5 neighborhood reserves the middle cell for the current expression. The other fourteen are chosen for meaning and projected locally. A minimum spanning tree on the nearest candidates keeps a path in both directions between every pair of expressions. This gives even a rare phrase a way to appear in someone else’s grid.

When the closest 42 candidates allow, the grid also keeps the scene heading or a close example from the walk, a term in that scene with different characters, and a link to a different scene. Try going from 换乘 to 地铁 or 接机 to 接电话. The map builder compares adjacent semantic similarity to a seeded shuffle. Preflight checks that you can reach the full set going both forward and backward from a single starting word. Exact placement can vary across linear algebra runtimes.

Only the cell keys ship. There is no embedding model, vector service or query history on the phone. Nearby terms are suggestions. A student can move from rice to a bowl size or a noodle order, even if the terms are grammatically different.

### Atlas landmarks

The fitted chart and the full map share the same cells. `Core/AtlasLandmarks.swift` locates 24 familiar expressions by their written form. Each uses the existing picture for the whole expression. Two trees belong together in 双木林, and the pill and storefront stay together in 药店. Use the neutral system ticket for travel. The yellow concert ticket belongs with 门票. A train beside a ticket marks 车票. Check the chart in both appearances. The music note uses the system tint so that it stays visible on dark paper. Check these with a model when changing a clue. If two stops become too close in a new layout, only the first eligible one gets a button. Recheck the chart when publishing a new grid.

For a long label, write two or three groups in `atlas-lines.txt`, separated by spaces. Each group can contain up to four characters. Keep a unit like 听得懂 together. The tile can show 我听得懂 / 但是 / 看不懂 and the footer can fit 但是看不懂 on one line. The grouped text must match the underlying expression exactly. Lookup, speech and the notebook use the original uninterrupted text. Older editions without this field use automatic wrapping.

At the normal map scale the reader adds local markers. It prefers short labels, keeps space between pictures and avoids repeating an identical clue nearby. The selection depends on the edition. Opening a word, changing notebooks and panning leave these positions alone. Zooming in can show additional pictures. The larger map and the chart use only local data. Notebook history colors the dots without creating new reading events.

My words projects the notebook's saved and opened expressions onto the same coordinates. Saved expressions have priority. Within a group the latest opening wins, with a stable text ordering for ties. Only the pins need clearance. Every opened expression contributes a green dot even where several expressions share the space under a pin. A personal pin may show just the Chinese text. Never infer a picture from a neighboring expression or from a single character in the word.

## Offline edition protocol

`Library/current.json` contains a schema, a monotonically increasing edition and SHA-256 plus byte length for four public JSON resources. `reader` contains the entries, places and optional pictures and stamps, `dictionary` maps parts to strokes, `ink` holds vector paths, and `atlas` holds grid keys. The file layout is deliberately independent of iOS. Keep other applications’ manifests and schema numbers separate.

On request, the reader fetches the manifest over HTTPS from the public main branch. It reuses local blobs with matching hashes, checks individual sizes and hashes, validates cross-references and paths, and rejects an edition missing an installed term. Only then does an atomic manifest write switch the cache to the new files. Mixed CDN revisions fail safely. A damaged cache falls back to the bundle. GitHub and repository review are the trust boundary. The hashes provide integrity against inconsistent downloads. They do not constitute an independent publisher signature.

The notebook lives outside the edition. Replaying its small line-delimited JSON events reconstructs practice and bookmarks. Unknown action names survive a backup round trip. Opening a term is recorded separately from grading it. Only an explicit rating calls [SwiftFSRS 6.0.0](https://github.com/open-spaced-repetition/swift-fsrs/tree/74cb02977ba94dd505aa2a13149238b5f5d48a1b), with the FSRS-6 weights, a 90% retention target, learning steps of 1 and 10 minutes and a 10-minute relearning step. There is no personalized weight training in this release.

## Sources and rights

- The application code, original English explanations, editorial files and artwork use [FSL-1.1-ALv2](../LICENSE). The mark is drawn by `node Design/mark.mjs` using parameterized Euler spirals and six pressure profiles. Regenerating the raster assets requires `rsvg-convert`.
- [Make Me a Hanzi at the pinned revision](https://github.com/skishore/makemeahanzi/tree/bddc96d41bef78427ed0e034e9f7e31d71fd1b92) supplies the data subset. Its dictionary derives from Unihan and CJKlib. The selected and rearranged dictionary remains under LGPL-3.0-or-later. The stroke outlines and pen paths derived from Arphic PL KaitiM GB and UKai remain under the Arphic Public License. This repository provides the modified output and the preparation tools. See [upstream notices](../Library/Notices/MakeMeAHanzi.txt), [LGPL](../Library/Notices/LGPL.txt), [GPL](../Library/Notices/GPL.txt) and [Arphic terms](../Library/Notices/ARPHICPL.TXT).
- [OpenCC 1.4.2](https://github.com/BYVoid/OpenCC) supplied candidate spellings for editorial review. See its [authors](../Library/Notices/OpenCC-authors.txt) and [Apache 2.0 license](../Library/Notices/OpenCC-license.txt).
- Hanzi Book is a renamed subset of Noto Serif CJK SC Regular 2.003 under the [SIL Open Font License](../Library/Notices/HanziBook.txt). The sign face uses the system font. Brush forms use the stroke outlines above.
- SwiftFSRS is included under its [own license](../Library/Notices/FSRS.txt). All applicable notices are bundled and viewable in Notebook → Settings.
