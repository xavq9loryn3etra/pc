"""Popcorn's Top Rated row: well-known films and series in the order of
their IMDb rating, for the app to download as one small file.

IMDb's own Top 250 isn't offered to apps. So: TMDB's best-rated films (8,000
votes or more) and series (2,000 or more), the first 100 of each, put in the
order of their IMDb rating (from Cinemeta, as on the app's title pages); two
with the same rating stay in TMDB's order. The app leaves out what it never
shows (TMDBService.isUnsuitable) and anime where there's Ramen.

Usage: TMDB_API_KEY=… python3 top_rated.py out.json
Fails, writing nothing, unless most ratings were found.
"""

import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor

TMDB = "https://api.themoviedb.org/3"
CINEMETA = "https://v3-cinemeta.strem.io/meta"
PAGES = 5
KEEP = 60
# What the app makes a card from (TMDBService._formatMovie, isUnsuitable).
FIELDS = ("id", "title", "name", "original_title", "original_name", "adult",
          "poster_path", "backdrop_path", "genre_ids",
          "original_language", "origin_country", "release_date",
          "first_air_date", "vote_average", "vote_count")


def get(url, **query):
    if query:
        url += "?" + urllib.parse.urlencode(query)
    request = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    for attempt in range(3):
        try:
            with urllib.request.urlopen(request, timeout=20) as response:
                return json.load(response)
        except urllib.error.HTTPError as error:
            if error.code == 404:
                return {}
            if attempt == 2:
                raise
        except (urllib.error.URLError, TimeoutError, ValueError):
            if attempt == 2:
                raise
        time.sleep(2 * (attempt + 1))


def best(kind, votes, key):
    found = {}
    for page in range(1, PAGES + 1):
        for title in get(f"{TMDB}/discover/{kind}", api_key=key, page=page,
                         sort_by="vote_average.desc", include_adult="false",
                         **{"vote_count.gte": votes})["results"]:
            found.setdefault(title["id"], title)

    def imdb_rating(title):
        try:
            imdb_id = get(f"{TMDB}/{kind}/{title['id']}/external_ids",
                          api_key=key).get("imdb_id")
            if not imdb_id:
                return None
            name = "movie" if kind == "movie" else "series"
            meta = get(f"{CINEMETA}/{name}/{imdb_id}.json").get("meta") or {}
            rating = float(meta.get("imdbRating") or 0)
            return rating if 0 < rating <= 10 else None
        except (OSError, ValueError, KeyError):
            return None

    titles = list(found.values())
    with ThreadPoolExecutor(8) as pool:
        ratings = list(pool.map(imdb_rating, titles))
    rated = [(r, t) for r, t in zip(ratings, titles) if r is not None]
    print(f"{kind}: {len(rated)} of {len(titles)} have an IMDb rating")
    if len(titles) < 80 or len(rated) < 0.8 * len(titles):
        sys.exit(f"Too few {kind} ratings: the last list stays.")
    rated.sort(key=lambda entry: -entry[0])  # keeps TMDB's order for ties
    return [{**{f: t[f] for f in FIELDS if t.get(f) is not None},
             "media_type": kind, "imdb_rating": r} for r, t in rated[:KEEP]]


def main():
    key = os.environ["TMDB_API_KEY"]
    made = {"movies": best("movie", 8000, key), "series": best("tv", 2000, key)}
    with open(sys.argv[1], "w", encoding="utf-8", newline="\n") as out:
        json.dump(made, out, ensure_ascii=False, separators=(",", ":"))


main()
