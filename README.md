# DigiCard App

A Digimon Card Game card library and deck builder, built with Flutter for
Android and iOS.

Fan-made and not affiliated with Bandai, Toei Animation or Akiyoshi Hongo.
See [Attribution](#attribution).

## Installing

Download the APK from the [latest
release](https://github.com/BraisPastoriza/digi_card_app/releases/latest) and
open it on your phone. Android will ask you to allow installing from your
browser or file manager, since this is not coming from the Play Store.

Check the SHA-256 printed in the release notes against the file you downloaded
if you want to be sure it is the build that was published.

The first launch downloads the card database, about 27 MB over roughly two
minutes. After that the app works offline.

From 1.4.0 on, the app checks this repository for a newer release once a day
and offers it in the library: it downloads the APK built for your phone,
checks it against the digest GitHub recorded, and hands it to Android's
installer, which still asks you to confirm.

From 1.5.0 on, the cards come from this project's own copy of the card data,
with the sets released since July 2026 in full rather than as previews, and
the app holds **Digimon Alysion** as a second game beside the tabletop one.

## What it does

**Library** — every English card, browsable by expansion (BT, EX, ST, AD, LM,
promos and other products) and searchable by name, effect text, trait, colour,
card type, level, play/use cost, digivolution cost, DP, rarity, attribute,
form, keyword and expansion. Colours, traits and keywords can be asked for
either way round — any of the ones picked, or all of them at once, which is
how you find the card that is both Dragon and Vaccine. Card pages show the
full rules text, digivolution requirements, alternate arts, official rulings,
errata and restriction status, and a card the list limits or bans carries a
badge wherever its picture appears. A card can be put on a staple list or in a
deck from its own page, and looked up on Cardmarket. Swiping sideways on a
card's page moves to the previous or next card of the expansion it was opened
from. A set's cards can be narrowed with the same filters as
a search, and the whole restriction list — banned cards, limited cards and
banned pairs, each with the date it took effect — has a page of its own.

**Deck builder** — decks of 50 main-deck cards plus up to 5 Digi-Eggs, checked
against the official rules and the current restriction list as you build,
including the pairs of cards the list forbids sharing a deck.
Every deck holds named **revisions**: one is active and takes your edits, and
you can branch a new one from it to try a change without losing the list that
was working. A finished deck can be dealt as a **test hand** — five cards and
five security off a shuffled main deck, redealt as often as you like — which
is the only way to see how often the list actually opens the way it is meant
to. The stats tab works the same question out exactly: the chance of holding
each card, or each group, in the opening hand and on every turn after it.

Decks can be filed in **folders**, each with a picture of its own: the card you
pick from its decks, or the one its latest deck shows. Deleting a folder keeps
the decks that were in it.

A deck goes from one phone to another as a **QR code**, scanned with the
camera or read from a saved image, and every deck and staple list can be
**backed up** to a file and restored. When a card sync brings a new
restriction list, the decks it reaches say so, card by card.

**Digimon Alysion** sits beside the tabletop game as a second instance of
the app, switched from the game name under the Library and Decks titles: its
own boosters (BD-01 to BD-05, each with the cards of the BT of its number),
starter decks, promos and restrictions, and its own decks and staple lists.

The interface is in English, Spanish and Galician, following the device unless
you pick one under Library → translate. Card names and card text stay in English, which
is the language the cards are printed in.

Everything runs offline. The card database is downloaded once and stored
locally; card images are cached as you view them.

## Card data

Card data comes from this project's own copy of the
[Heroicc API](https://heroi.cc/docs/api)'s data, published as static files
at `https://braispastoriza.github.io/digicard-data` from the
[digicard-data](https://github.com/BraisPastoriza/digicard-data) repository.
Heroicc's own dump stopped updating in July 2026, so every set released since
reached the app only as a preview. The copy is built from the same open-source
database the Heroicc API is built from
([niamu/digimon-card-game](https://github.com/niamu/digimon-card-game)), with
the newer sets added, and keeps the API's shapes: `bulk-data.json` for
`/bulk-data`, `releases/en.json` for `/releases/en` and
`releases/en/<id>.json` for each release. See
[Publishing the card data](#publishing-the-card-data).

Both sources are run as a courtesy, so every request the app makes identifies
itself: `DigiCardApp/<version> (+<repository URL>)`, defined once in
`AppInfo`. An operator looking at their access log can tell which client the
traffic is, what version of it, and read the code that produced it. The
secondary source publishes a rate limit, and the client backs off and retries
when it is told to rather than treating a 429 as an empty set.

The app syncs by downloading the English bulk dump (~27 MB, ~8,300 printings
covering ~4,600 distinct cards) in one request and writing it to a local
SQLite database, rather than fetching cards individually — the per-card and
per-release endpoints return only identifiers, so building the library card by
card would take thousands of requests.

Sets that are revealed but not yet in the card data come from a second source, the
[digimoncard.io public API](https://digimoncard.io/api-documentation), one
request per set. Those sets are marked PREVIEW throughout the app: their data
is community-maintained, still changing, and carries no rulings or alternate
arts. They are found rather than listed: each refresh asks for the set after
the newest BT, EX, LM and ST the app knows, which comes back empty until the
first card is revealed (`previewReleases` remains for the few the discovery
cannot find or name). Promos are not revealed as a pack, so the refresh asks
for promo numbers past the newest one the card data has, ten at a time, and keeps
them in a Preview Promos release. Each preview retires itself the day the
card data starts publishing it — the sync skips any preview whose id the
primary source already serves, and counts promos on from its newest — so no
code has to be deleted.

Preview sets are re-read between full syncs. A full sync is skipped whenever
the bulk dump is unchanged, and a new one is published only when a set lands,
so without this a set revealed card by card stayed frozen at whatever
had been spoiled on the day of the first sync. Opening the library or a
preview set checks them if they have not been checked in six hours, and
pulling down inside a preview set checks that one on demand. The refresh
replaces only that set's own cards: reprints it lists that the primary source
owns are re-linked, never overwritten or deleted. See `refreshPreviews`.

Two things the API does not provide are derived at sync time:

- **Keywords** (`Blocker`, `Rush`, `Piercing`, …) are parsed out of the effect
  text, where they appear wrapped in angle brackets. See `KeywordParser`.
- **Alternative digivolution conditions** — the `[Digivolve]`,
  `[DNA Digivolve]` and `[Burst Digivolve]` lines a card prints in its effect
  box, which around 2,200 cards have on top of the single condition the API
  models as data. See `DigivolveParser`. These are derived when a card is read
  from the database rather than when it is written, so a change to the parser
  reaches the user on the next app update instead of costing them a 25 MB
  re-download.
- **Expansion grouping** (BT / EX / ST / AD / LM) comes from the release slug,
  because the API's own `genre` field files BT, EX and AD together as
  "Booster Pack".

Card images are © Akiyoshi Hongo, Toei Animation and Bandai, and are shown
unmodified as the API's terms require: never cropped, and never covered by a
watermark or a copy count — which is why the deck-image export puts its badge
in the top corner, away from the copyright line printed along the bottom edge
of every card.

## Running it

```bash
flutter pub get
dart run build_runner build --force-jit   # generates the drift database code
flutter run
```

`--force-jit` is required: a package in the dependency graph ships build
hooks, which the default AOT path for the build script cannot compile.

### Building a release

Release builds are signed with a key that is not in this repository. Create one
once:

```bash
keytool -genkey -v -keystore ~/digicard-upload.jks -keyalg RSA         -keysize 2048 -validity 10000 -alias upload
```

Then write `android/key.properties`, which `.gitignore` keeps out of the repo:

```properties
storePassword=<the password you chose>
keyPassword=<the same one, unless you set a separate key password>
keyAlias=upload
storeFile=/absolute/path/to/digicard-upload.jks
```

```bash
flutter build apk --release                 # one APK, every ABI
flutter build apk --release --split-per-abi # three smaller ones
flutter build appbundle --release           # for the Play Store
```

Keep the keystore and its passwords backed up somewhere you will not lose them.
Android identifies an app by its signing key: lose it and no existing install
can ever be updated again. Without `key.properties` the build still works, but
falls back to the shared debug key — fine for `flutter run`, never for
something you hand to someone.

### Tests

```bash
flutter test
```

The suite covers keyword parsing, card-number sort keys, deck legality and the
restriction list — the logic that would silently produce wrong results rather
than crash.

### Inspecting the card data

`tool/inspect_bulk.dart` parses a downloaded bulk dump and prints a summary
(keyword and trait tallies, sort ordering, cards missing a release link).
Useful when the API changes shape:

```bash
curl https://braispastoriza.github.io/digicard-data/bulk-data.json
curl -o en.json <the download link from that response>
dart run tool/inspect_bulk.dart en.json
```

### Two games: the tabletop game and Digimon Alysion

The app holds two games side by side, switched from the game name under the
Library and Decks titles. Each is its own instance: its own SQLite file
(`digicard`, `digicard_alysion`), so its own expansions, cards, restrictions,
decks and staple lists, and its own card data under the same base URL
(`alysion/` for Alysion). Switching closes one database and opens the other;
everything that reads cards or decks hangs off that one provider and is
rebuilt with it, so a deck can never meet the other game's cards. See
`GameMode`.

Alysion's data is built from the tabletop data by
`tool/card_data/build_alysion.py`, configured by `tool/card_data/alysion.json`:
Alysion has no BT boosters: each BD booster holds the cards of the BT with
its number as well as its own, and carries its name, so BD-01 NEW EVOLUTION
is BT1's cards plus the BD01 cards. Its SD decks sit with ST-1 to ST-8 among
the starter decks, and promos P-001 to P-040 make up its promotion cards. Alysion's own products are found on digimoncard.io by
number; the config names them and lists the ones left out of the app, and
only the limits it lists apply. It has no preview sets.

### Publishing the card data

`tool/card_data/build_static.py` turns a local build of the Heroicc API into
the static files the app reads. The steps, from a clone of
[niamu/digimon-card-game](https://github.com/niamu/digimon-card-game) with the
new sets added:

1. Ingest the cards (`db`: `dcg.db.core/process-cards`, then
   `dcg.db.db/export!`) and copy `cards.transit.json` into `api/resources`.
2. Export the bulk files and serve the API with
   `IMAGES_ORIGIN=https://images.heroi.cc` (`clojure -X:bulk-data-export!`,
   then `clojure -X:serve`).
3. Build the site:

   ```bash
   python3 -I tool/card_data/build_static.py      --images <clone>/db/resources/images      --base https://braispastoriza.github.io/digicard-data --out site
   ```

4. Add Alysion's data to the same folder:

   ```bash
   python3 -I tool/card_data/build_alysion.py --tabletop site --out site      --base https://braispastoriza.github.io/digicard-data
   ```

5. Publish `site` as the single commit of the data repository's `gh-pages`
   branch.

A database built from scratch lacks printings Bandai's site no longer lists,
so the script copies every release and card the production Heroicc API has
and the local build lacks. Images production already serves keep its URLs;
the new sets' images are copied into the site. Each build names its dump by
date, which gives it a new id, and that is what offers the update in the app.
To try a build before publishing it, serve `site` locally and run the app
with `--dart-define=CARD_DATA_URL=http://localhost:8000`.

## Layout

```
lib/
  core/            theme, router, providers, card-text parsing
  domain/models/   cards, releases, decks, filters, deck rules
  data/
    api/           card data and digimoncard.io clients
    db/            drift schema, DAOs, row mappers
    sync/          bulk download, isolate parsing, database load
  features/
    library/       expansions, search, filters, card detail
    deckbuilder/   deck list, editor, revisions, stats, card picker
    sync/          first-run download screen
  shared/widgets/  card thumbnails, game text, common UI
```

State is Riverpod; storage is SQLite through drift, with an FTS5 index over
card text; navigation is go_router.

The database holds two kinds of thing, and they are treated differently. Card
data is a cache of the published card list: a schema change throws it away and
re-syncs rather than migrating column by column. Decks are the only data the
user authored, so they survive every upgrade — which works because a deck
references cards by printed number, not by row.

Adding a column to a card table therefore only needs `schemaVersion` bumped;
adding one to a deck table needs a real migration step.

## Attribution

Card images, card text and related imagery are the intellectual property of
© Akiyoshi Hongo, Toei Animation and © BANDAI. This project is not affiliated
with, endorsed by, or connected to Bandai Namco Entertainment, Toei Animation,
Heroicc or digimoncard.io.

Original content provided by Heroicc is used, and the card data built from it
is shared, under
[CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/). The
**NonCommercial** term applies to the app as it runs, not just to this
repository: no ads, no paid version, no monetisation while it uses that data.

The app carries the same notice in-app, under Library → ⓘ → Data sources &
credits.

## Licence

The source code is [MIT](LICENSE). That covers the code and nothing else — the
card data and artwork belong to the parties above and are not licensed by it.
`LICENSE` spells out the split.

## Roadmap

1.5.0 covers the library, the deck builder with revisions, deck import and
export (as text, image or QR code), the preview sets and promos, staple lists,
test hands and draw odds, the restriction list, backups, in-app updates, a
Spanish and Galician interface, the project's own card data with every set
released so far, Digimon Alysion as a second game, and Cardmarket lookups.

Planned next:

- **Fewer requests per sync** — a first run still makes one call per expansion
  on top of the bulk download.

- **Suggestions** — cards an algorithm rates as a fit for the deck being built,
  by shared traits, name families and other heuristics.
- **Accounts** — publishing and sharing decks, and tracking a physical
  collection.
