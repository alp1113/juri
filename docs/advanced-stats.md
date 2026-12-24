# Why there is no passing, tackling, saves or distance data

**Decision: the app ships only statistics available for free, and ranks everything else by supporter rating instead. No commercial stats feed will be licensed.**

This is a closed question, recorded here with the evidence so it does not get reopened every time someone notices the app has no "most tackles" board.

## What was checked

All three sources were probed directly, not assumed.

**Mackolik archive — the project's existing source.** `arsiv.mackolik.com/Match/MatchData.aspx?t=dtl&id=<id>` returns:

```
seq  home  away  d(score/status)  h(home XI)  a(away XI)  e(events)  sv(squad values)
```

The other tab identifiers — `t=stat`, `stats`, `ply`, `pl`, `cmt`, `tl`, `st` — all return **HTTP 200 with an empty body**. This is not a parsing gap in `tff_scraper/mackolik.py`; the archive has no per-player action data to give.

**TFF.** No passing, shooting, fouls or saves sections on its match pages at all.

**Consumer stats sites.**

| endpoint | result |
| --- | --- |
| `api.sofascore.com/api/v1/*` | **403 Forbidden**, with browser `User-Agent`, `Referer` and `Origin` set |
| `www.sofascore.com/api/v1/*` | **403 Forbidden** |
| `www.fotmob.com/api/matchDetails` | **404**, HTML shell returned |
| `apigw.fotmob.com/api/*` | **404**, empty body — these now require a signed `x-mas` header |
| `apigw.fotmob.com/searchapi/suggest` | 200, but names and ids only, no statistics |

Both have closed their public data endpoints. Getting through would mean header signing or headless-browser scraping: an arms race against changes neither site announces, against both sites' terms of use, and a redistribution of someone else's licensed Opta data through a commercial app. **Do not do this.**

## Why not license a feed

Süper Lig event data is sold by Stats Perform / Opta, Sportradar and StatsBomb. All three are contract-and-invoice, per-competition annual fees, with licence terms that constrain redistribution — and displaying a leaderboard *is* redistribution. Distance covered is a further tier again: that is tracking data, optical or GPS positional feeds sold mainly to clubs and broadcasters, priced well above event data.

The product reason is stronger than the cost reason. `DESCRIPTION.md` states the app is deliberately not competing with SofaScore, FotMob or Maçkolik on statistics. A passing leaderboard bought from Opta is a board those apps already show for free. **The passing leaderboard voted by supporters is one they structurally cannot build.**

## What the app does instead

Each group in the statistics section pairs the two halves:

| group | counted (free fixture data) | rated (supporter votes) |
| --- | --- | --- |
| Hücum | goals, assists, contributions, impact off the bench | hücum katkısı, pas, teknik |
| Savunma | *nothing free exists* | savunma katkısı, ikili mücadele, topsuz oyun |
| Disiplin | yellows, reds, cards per 90 | soğukkanlılık, karar verme |
| Süre ve forma | minutes, starts | efor, takım oyunu |
| Kalecilik | clean sheets, goals conceded per 90 | şut kurtarma, bire bir, hava topları, alan kontrolü |

So the stats the feed cannot supply are still ranked — by the people watching rather than by a counter. "Most tackles" is `İkili Mücadele`. "Best passer" is `Pas`. "Most distance covered" is `Efor`. "Most saves" is `Şut Kurtarma`. Defence is the one group with no counted half, because no free source publishes a tackle or an interception, and an empty half is shown as empty rather than filled with a guess.

Two rules keep the halves honest:

- **A counted board never carries an estimate.** If the feed does not publish it, there is no board.
- **A rated board never merges templates.** Both rating templates carry a `pas` attribute, but a keeper's distribution and a midfielder's passing answer different prompts, so they are separate boards. `OpinionBoardDef` keys on `templateId:attributeKey` for exactly this reason, and a test asserts a keeper's passing score cannot reach the outfield board.

## If this is revisited

The only thing that would change the answer is a free, permissively-licensed Süper Lig event feed appearing. If one ever does, `PlayerSeasonStats` in `lib/data/match_models.dart` extends cleanly, `_buildSeasonRecord` in `lib/data/repository.dart` is the single place totals are folded, and a new board is one `StatBoardDef` plus a title, unit and detail line. The hard part would be identity: the app keys 617 players on TFF `kisiId`, no provider uses that, and `tff_scraper/mackolik.py` already shows what name matching costs — it still emits a `meta.unmapped_players` list the match screens have to surface.
