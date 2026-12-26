#!/usr/bin/env python3
"""Build Digimon Alysion's card data from the tabletop card data.

The app keeps Alysion as a second instance with its own database, synced
from `<base>/alysion/` (see lib/core/game_mode.dart). This writes that
folder, in the same shapes as the tabletop data (see build_static.py):

* The tabletop releases listed in alysion.json are copied as they are.
* Alysion's own decks (BD, SD and ED numbers) are found on digimoncard.io
  by number, BD01, BD02, ... until one comes back empty, and each becomes a
  release of its own.
* Alysion has no BT boosters: each BD booster holds the cards of the BT with
  its number as well as its own, so BD-01 is BT1's cards plus the BD01
  cards. Those BT cards are taken from the tabletop releases alysion.json
  lists under `boosterSources`. A card the tabletop data also has (the Alysion cards
  printed in ST-25 and ST-26) is taken from there, with its rulings and
  block icon; the rest are converted from digimoncard.io's rows the way the
  app converts preview sets.
* Promo cards P-001 to P-040 (the range alysion.json gives) go into one
  promotion release, every printing of them wherever the tabletop game
  printed it, under the tabletop promotion release's name and artwork.
* Every card loses the tabletop restrictions, and the limits in alysion.json
  are applied instead.
* digimoncard.io answers a card it has no art for yet with one stand-in
  image, the card back. A converted card whose image is that stand-in is
  published with an empty `image`, which the app draws as a missing image;
  the next build picks the art up once it is there.

Run it after build_static.py, on the folder that wrote:

    python3 -I build_alysion.py --tabletop site --out site \\
        --base https://braispastoriza.github.io/digicard-data

Standard library only.
"""

import argparse
import copy
import datetime
import glob
import hashlib
import json
import os
import re
import shutil
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

LANGUAGE = "en"
SECONDARY = "https://digimoncard.io/api-public/search"
SECONDARY_IMAGES = "https://images.digimoncard.io/images/cards"
# Their limit is 15 requests per 10 seconds; see lib/data/api/digimoncard_io_api.dart.
SECONDARY_INTERVAL = 0.8
MAX_DECKS_PER_SERIES = 30


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


class Secondary:
    def __init__(self, user_agent):
        self.user_agent = user_agent
        self.last = 0.0

    def numbered(self, prefix):
        """Rows whose number starts with [prefix], e.g. `BD01`."""
        wait = SECONDARY_INTERVAL - (time.monotonic() - self.last)
        if wait > 0:
            time.sleep(wait)
        self.last = time.monotonic()
        query = urllib.parse.urlencode({"card": prefix, "series": "Digimon Card Game"})
        request = urllib.request.Request(
            f"{SECONDARY}?{query}", headers={"User-Agent": self.user_agent}
        )
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                rows = json.load(response)
        except urllib.error.HTTPError as error:
            if error.code == 429:
                raise SystemExit("digimoncard.io is rate limiting; try again later")
            # An unknown number answers 400 with an error object.
            return []
        if not isinstance(rows, list):
            return []
        return [r for r in rows if str(r.get("id", "")).startswith(prefix + "-")]


def text(value):
    if value is None:
        return None
    value = str(value).replace("\r\n", "\n").strip()
    return value or None


def as_int(value):
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


CATEGORIES = {"digi-egg": "digi-egg", "tamer": "tamer", "option": "option"}


def convert(row, notes):
    """One digimoncard.io row as a card document in the API's shape."""
    number = text(row["id"])
    category = CATEGORIES.get((text(row.get("type")) or "").lower(), "digimon")
    source = text(row.get("source_effect"))
    if source and source.startswith("|"):
        source = None
    is_security = bool(source and source.startswith("[Security]"))
    effect = "\n".join(
        t for t in (text(row.get(k)) for k in ("xros_req", "alt_effect", "main_effect")) if t
    ) or None
    colors = [c.lower() for c in (text(row.get("color")), text(row.get("color2"))) if c]
    traits = [t for t in (text(row.get(f"digi_type{s}")) for s in ("", "2", "3", "4", "5")) if t]
    cost = as_int(row.get("play_cost"))
    requirement = {
        "level": as_int(row.get("evolution_level")),
        "category": "digimon",
        "color": [c.lower() for c in [text(row.get("evolution_color"))] if c],
        "cost": as_int(row.get("evolution_cost")),
    }
    attributes = {
        "language": LANGUAGE,
        "number": number,
        "parallel-id": 0,
        "name": text(row.get("name")) or number,
        "category": category,
        "color": colors,
        "level": as_int(row.get("level")),
        "dp": as_int(row.get("dp")),
        "form": text(row.get("form")) or text(row.get("stage")),
        "attribute": text(row.get("attribute")),
        "type": "/".join(traits) or None,
        "effect": effect,
        "inherited-effect": None if is_security else source,
        "security-effect": source if is_security else None,
        "notes": notes,
        "image": f"{SECONDARY_IMAGES}/{number}.jpg",
        "limitations": [],
        "faqs": [],
    }
    rarity = text(row.get("rarity"))
    if rarity and rarity.lower() != "unknown":
        attributes["rarity"] = rarity
    attributes["use-cost" if category == "option" else "play-cost"] = cost
    if any(v not in (None, []) for k, v in requirement.items() if k != "category"):
        attributes["digivolution-requirements"] = [requirement]
    return {
        "data": {
            "type": "card",
            "id": f"/cards/{LANGUAGE}/{number}",
            "attributes": {k: v for k, v in attributes.items() if v is not None},
        }
    }


def drop_stand_in_images(documents, user_agent):
    """Empties the image of converted cards that only have the stand-in.

    The stand-in is recognised by being the same file for several cards: no
    two real cards share their art byte for byte."""
    by_hash = {}
    for document in documents:
        attributes = document["data"]["attributes"]
        url = attributes.get("image", "")
        if not url.startswith(SECONDARY_IMAGES):
            continue
        request = urllib.request.Request(url, headers={"User-Agent": user_agent})
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                digest = hashlib.sha1(response.read()).hexdigest()
        except urllib.error.URLError:
            digest = "unreachable"
        by_hash.setdefault(digest, []).append(attributes)
    dropped = []
    for digest, group in by_hash.items():
        if digest == "unreachable" or len(group) >= 3:
            for attributes in group:
                attributes["image"] = ""
                dropped.append(attributes["number"])
    return sorted(dropped)


def release_ref(release_id):
    return {"type": "release", "id": f"/releases/{LANGUAGE}/{release_id}"}


def card_ref(card_id):
    return {"type": "card", "id": card_id}


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--tabletop", required=True, help="folder build_static.py wrote")
    parser.add_argument("--out", required=True, help="site folder; writes <out>/alysion")
    parser.add_argument("--base", required=True, help="URL the site is published at")
    parser.add_argument("--config", default=os.path.join(here, "alysion.json"))
    parser.add_argument("--user-agent", default="DigiCardApp-data-build")
    args = parser.parse_args()

    config = load(args.config)
    base = args.base.rstrip("/")
    secondary = Secondary(args.user_agent)
    limits_date = config["limitsDate"]

    # Tabletop data.
    dump = load(glob.glob(os.path.join(args.tabletop, "bulk-data", f"{LANGUAGE}-*.json"))[0])
    tabletop_cards = {card["data"]["id"]: card for card in dump}
    base_printing = {
        c["data"]["attributes"]["number"]: c
        for c in dump
        if c["data"]["attributes"].get("parallel-id") == 0
    }
    language_doc = load(os.path.join(args.tabletop, "releases", f"{LANGUAGE}.json"))

    releases = {}
    for release_id in config["releases"]:
        path = os.path.join(args.tabletop, "releases", LANGUAGE, f"{release_id}.json")
        if not os.path.isfile(path):
            raise SystemExit(f"tabletop release {release_id} not found")
        releases[release_id] = load(path)

    # The BT cards each BD booster carries, by BT number: BT1-001 goes to
    # BD-01. Every printing the source releases list is kept, alternate arts
    # included, as in the tabletop game's own releases.
    booster_prefix = config["boosterPrefix"]
    bt_cards = {}
    for release_id in config["boosterSources"]:
        path = os.path.join(args.tabletop, "releases", LANGUAGE, f"{release_id}.json")
        if not os.path.isfile(path):
            raise SystemExit(f"tabletop release {release_id} not found")
        for ref in load(path)["data"].get("relationships", {}).get("cards", {}).get("data", []):
            card = tabletop_cards.get(ref["id"])
            if card is None:
                continue
            number = card["data"]["attributes"]["number"]
            head = number.split("-")[0]
            if head.startswith("BT") and head[2:].isdigit():
                bt_cards.setdefault(int(head[2:]), {})[ref["id"]] = card
            elif re.fullmatch(r"bt-\d+", release_id):
                # A promo packed into the booster (P-028 in BT-4) goes with it.
                bt_cards.setdefault(int(release_id[3:]), {})[ref["id"]] = card

    # Alysion's own decks.
    deck_cards = {}  # release id -> card documents
    for prefix, label in config["decks"].items():
        for n in range(1, MAX_DECKS_PER_SERIES + 1):
            code = f"{prefix}{n:02d}"
            rows = secondary.numbered(code)
            if not rows:
                break
            release_id = f"{prefix.lower()}-{n:02d}"
            product = f"{prefix}-{n:02d}"
            if product in config.get("skip", []):
                print(f"{release_id}: skipped")
                continue
            name = config.get("deckNames", {}).get(product) or label.upper()
            title = f"{name} [{product}]"
            documents = []
            for row in sorted({r["id"]: r for r in rows}.values(), key=lambda r: r["id"]):
                known = base_printing.get(text(row["id"]))
                documents.append(copy.deepcopy(known) if known else convert(row, title))
            carried = []
            if prefix == booster_prefix:
                carried = [copy.deepcopy(c) for c in bt_cards.get(n, {}).values()]
                documents = carried + documents
            deck_cards[release_id] = documents
            releases[release_id] = {
                "data": {
                    "type": "release",
                    "id": f"/releases/{LANGUAGE}/{release_id}",
                    "attributes": {"name": title, "genre": label},
                    "relationships": {
                        "cards": {"data": [card_ref(d["data"]["id"]) for d in documents]}
                    },
                }
            }
            print(f"{release_id}: {len(documents)} printings: {len(rows)} {code} cards "
                  f"({sum(1 for r in rows if text(r['id']) in base_printing)} from the tabletop data)"
                  + (f" + {len(carried)} BT{n} printings" if carried else ""))

    # Promos: every printing of the numbers in range, wherever printed.
    promos = config.get("promos")
    promo_ids = []
    if promos:
        first, last = promos["first"], promos["last"]
        promo_ids = [
            card_id for card_id, card in tabletop_cards.items()
            if re.fullmatch(r"P-(\d+)", card["data"]["attributes"]["number"])
            and first <= int(card["data"]["attributes"]["number"][2:]) <= last
        ]
        source = load(os.path.join(args.tabletop, "releases", LANGUAGE, f"{promos['release']}.json"))
        source["data"]["relationships"] = {"cards": {"data": [card_ref(i) for i in promo_ids]}}
        releases[promos["release"]] = source
        print(f"{promos['release']}: {len(promo_ids)} printings of P-{first:03d} to P-{last:03d}")

    # Cards: whatever the releases list, from the tabletop data or the decks.
    cards = {}
    for documents in deck_cards.values():
        for document in documents:
            cards.setdefault(document["data"]["id"], document)
    for release_id in config["releases"] + ([promos["release"]] if promos else []):
        for ref in releases[release_id]["data"].get("relationships", {}).get("cards", {}).get("data", []):
            if ref["id"] in tabletop_cards:
                cards.setdefault(ref["id"], copy.deepcopy(tabletop_cards[ref["id"]]))
    members = {}
    for release_id, release in releases.items():
        refs = release["data"].get("relationships", {}).get("cards", {}).get("data", [])
        release["data"].setdefault("relationships", {})["cards"] = {
            "data": [ref for ref in refs if ref["id"] in cards]
        }
        for ref in release["data"]["relationships"]["cards"]["data"]:
            members.setdefault(ref["id"], []).append(release_id)

    no_art = drop_stand_in_images(cards.values(), args.user_agent)

    limits = config.get("limits", {})
    for card_id, card in cards.items():
        data = card["data"]
        attributes = data["attributes"]
        # Only this game's releases, so no card links to a set it does not have.
        data["relationships"] = {
            "releases": {"data": [release_ref(r) for r in members.get(card_id, [])]}
        }
        allowance = limits.get(attributes["number"])
        attributes["limitations"] = (
            [{"date": limits_date, "type": "restrict", "allowance": allowance,
              "note": "Digimon Alysion"}]
            if allowance is not None
            else []
        )

    # Order: Alysion's decks first, then the tabletop releases in their order.
    tabletop_order = [ref["id"].split("/")[-1]
                      for ref in language_doc["data"]["relationships"]["releases"]["data"]]
    order = list(deck_cards) + [r for r in tabletop_order if r in config["releases"]]
    if promos:
        order.append(promos["release"])

    out = os.path.join(args.out, "alysion")
    if os.path.exists(out):
        shutil.rmtree(out)
    now = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)
    dump_name = f"{LANGUAGE}-{now:%Y-%m-%d-%H%M%S}.json"
    dump_path = os.path.join(out, "bulk-data", dump_name)
    os.makedirs(os.path.dirname(dump_path))
    with open(dump_path, "w", encoding="utf-8") as f:
        f.write("[\n")
        f.write(",\n".join(json.dumps(c, ensure_ascii=False) for c in cards.values()))
        f.write("\n]\n")

    def write(path, document):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            json.dump(document, f, ensure_ascii=False, separators=(",", ":"))

    write(os.path.join(out, "bulk-data.json"), {
        "data": [{
            "type": "bulk-data",
            "id": hashlib.sha1(f"alysion/{dump_name}".encode()).hexdigest(),
            "attributes": {
                "name": "Alysion English Cards",
                "size": os.path.getsize(dump_path),
                "content-type": "application/vnd.api+json",
                "updated-at": now.isoformat().replace("+00:00", "Z"),
            },
            "links": {"download": f"{base}/alysion/bulk-data/{dump_name}"},
        }],
        "links": {"self": f"{base}/alysion/bulk-data.json"},
    })
    alysion_language = copy.deepcopy(language_doc)
    alysion_language["data"]["relationships"]["releases"]["data"] = [release_ref(r) for r in order]
    write(os.path.join(out, "releases", f"{LANGUAGE}.json"), alysion_language)
    for release_id in order:
        write(os.path.join(out, "releases", LANGUAGE, f"{release_id}.json"), releases[release_id])

    converted = sum(1 for c in cards.values()
                    if c["data"]["attributes"].get("image", "").startswith(SECONDARY_IMAGES))
    print(f"releases: {len(order)} ({len(deck_cards)} Alysion decks)")
    print(f"cards: {len(cards)} ({converted} converted from digimoncard.io)")
    print(f"limited: {', '.join(f'{k} x{v}' for k, v in limits.items())}")
    if no_art:
        print(f"no art on digimoncard.io yet ({len(no_art)}): {', '.join(no_art)}")
    print(f"dump: alysion/bulk-data/{dump_name} ({os.path.getsize(dump_path) / 1e6:.1f} MB)")


if __name__ == "__main__":
    sys.exit(main())
