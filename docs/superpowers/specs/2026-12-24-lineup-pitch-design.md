# Line-up on a pitch

**Why:** the match line-up and the quick-rating picker read as plain lists. Show the starting XI in its real formation.

**Approved design**
- Both "Kadro" (match page) and "Oyuncuları hızlıca puanla" get an upright pitch, one team at a time, with a team switch.
- Club-coloured circle with shirt number, short name, goals, cards, red arrow if subbed off, score badge once rated.
- Tap: Kadro opens the performance page; quick rating opens the scoring form.
- Substitutes stay listed under the pitch. Typing in quick-rating search switches to matching names.
- Starters missing from our player list: grey circle with name, not tappable.
- No position data for a side: today's list. Never an invented formation.

**Approaches**
- Real positions from the Mackolik match page (picked): right formation, needs one download per played match, then cached.
- Guess from each player's usual position: no download, often wrong.
- One wide pitch with 22 players: names overlap on a phone.

**Data:** the page gives `x` (depth, own goal low) and `y` (0-100), mirrored left/right between home and away.
