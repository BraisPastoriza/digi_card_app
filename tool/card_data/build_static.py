#!/usr/bin/env python3
"""Turn a local build of the Heroicc API into the app's static card data.

The app reads its cards from plain files in the API's own shapes (see
lib/data/api/heroi_api.dart): `bulk-data.json`, `releases/en.json` and
`releases/en/<id>.json`, plus the English dump they point to. This script
reads a local API started from the niamu/digimon-card-game database (the
`api` module's `serve`, with IMAGES_ORIGIN=https://images.heroi.cc) and
writes those files to --out, ready to publish under --base.

Two things a local build gets wrong are put right on the way:

* A database built from scratch lacks printings that Bandai's site no longer
  lists, and Heroicc's database, which is cumulative, still has them. Every
  release and card the production API has and the local build lacks is
  copied over from production, so publishing never loses a card.
* Production serves images for the cards it has. Cards it does not have yet
  get the locally built image, copied under --out/images and linked from
  --base; the rest keep production's URL.
* The documents' own `links` name the local API; they are pointed at the
  production API instead, as in Heroicc's dumps. The app does not follow
  them.

Standard library only; run it with `python3 -I`.
"""

import argparse
import datetime
import hashlib
import json
import os
import shutil
import sys
import urllib.request

PROD_IMAGES = "https://images.heroi.cc"
LANGUAGE = "en"


def fetch_json(url, user_agent):
    request = urllib.request.Request(
        url,
        headers={"User-Agent": user_agent, "Accept": "application/vnd.api+json"},
    )
    with urllib.request.urlopen(request, timeout=120) as response:
        return json.load(response)


def english_bulk_url(index):
    for entry in index["data"]:
        download = entry["links"]["download"]
        if f"/{LANGUAGE}-" in download:
            return download
    raise SystemExit("no English dump in /bulk-data")


def release_ids(language_doc):
    return [
        ref["id"].split("/")[-1]
        for ref in language_doc["data"]["relationships"]["releases"]["data"]
    ]


def card_refs(release_doc):
    return release_doc["data"].get("relationships", {}).get("cards", {}).get("data", [])


def merged_order(local_ids, prod_ids):
    """Local order, with each production-only release placed after the
    release it follows in production (or first, if it leads)."""
    order = list(local_ids)
    for index, release_id in enumerate(prod_ids):
        if release_id in order:
            continue
        previous = next(
            (prod_ids[i] for i in range(index - 1, -1, -1) if prod_ids[i] in order),
            None,
        )
        order.insert(order.index(previous) + 1 if previous else 0, release_id)
    return order


def absolute_image(url):
    return PROD_IMAGES + url if url and url.startswith("/") else url


class Images:
    """Decides, per image URL, whether production serves it or we must."""

    def __init__(self, prod_urls, local_root, out_dir, base):
        self.prod_urls = prod_urls
        self.local_root = local_root
        self.out_dir = out_dir
        self.base = base
        self.copied = 0
        self.missing = []

    def resolve(self, url):
        url = absolute_image(url)
        if not url or url in self.prod_urls or not url.startswith(PROD_IMAGES):
            return url
        path = url[len(PROD_IMAGES):]
        stem, ext = os.path.splitext(path)
        # The ingest leaves PNGs where the API names WebPs; the app decodes
        # either, so the PNG is published as it is.
        source = os.path.join(self.local_root, stem.lstrip("/") + ".png")
        if ext.lower() not in (".webp", ".png") or not os.path.isfile(source):
            self.missing.append(path)
            return url
        target = os.path.join(self.out_dir, "images", stem.lstrip("/") + ".png")
        os.makedirs(os.path.dirname(target), exist_ok=True)
        shutil.copyfile(source, target)
        self.copied += 1
        return f"{self.base}/images{stem}.png"


class Writer:
    """Writes documents with the local API's origin swapped for production's
    in their links."""

    def __init__(self, local_origin, prod_origin):
        self.local_origin = local_origin.rstrip("/")
        self.prod_origin = prod_origin.rstrip("/")

    def dumps(self, document):
        text = json.dumps(document, ensure_ascii=False, separators=(",", ":"))
        return text.replace(self.local_origin + "/", self.prod_origin + "/")

    def write(self, path, document):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(self.dumps(document))


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--api", default="http://localhost:3000")
    parser.add_argument("--prod", default="https://api.heroi.cc")
    parser.add_argument("--images", required=True, help="the ingest's images directory")
    parser.add_argument("--base", required=True, help="URL the site is published at")
    parser.add_argument("--out", required=True)
    parser.add_argument("--user-agent", default="DigiCardApp-data-build")
    args = parser.parse_args()

    base = args.base.rstrip("/")
    ua = args.user_agent
    if os.path.exists(args.out):
        shutil.rmtree(args.out)
    os.makedirs(args.out)

    # Local build.
    local_dump = fetch_json(english_bulk_url(fetch_json(f"{args.api}/bulk-data", ua)), ua)
    local_language = fetch_json(f"{args.api}/releases/{LANGUAGE}", ua)
    local_ids = release_ids(local_language)
    local_releases = {
        rid: fetch_json(f"{args.api}/releases/{LANGUAGE}/{rid}", ua) for rid in local_ids
    }

    # Production, for what a fresh build drops and for which images exist.
    prod_dump = fetch_json(english_bulk_url(fetch_json(f"{args.prod}/bulk-data", ua)), ua)
    prod_language = fetch_json(f"{args.prod}/releases/{LANGUAGE}", ua)
    prod_ids = release_ids(prod_language)
    prod_releases = {
        rid: fetch_json(f"{args.prod}/releases/{LANGUAGE}/{rid}", ua) for rid in prod_ids
    }

    prod_image_urls = {card["data"]["attributes"].get("image") for card in prod_dump}
    for release in prod_releases.values():
        attributes = release["data"].get("attributes", {})
        prod_image_urls.update({attributes.get("image"), attributes.get("thumbnail")})
    prod_image_urls.discard(None)
    images = Images(prod_image_urls, args.images, args.out, base)

    # Cards: local ones win; production-only printings are kept.
    cards = {card["data"]["id"]: card for card in local_dump}
    carried_cards = [c for c in prod_dump if c["data"]["id"] not in cards]
    for card in carried_cards:
        cards[card["data"]["id"]] = card
    for card in cards.values():
        attributes = card["data"]["attributes"]
        if "image" in attributes:
            attributes["image"] = images.resolve(attributes["image"])

    # Releases: local ones win, but keep every card production lists in them.
    releases = dict(local_releases)
    carried_releases = [rid for rid in prod_ids if rid not in releases]
    for rid in carried_releases:
        releases[rid] = prod_releases[rid]
    for rid, release in releases.items():
        if rid in prod_releases and rid in local_releases:
            refs = card_refs(release)
            known = {ref["id"] for ref in refs}
            refs.extend(r for r in card_refs(prod_releases[rid]) if r["id"] not in known)
        attributes = release["data"].get("attributes", {})
        for key in ("image", "thumbnail"):
            if attributes.get(key):
                attributes[key] = images.resolve(attributes[key])

    order = merged_order(local_ids, prod_ids)
    local_language["data"]["relationships"]["releases"]["data"] = [
        {"type": "release", "id": f"/releases/{LANGUAGE}/{rid}"} for rid in order
    ]

    writer = Writer(args.api, args.prod)
    now = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)
    dump_name = f"{LANGUAGE}-{now:%Y-%m-%d-%H%M%S}.json"
    dump_path = os.path.join(args.out, "bulk-data", dump_name)
    os.makedirs(os.path.dirname(dump_path))
    with open(dump_path, "w", encoding="utf-8") as f:
        f.write("[\n")
        f.write(",\n".join(writer.dumps(card) for card in cards.values()))
        f.write("\n]\n")

    writer.write(
        os.path.join(args.out, "bulk-data.json"),
        {
            "data": [
                {
                    "type": "bulk-data",
                    # A new file name each build, so the app sees a new dump.
                    "id": hashlib.sha1(dump_name.encode()).hexdigest(),
                    "attributes": {
                        "name": "English Cards",
                        "size": os.path.getsize(dump_path),
                        "content-type": "application/vnd.api+json",
                        "updated-at": now.isoformat().replace("+00:00", "Z"),
                    },
                    "links": {"download": f"{base}/bulk-data/{dump_name}"},
                }
            ],
            "links": {"self": f"{base}/bulk-data.json"},
        },
    )
    writer.write(os.path.join(args.out, "releases", f"{LANGUAGE}.json"), local_language)
    for rid in order:
        writer.write(os.path.join(args.out, "releases", LANGUAGE, f"{rid}.json"), releases[rid])
    open(os.path.join(args.out, ".nojekyll"), "w").close()

    print(f"cards: {len(local_dump)} local + {len(carried_cards)} from production = {len(cards)}")
    print(f"releases: {len(local_ids)} local + {len(carried_releases)} from production: "
          f"{', '.join(carried_releases) or '-'}")
    print(f"images copied: {images.copied}")
    if images.missing:
        print(f"images missing locally ({len(images.missing)}):", *images.missing[:20], sep="\n  ")
    print(f"dump: {dump_name} ({os.path.getsize(dump_path) / 1e6:.1f} MB)")


if __name__ == "__main__":
    sys.exit(main())
