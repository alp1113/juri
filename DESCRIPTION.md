Süper Lig Social Football App

1. Product Vision

The app is a premium social football platform focused initially on the Turkish Süper Lig.

Its purpose is not to compete directly with traditional score, news, or statistics applications such as SofaScore, FotMob, Maçkolik, or similar products.

The core idea is:

What do Turkish football supporters actually think about every player in the league?

Every user joins the platform with a supporter identity by selecting the Süper Lig club they support. From that point forward, their ratings, comments, opinions, and activity contribute not only to overall community sentiment, but also to supporter-specific statistics.

This creates a football community centered around:

* player ratings
* supporter bias
* supporter comparison
* player discussions
* market values
* club identity
* rankings
* social interaction
* lightweight football games
* eventually fantasy football and match-based features

The experience should feel closer to a combination of:

Letterboxd × Turkish football culture × premium sports social network

rather than a traditional football database.

The app should feel luxurious, highly polished, animated, tactile, and addictive.

The initial release will focus exclusively on the Turkish Süper Lig.

⸻

2. Platform Strategy

The application should be built using:

Flutter + Dart

The same Flutter project will later be released on:

* Apple App Store
* Google Play Store

The app must be designed from the beginning for both iOS and Android.

The goal is to avoid building an iOS-only SwiftUI application and later rewriting it for Android.

Flutter is particularly suitable because the product relies heavily on:

* custom animations
* transitions
* gesture-driven interfaces
* interactive ratings
* rich player cards
* dynamic themes
* custom charts
* polished onboarding
* haptics
* mini-games
* future fantasy interfaces

The app should still feel native on both platforms.

⸻

3. Current Architecture

For the MVP, there is no backend and no Supabase dependency required for football data.

The application uses:

data/app.json

as its football data source.

The JSON contains approximately:

* 18 Süper Lig clubs
* 617 players
* 17 stadiums
* current standings
* player career information
* player market values
* club branding
* player photographs
* stadium photographs

Supabase will be introduced later when the application requires:

* user authentication
* persistent user profiles
* ratings
* comments
* likes
* feeds
* server-side rankings
* moderation
* fantasy
* notifications
* synchronized user data

The data-access architecture must therefore abstract the underlying data source.

UI components should never read directly from raw JSON.

Instead:

UI
 ↓
Repository
 ↓
Local JSON Data Source

Later:

UI
 ↓
Repository
 ↓
Supabase Data Source

The UI should require almost no changes when that migration happens.

⸻

4. Current JSON Structure

The current data source is approximately structured as:

meta
clubs[]
stadiums[]
standings[]
players[]
career[]

Relations use stable identifiers.

Clubs

Important fields include:

id
display_name
slug
city
logo
kits
...

Stadiums

club_id
name
capacity
pitch_size
photos
...

Eyüpspor currently has no stadium record from the source data.

This must be handled gracefully.

The UI should simply omit unavailable stadium information rather than showing broken placeholders or errors.

Standings

club_id
rank
played
wins
draws
losses
points
...

Players

Important player fields include:

id
club_id
display_name
official_name
birth_date
age
position
position_group
market_value_eur
photo
...

Example:

Abdülkerim Bardakcı
display_name:
Abdülkerim Bardakcı
birth_date:
1994-09-07
age:
31
position:
Stoper
position_group:
DF
market_value_eur:
6500000
photo:
photos/1048397.jpg

The application should primarily use display_name.

official_name should remain available internally as canonical/reference data.

Career

player_id
team
license_type
start_date
end_date
...

Career entries join through player_id.

⸻

5. Data Quality Rules

The current dataset contains:

* 617 players
* 483 players with market values
* 134 without known market values
* 16 players without reliable position data

Missing fields must always use null.

Never fake missing values.

For example:

Incorrect:

Market Value
€0

Correct:

Market Value
—

or:

Market value unavailable

Age should preferably be calculated from:

birth_date

instead of permanently trusting the stored age, because age becomes stale.

Stored age can be treated as imported/cache data.

All relationships should use:

club_id
player_id

Never use player names as foreign keys.

⸻

6. Core Product Identity

The user should immediately understand that this is not simply another football app.

The product is built around:

supporter perception

A player’s profile should answer questions such as:

* How highly is this player rated overall?
* How do his own supporters rate him?
* How do rival supporters rate him?
* Which supporters respect him the most?
* Which supporters think he is overrated?
* How divisive is he?
* What are people saying about him?
* How does the community value him?
* Where does he rank among other players?

The tribal nature of Turkish football is not treated purely as noise.

It becomes part of the product.

⸻

7. User Identity

When accounts are introduced, every user must select the club they support.

Example:

Galatasaray
Fenerbahçe
Beşiktaş
Trabzonspor
Başakşehir
Göztepe
Samsunspor
...

This selection becomes part of their permanent supporter identity.

It should not be possible to casually switch clubs every day.

Eventually, changing supported club should either:

* be heavily restricted
* have a long cooldown
* be possible only once per season
* require explicit confirmation

This prevents users from manipulating supporter-specific results.

The selected club affects:

* profile identity
* comment badges
* rating aggregation
* supporter breakdowns
* subtle visual accents
* recommendation logic
* club-specific feeds

⸻

8. First Launch Experience

The first-launch onboarding must be one of the strongest visual experiences in the entire application.

The onboarding should feel cinematic and premium.

Potential flow:

Splash
 ↓
Brand statement
 ↓
Choose your club
 ↓
Personalized club transition
 ↓
Enter app

For the local MVP without authentication, supporter choice can be saved locally.

For example using:

SharedPreferences

or another suitable local persistence solution.

The chosen supporter club should persist between sessions.

⸻

9. Club Selection Screen

The user sees all 18 Süper Lig clubs.

The layout should not look like a generic dropdown.

Instead, it should be a visually rich selection experience using:

* club badges
* subtle gradients
* dark premium background
* haptic feedback
* animated focus states
* depth
* glass or elevated surfaces
* smooth transitions

Selecting a club could cause its branding colors to slowly influence the background.

For example:

Galatasaray:

dark graphite background
+
subtle warm red
+
amber/gold glow

Fenerbahçe:

dark graphite
+
deep navy
+
controlled yellow accents

Beşiktaş:

black
+
silver
+
white

Club colors should never overpower the global design language.

⸻

10. Main Navigation

A possible bottom navigation structure for MVP:

Home
Clubs
Rankings
Games
Profile

Possible icon labels:

Ana Sayfa
Kulüpler
Sıralama
Oyunlar
Profil

Alternatively, Games can initially be secondary if only one mini-game is implemented.

Navigation should use fluid tab transitions.

The navigation bar itself should feel premium and restrained.

Avoid oversized colorful tab bars.

⸻

11. Home Screen

The home screen should answer:

What is happening in the community right now?

Possible sections:

Trending Players

Players receiving high levels of attention.

Examples:

🔥 Trending
Victor Osimhen
8.9
Marco Asensio
8.5
Orkun Kökçü
8.4

Initially, without a backend, trending data may be mocked or locally calculated.

Later it will come from Supabase activity.

Most Controversial

Players whose supporter-group ratings differ the most.

Example:

Most Controversial
Player X
GS: 9.1
FB: 5.8
BJK: 6.7

Highest Rated

Top community-rated players.

Rising

Players whose rating is increasing.

Feed

Eventually:

Ahmet
Galatasaray badge
"Best centre-back in the league and it isn't close."
Abdülkerim Bardakcı
♥ 241
💬 53

For the JSON-only MVP, the feed can be structurally implemented but populated using demo/local content until Supabase exists.

⸻

12. Clubs Screen

This section displays all 18 Süper Lig clubs.

Each card should contain:

* club logo
* club name
* city
* league position
* points
* optional kit styling
* subtle club-color treatment

Example:

Galatasaray
1st
15 pts
Istanbul

Club cards should have smooth press animations.

Possible interaction:

Pressing a club card causes it to slightly:

* scale
* elevate
* brighten
* animate its badge

before transitioning into the club page.

⸻

13. Club Profile

The club page should become a rich hub.

Header:

Galatasaray
Istanbul

with:

* club logo
* club colors
* league position
* record
* stadium
* squad value eventually
* squad list

Potential sections:

Overview
Squad
Stadium

The main focus for MVP should be:

Squad

⸻

14. Squad Screen

Players should be grouped logically.

Possible groups:

Goalkeepers
Defenders
Midfielders
Forwards

based on:

position_group

Possible values:

GK
DF
MF
FW

Player cards should show:

* photograph
* name
* position
* market value
* eventual community rating

Example:

[PHOTO]
Abdülkerim Bardakcı
Stoper
€6.5M
8.4 ★

Players with unavailable market value:

Market Value
—

Players without a photograph should receive a premium fallback avatar based on:

* initials
* club colors
* shirt number if available

⸻

15. Player Profile

This is one of the most important screens in the entire application.

The player profile must feel like a premium collectible card mixed with a social profile.

Example header:

[Large player portrait]
ABDÜLKERİM
BARDAKCI
Galatasaray
Stoper
🇹🇷 Turkey
31
€6.5M

The player image should have visual depth.

Possible treatments:

* background removal later
* club-color glow
* parallax
* subtle vertical motion
* gradient fade behind portrait
* hero animation from squad card

When opening a player from the squad, their image should transition smoothly into the player profile.

⸻

16. Community Rating

Every player has an overall community rating.

Example:

COMMUNITY RATING
8.7
★★★★★

This should be visually dominant.

When ratings eventually come from users, the score should update dynamically.

Possible scale:

1.0 – 10.0

One-decimal precision.

Examples:

8.7
6.4
9.1

Avoid five-star-only ratings because a 10-point football-style score feels more natural.

⸻

17. Rating Interaction

Rating must not feel like a form.

The interaction should feel tactile and satisfying.

Potential control:

YOUR RATING
8.7

with a horizontal slider, circular dial, radial gesture, or custom draggable control.

As the user changes:

7.8
7.9
8.0
8.1
...

the phone should provide subtle haptic ticks.

Animations:

* score scales gently
* progress ring moves
* background glow changes
* final selection settles using spring physics

On submit:

8.7

locks smoothly into place.

The UI may briefly reveal:

You're higher than 64% of supporters.

once server data exists.

⸻

18. Optional Player Attributes

Overall rating should be extremely easy.

Attribute ratings are optional.

Suggested attributes:

Technique
Football IQ
Work Rate
Consistency
Mentality

Turkish:

Teknik
Oyun Zekâsı
Mücadele
İstikrar
Mentalite

Possible additional attribute:

Big Match Impact

or:

Büyük Maç Etkisi

Users should never be forced to rate every attribute.

The main goal is reducing friction.

⸻

19. Supporter Rating Breakdown

This is one of the application’s defining features.

Instead of only:

Overall
8.4

show:

Galatasaray supporters
9.2
Fenerbahçe supporters
6.9
Beşiktaş supporters
7.5
Trabzonspor supporters
8.0
Others
8.2

This turns supporter bias into visible information.

The interface should make these comparisons easy to understand without becoming cluttered.

Possible representations:

* horizontal bars
* club logos
* compact rating chips
* animated percentage bars
* radial comparisons

⸻

20. Fan Respect / Sentiment

Ability and sentiment can eventually be separated.

A rival supporter might think:

Rating
9.1

while simultaneously voting:

Would you want him at your club?
No

Possible community questions:

Takımında ister misin?
Evet
Hayır

Results:

73% would take him.

Supporter breakdown:

GS supporters: 94%
FB supporters: 41%
BJK supporters: 63%

Another possible sentiment metric:

Respect
72%

This can later provide extremely shareable statistics.

⸻

21. Market Value

Market value should be prominently displayed on the player profile.

Example:

MARKET VALUE
€6.5M

Values are stored numerically:

6500000

but formatted in the UI.

Examples:

€850K
€1.2M
€6.5M
€25M

Never expose raw values like:

6500000 EUR

Players without market value should show:

—

not:

€0

⸻

22. Community Market Value Opinion

Eventually users can vote:

Undervalued
Fair
Overvalued

Turkish:

Değerinin altında
Adil
Abartılmış

Example:

€25M Market Value
61% think he is overvalued

With supporter breakdown:

GS
21%
FB
84%
BJK
65%

This fits the supporter-perception concept extremely well.

⸻

23. Community Market Value

Later, the app can create its own estimated value.

Example:

Market Value
€25M
Community Value
€31.4M

Users can estimate what they think the player is worth.

The app can aggregate these predictions while reducing extreme outliers.

This becomes proprietary app data rather than simply displaying third-party values.

⸻

24. Player Career

Because career data already exists, each player profile can eventually contain:

Career

Example:

2018–2020
Konyaspor
2020–2022
Alanyaspor
2022–
Galatasaray

This does not need to be prominent in the initial MVP.

It can live inside:

More Info

or:

Career

⸻

25. Player Comments / Takes

Each player should eventually have a dedicated community discussion feed.

Users can post short football opinions.

Example:

Ahmet
🟡🔴 Galatasaray
"Still the best Turkish centre-back in the league."
♥ 182
💬 27

The user’s supported club badge must always accompany their opinion.

This context matters because:

Fenerbahçe supporter:
"He's actually incredible."

has different social meaning from:

Galatasaray supporter:
"He's incredible."

That difference is central to the product.

⸻

26. Social Feed

Eventually the main feed should aggregate:

* player comments
* trending opinions
* highly liked takes
* discussions
* match reactions
* rankings
* community polls

Feed filters:

For You
My Club
Süper Lig

Turkish:

Sana Özel
Takımım
Süper Lig

⸻

27. User Profile

User profiles should remain football-centric rather than becoming general social-network profiles.

Possible profile:

ahmet1905
🟡🔴 Galatasaray
Ratings
483
Comments
92
Likes received
4,281

Sections:

Ratings
Opinions
Games
Achievements

Potential later stats:

Prediction accuracy
Fantasy rank
Football knowledge score

⸻

28. Rankings

Rankings should become an important content surface.

Potential leaderboards:

Highest Rated Players
Highest Rated Goalkeepers
Highest Rated Defenders
Highest Rated Midfielders
Highest Rated Forwards
Best Young Players
Most Controversial
Most Overrated
Most Underrated
Most Respected Rival
Highest Rated by Own Fans
Highest Rated by Rival Fans

Support filtering:

All Supporters
Galatasaray
Fenerbahçe
Beşiktaş
...

This produces highly engaging comparisons.

⸻

29. Controversy Score

The application can later calculate how divisive a player is.

Conceptually:

large differences between supporter-group ratings
=
high controversy

Example:

Player X
GS: 9.2
FB: 5.9
BJK: 6.8
TS: 7.1
Controversy
93/100

This could become one of the app’s signature metrics.

⸻

30. Shareable Cards

The app should eventually generate beautiful shareable graphics.

Examples:

Fenerbahçe supporters rate X:
6.2
Galatasaray supporters:
9.1

or:

Süper Lig's Most Controversial Players

or:

My Süper Lig XI

These should be designed specifically for:

* Instagram Stories
* X
* WhatsApp
* TikTok screenshots

Organic sharing can become a major growth engine.

⸻

31. Games

Games should exist inside a dedicated lightweight area.

They should use the same player dataset rather than requiring separate content production.

For the MVP, only one game is necessary.

The recommended first game is:

Higher or Lower — Market Value

⸻

32. Higher or Lower

Two players appear.

Example:

Gabriel Sara
€23M
VS
Orkun Kökçü
???

Question:

Who has the higher market value?

The user chooses.

Correct answer:

* satisfying animation
* haptic response
* streak increases

Wrong answer:

* reveal both values
* end streak or reduce life

Score:

Current Streak
12

This game is perfect for the current dataset because market values already exist.

Players without market value are simply excluded from this game’s player pool.

⸻

33. Future Mini-Games

Possible additions:

Guess the Player

Clues:

🇹🇷
CM
24 years old
€7.5M
Beşiktaş

Career Path

Example:

Altınordu
↓
Lille
↓
???
↓
Fenerbahçe

Guess by Market Value

How much is this player worth?

Starting XI Challenge

Build the best XI under a fixed budget.

Daily Süper Lig

Every user gets the same challenge each day.

Results become shareable.

⸻

34. Future Fantasy Football

Fantasy is not part of the initial MVP.

It should be designed as a later major feature.

Possible model:

Budget
€100M
Pick 11 players

Player market values determine fantasy costs.

Users create:

GK
DEF
DEF
DEF
DEF
MID
MID
MID
FW
FW
FW

Future scoring can use:

* goals
* assists
* clean sheets
* cards
* saves
* real match stats

A second experimental mode could use community match ratings.

⸻

35. Future Private Fantasy Leagues

Users could create friend groups.

Example:

TEDU Tayfa
1. Ahmet — 684
2. Can — 651
3. Efe — 622

Private league features can increase retention through social competition.

⸻

36. Future Match Ratings

After matches, users can rate player performances.

Example:

Galatasaray 2–1 Fenerbahçe
Rate the players

A player’s profile would therefore contain two different concepts:

Community Rating

which represents general perception,

and:

Match Rating

which represents performance in a specific match.

Recent form:

8.4
7.8
9.1
6.9
8.7

This feature should wait until match data integration exists.

⸻

37. Future Predictions

Before matches users could predict:

Winner
Score
First scorer
Both teams to score
Man of the match

Eventually:

Prediction accuracy
67%

could become part of the user’s profile.

⸻

38. Design Philosophy

The app must feel:

* luxurious
* premium
* dark
* modern
* tactile
* cinematic
* responsive
* highly polished

It should not resemble a typical busy football-statistics application.

Avoid:

* clutter
* excessive borders
* cheap gradients
* neon green everywhere
* huge amounts of tiny statistics
* loud advertisements
* generic sports UI patterns

The ideal direction is approximately:

Apple-level restraint + Nike-level sports identity + premium fintech polish + Turkish football emotion

⸻

39. Base Color System

The base UI should be mostly neutral.

Potential foundation:

Background:
deep charcoal / near black
Surface:
slightly lighter graphite
Primary text:
near white
Secondary text:
soft grey
Borders:
very subtle translucent white
Glass:
low-opacity neutral layers

Club colors should be used as accents.

Never repaint the entire interface based on club choice.

⸻

40. Dynamic Club Identity

The app should subtly react to the user’s supported club.

Examples:

Galatasaray:

warm red
amber
gold

Fenerbahçe:

deep navy
yellow

Beşiktaş:

white
silver
black

Trabzonspor:

burgundy
blue

These accents can appear in:

* glows
* buttons
* selected states
* charts
* rating rings
* headers
* loading animations
* card highlights

The app itself remains visually consistent.

⸻

41. Typography

Typography should feel editorial and expensive.

Use:

* large bold player names
* strong hierarchy
* restrained uppercase metadata
* generous spacing
* large numeric ratings

Examples:

ABDÜLKERİM
BARDAKCI

could dominate the player header.

Then smaller:

GALATASARAY · DF · 31

Large numbers such as:

8.7

and:

€6.5M

should function as visual anchors.

⸻

42. Motion Design

Animation is not decorative.

It is part of the core product.

The app should establish a motion language from day one.

Recommended timing:

tap response:
150–220ms
standard transitions:
250–350ms
large page transitions:
300–450ms
spring interactions:
dynamic
hero transitions:
smooth and slightly slower

Do not make animations unnecessarily slow.

Premium means responsive, not sluggish.

⸻

43. Hero Transitions

Opening:

Club
→ Player card
→ Player profile

should use shared-element transitions where appropriate.

The player photograph could expand from the card into the hero area.

Club logos can subtly transition between pages.

The user should feel continuity rather than hard screen replacements.

⸻

44. Haptic Design

Haptics should accompany meaningful interactions.

Examples:

Rating slider:

7.8
7.9
8.0

Each major step can provide subtle feedback.

Correct game answer:

light success haptic

Wrong answer:

stronger warning haptic

Club selection:

medium confirmation haptic

Avoid vibrating for every button.

Haptics should communicate state.

⸻

45. Card Interactions

Cards should not simply change opacity when tapped.

Potential press interaction:

scale 1.0
↓
0.97
↓
spring back

combined with:

* slight shadow/depth change
* image movement
* accent glow
* haptic response

This should remain subtle.

⸻

46. Rating Animation

Rating a player should be one of the app’s signature interactions.

Example:

User drags:

8.1
8.2
8.3
8.4

The large score updates instantly.

A circular or linear visual fills.

At:

9.0+

the visual intensity may slightly increase.

Upon release:

8.7

settles with spring motion.

Once server data exists, supporter bars animate into their new positions.

⸻

47. Loading States

Avoid generic spinning indicators where possible.

Use skeleton loading cards.

Example:

player image skeleton
name skeleton
rating skeleton

For local JSON, most data will load essentially instantly, but the components should still be designed to support network latency later.

⸻

48. Empty States

Missing data should look intentional.

Example:

No market value:

Market Value
—

No stadium:

Stadium information unavailable

No career entries:

simply hide the section.

Never display:

null

or empty broken cards.

⸻

49. Performance Requirements

The app should aim for smooth 60fps or better on modern devices.

Important considerations:

* resize player images appropriately
* cache image assets
* avoid rebuilding huge widget trees unnecessarily
* lazy-load long player lists
* use performant animations
* pre-index JSON records
* avoid repeatedly parsing the complete JSON file

The 2.4MB JSON file is completely manageable.

Parse once and expose through repositories/services.

⸻

50. Local Data Layer

Suggested structure:

assets/
├── data/
│   └── app.json
│
├── photos/
│   └── players/
│
├── clubs/
│   └── logos/
│
└── stadiums/

Flutter assets should be configured through:

pubspec.yaml

⸻

51. Domain Models

Recommended models:

Club
Player
Stadium
Standing
CareerEntry

Later:

UserProfile
PlayerRating
AttributeRating
PlayerComment
CommentLike
Prediction
FantasyTeam
GameScore

Do not expose JSON maps directly to UI components.

Convert data into typed Dart models.

⸻

52. Suggested Flutter Architecture

lib/
├── main.dart
│
├── app/
│   ├── app.dart
│   ├── router.dart
│   └── navigation.dart
│
├── core/
│   ├── theme/
│   ├── motion/
│   ├── haptics/
│   ├── constants/
│   ├── extensions/
│   └── utils/
│
├── data/
│   ├── models/
│   ├── datasources/
│   ├── repositories/
│   └── services/
│
├── features/
│   ├── onboarding/
│   ├── home/
│   ├── clubs/
│   ├── players/
│   ├── ratings/
│   ├── rankings/
│   ├── games/
│   └── profile/
│
└── shared/
    ├── widgets/
    ├── cards/
    ├── animations/
    └── layouts/

⸻

53. Repository Pattern

Example:

PlayerRepository

exposes:

getAllPlayers()
getPlayersByClub()
getPlayerById()
getPlayersByPosition()
getPlayersWithMarketValue()

Current implementation:

LocalPlayerRepository

uses app.json.

Future implementation:

SupabasePlayerRepository

uses PostgreSQL.

The UI remains unchanged.

⸻

54. Local User State

Before Supabase exists, local persistence can hold:

supported_club_id
completed_onboarding
local_player_ratings
game_high_score
preferences

This allows the MVP to function convincingly before authentication.

When Supabase is introduced, locally stored information can be migrated to the user’s account.

⸻

55. MVP Ratings Without Supabase

There are two possible development phases.

UI Prototype Phase

Ratings are local-only.

Example:

player_id → 8.7

stored on-device.

Community averages can be seeded/mock values purely for visual development.

Backend Phase

Supabase becomes authoritative.

Ratings become shared across all users.

The UI itself should already be complete before this migration.

⸻

56. Supabase Future Schema

When introduced, likely tables:

profiles
leagues
clubs
players
stadiums
standings
career
player_ratings
player_attribute_ratings
player_comments
comment_likes
game_results
match_ratings
predictions
fantasy_teams
fantasy_players

Football data may eventually move from JSON into PostgreSQL, but it should not be necessary for first UI development.

⸻

57. Multi-League Future-Proofing

Even though the MVP is Süper Lig-only, the conceptual data model should not assume Süper Lig forever.

Future:

leagues
1 Süper Lig
2 Premier League
3 La Liga
4 Bundesliga
5 Serie A
...

The UI can hide league selection entirely for V1.

This allows expansion without a fundamental rewrite.

⸻

58. Data Refresh Strategy

During the JSON-first stage:

app.json

is bundled into application releases.

When data changes significantly, a new version can be bundled.

Once Supabase or a remote data service exists:

bundled JSON
→ fallback/bootstrap
remote database
→ current data

This can eventually support live updates without requiring an App Store update.

⸻

59. Player Photographs

Current player images can be stored as local assets.

Example:

photos/1048397.jpg

The app should access player images through an abstraction.

Example conceptual property:

player.photo

rather than constructing paths everywhere.

That allows future transition from:

local asset

to:

Supabase Storage URL

or another licensed image source.

⸻

60. Image Fallback

If no player image exists:

AB

for Abdülkerim Bardakcı

with:

* club accent
* gradient surface
* subtle texture
* optional shirt number

No ugly generic silhouette icons unless necessary.

⸻

61. Stadium Pages

Stadium information is secondary for V1.

A club profile can show:

RAMS Park
Capacity
53,978
Pitch
105 × 68 m

with photograph if available.

If Eyüpspor lacks stadium information:

simply omit this card or use a graceful unavailable state.

⸻

62. Standings

Current standings data can appear on:

* Home
* Clubs
* dedicated standings sheet

Possible compact component:

1  Galatasaray     15
2  Fenerbahçe      13
3  Beşiktaş        11

Standings should not become the main identity of the product.

They are utility context.

⸻

63. Search

The application should include global search.

Searchable:

clubs
players

Potential future:

users

Search results should update instantly.

For the local JSON dataset, all search can occur on-device.

Normalize Turkish characters carefully.

For example searching:

abdulkerim

should ideally find:

Abdülkerim Bardakcı

⸻

64. Filtering

Player discovery filters:

Club
Position
Market value
Age

Possible ranking filters:

GK
DF
MF
FW

Filters should appear as elegant sheets, not clutter the main page.

⸻

65. Localization

The MVP should be Turkish-first.

All main product copy should initially be Turkish.

However, strings should live in a localization structure rather than being hardcoded throughout widgets.

This makes English expansion easy later.

Potential future languages:

Turkish
English

⸻

66. Tone of Voice

The product should not sound corporate.

It should feel modern and confident.

Examples:

Instead of:

Player Rating Submission

use:

Puanın

Instead of:

Would you like this player on your supported team?

use:

Takımında ister miydin?

Instead of:

Player Market Valuation Community Survey

use:

Sence kaç eder?

The copy should feel native to football culture.

⸻

67. Addiction / Retention Philosophy

The app should be addictive through:

* identity
* rivalry
* curiosity
* ranking
* competition
* discovery
* social validation
* daily games

Not through manipulative dark patterns.

Examples of healthy engagement loops:

I wonder how Fener supporters rated this player.
My rating changed his supporter average.
Can I beat my Higher/Lower streak?
Who is currently the highest-rated midfielder?
What are people saying about this transfer?

⸻

68. Notifications — Future

Possible notifications:

Your player's rating is trending.
A player you rated entered the Top 10.
Today's Süper Lig challenge is live.
Derby ratings are open.

Notifications should not be excessive.

⸻

69. Moderation — Future

Since Turkish football discussions can become extremely toxic, moderation will eventually be essential.

Future systems should include:

report comment
block user
automatic profanity detection
rate limits
spam prevention
account suspension

Player ratings themselves may also need protection against:

* bot voting
* duplicate accounts
* coordinated review bombing

⸻

70. Balanced Rating

Eventually the application should calculate both:

Raw Community Rating

and potentially:

Balanced Rating

A balanced rating prevents the largest fanbases from completely controlling rankings.

Conceptually:

each supporter group contributes more equally.

This allows:

Overall
8.2
Balanced
8.5

without pretending supporter bias does not exist.

⸻

71. MVP Scope — Must Have

The actual first usable MVP should contain:

Data

* 18 Süper Lig clubs
* all available players
* market values
* player photographs
* standings
* basic stadium information
* career data where useful

Onboarding

* choose supported club
* persist selection locally

Home

* premium home layout
* trending/highlight sections
* standings preview
* player discovery

Clubs

* all clubs
* club profile
* squad

Players

* player profile
* photo
* age
* nationality
* position
* club
* market value
* career
* premium rating UI

Local Ratings

* allow user to rate player
* persist locally

Rankings

* use seeded/demo/community-style values initially if necessary
* filters by position

Games

* Higher or Lower market value

Profile

* selected club
* rating activity
* game score

⸻

72. Not Required for Initial MVP

Do not delay the first release for:

* fantasy football
* live scores
* match events
* push notifications
* real social feed
* match ratings
* predictions
* direct messages
* followers
* complex statistics
* transfer rumors
* news
* multiple leagues
* five different mini-games

These should come later.

⸻

73. First Four Screens That Must Be Exceptional

If development time becomes constrained, polish these the most:

1. Club Selection

The first emotional connection.

2. Home

The overall identity of the product.

3. Player Profile

The core content surface.

4. Rating Interaction

The signature interaction.

If these four screens feel exceptional, the product already feels premium.

⸻

74. MVP User Journey

Example complete journey:

Launch app
↓
Dark premium splash animation
↓
Choose your club
↓
Select Galatasaray
↓
Club colors subtly animate into interface
↓
Home
Trending:
Osimhen
Sara
Torreira
↓
Tap Osimhen
↓
Player portrait expands into profile
↓
See:
age
position
nationality
market value
↓
Community rating:
8.8
↓
Drag own rating:
8.4 → 9.1
↓
Haptic ticks
↓
Submit
↓
Rating settles with animation
↓
Explore supporter breakdown
↓
Return to home
↓
Open Games
↓
Higher or Lower
↓
Build streak
↓
Profile shows:
supported club
players rated
game high score

That alone can already feel like a real product.

⸻

75. Long-Term Product Direction

Once the MVP validates the core concept, expansion can happen in layers.

Stage 1

Süper Lig player perception.

Stage 2

Real accounts, comments, ratings, social feed.

Stage 3

Match ratings and predictions.

Stage 4

Mini-games and daily challenges.

Stage 5

Fantasy football.

Stage 6

More leagues.

Potential future:

Premier League
La Liga
Bundesliga
Serie A
Champions League

The platform could eventually become:

the social reputation layer for football players and clubs.

⸻

76. Product Principle

Every feature should answer at least one of these questions:

What do supporters think?
How do different supporter groups disagree?
How does this player compare?
Can this create a fun football argument?
Can this create competition?
Can this create something worth sharing?

If a feature does none of these, it probably does not belong in the early product.

⸻

77. Technical Principle

Current:

Flutter
+
local app.json
+
local images
+
local preferences

Future:

Flutter
+
Supabase
+
Auth
+
PostgreSQL
+
Storage
+
Edge Functions
+
Push Notifications

The application should be engineered so the transition between these two stages is incremental rather than a rewrite.

⸻

78. Final MVP Identity

The product should ultimately feel like opening a premium football universe built specifically for Turkish supporters.

Not:

Here are today's scores.

But:

Here's what the league thinks.

Not:

Player X has 12 goals.

But:

Galatasaray fans rate him 9.2.
Fenerbahçe fans give him 6.4.
Neutral fans give him 8.5.

Not:

€25M market value.

But eventually:

€25M official market value.
Fans think:
€31.2M.
73% would take him at their club.

That supporter-perception layer is the product’s differentiator.

The MVP should therefore prioritize:

beautiful players, beautiful clubs, satisfying ratings, rivalry, discovery, rankings, and interaction.

Everything else can grow around those foundations.
