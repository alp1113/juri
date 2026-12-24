# Getting Jüri onto the pilot's iPhones

Two routes. The web build costs nothing and works today; TestFlight costs $99 a
year and feels like a real app. They are not exclusive — the web build is a fine
way to find out whether people actually write takes before paying Apple.

## Route A — the web build (free, today)

Flutter compiles this project to the web unchanged. **Verified end to end in a
browser against the live Supabase project**: sign up, land on club selection,
pick Galatasaray, arrive at the feed, with the account and its club stored
server-side. No console errors.

Expo Go is not an option, incidentally — it runs React Native, not Flutter.

### What it weighs

| | |
| --- | --- |
| First load | ~4 MB gzipped — `main.dart.js`, the CanvasKit renderer, `app.json`, fonts |
| Whole site | 70 MB, but the 588 player photos and 15 MB of stadium images are fetched only when a screen shows them |
| Repeat visits | cached; near-instant |

### Deploying

```sh
tools/deploy_web.sh git@github.com:<you>/juri.git juri
```

Builds with the base href a GitHub Pages project site needs, and force-pushes
**only `build/web`** to a `gh-pages` branch. The source never leaves this
machine. Then: repo Settings → Pages → source `gh-pages` → share
`https://<you>.github.io/juri/`. Updates are one command and everyone gets them
on reload — no review, no reinstall.

### What it costs you in feel

- **No haptics.** `HapticFeedback` is a no-op on the web, and the rating stepper
  is the most tactile thing in the app. The brief asks for a premium, tactile
  product; the web build cannot show that.
- Scrolling has browser physics rather than iOS physics.
- Sessions live in `localStorage`, which iOS Safari can evict after about a week
  of not opening the site, so a tester may have to sign in again.
- "Add to Home Screen" gives a fullscreen app, but its storage is separate from
  the Safari tab's — signing up in Safari then adding to the home screen means
  signing in once more.
- **GitHub Pages is public.** The bundled dataset is scraped from Mackolik, and
  publishing it as static files is more exposed than shipping it inside an app
  binary. If that matters, Cloudflare Pages is also free and Cloudflare Access
  gates a site to named email addresses for up to 50 users.

So: good for finding out whether people rate players and write takes. Not the
way to judge how the app feels.

## Route B — TestFlight

Native distribution has no free route: Ad Hoc needs the same paid membership as
TestFlight, and Xcode's free provisioning expires after seven days and needs a
cable per device.

### What is already done

- Bundle identifier `com.alpmalkoc.juri`, display name `Jüri`, version `0.1.0+1`.
- Real app icon (the wordmark, not the Flutter placeholder).
- Launch screen is the app's own background colour with a transparent image, so
  there is no white flash and no Flutter branding on start-up.
- `ITSAppUsesNonExemptEncryption = false` in `Info.plist`. The app only speaks
  HTTPS, which is exempt; declaring it here means App Store Connect stops asking
  on every upload.
- The `juri://` URL scheme is registered, matching the redirect Supabase is
  configured to send password-reset links to.
- `flutter build ipa --no-codesign` succeeds, so the release build — a different
  compile path from the debug simulator builds — is known to work before any
  money is spent. Installed size is about 46 MB.

### 1. Join the Apple Developer Program

<https://developer.apple.com/programs/> — $99/year, personal enrolment. Needs an
Apple ID with two-factor on. Approval is usually a few hours, occasionally two
days, and can ask for ID verification. Nothing below can start until it lands.

### 2. Create the app record

App Store Connect → Apps → **+** → New App.

| field | value |
| --- | --- |
| Platform | iOS |
| Name | `Jüri` — must be unique across the whole App Store, so check it is free |
| Primary language | Turkish |
| Bundle ID | `com.alpmalkoc.juri` |
| SKU | anything, e.g. `juri-001` |

### 3. Sign the build

Open **`ios/Runner.xcworkspace`** (not the `.xcodeproj`).

Runner target → Signing & Capabilities → tick *Automatically manage signing* and
pick the team. Xcode creates the distribution certificate and provisioning
profile itself.

### 4. Upload

```sh
flutter build ipa
```

The `.ipa` lands in `build/ios/ipa/`. Upload it with **Transporter** (free, Mac
App Store): open it, sign in with the same Apple ID, drag the file, Deliver.
Processing in App Store Connect takes 5–15 minutes.

### 5. Pick how the pilot gets it

Two routes, and the trade is speed against friction for your friends.

### Internal testers — instant, no review

Up to 100 people, build available the moment processing finishes, **no Beta App
Review, no privacy policy required**.

The catch: each friend has to be added to your App Store Connect team (Users and
Access → invite by Apple ID), accept the emailed invite, and will then appear as
a member of your team. For ten friends that is ten invitations, but it is the
same day.

**Recommended for the first build**, because it gets the app in front of people
without waiting on Apple.

### External testers — one link, needs review

Up to 10,000 people. You create an external group, enable the **public link**,
and send that one URL to everyone. They install TestFlight from the App Store,
tap the link, done. Nobody joins your team.

The first build must pass **Beta App Review** — lighter than full App Store
review, usually under a day. It requires, in TestFlight → Test Information:

- **Beta App Description** and **feedback email**
- **Privacy Policy URL** — a real hosted page. This is the usual blocker; a
  GitHub Pages or Notion public page is enough. You need one for KVKK anyway.
- **A demo account.** The app has a login, so review must be able to get in.
  Create one through the app (e.g. `apple_review`) and put the username and
  password in App Review Information. Email confirmation is off, so the account
  works immediately.

### What can still get a beta rejected

- **Guideline 1.2, user-generated content.** Jüri carries other people's words
  about named footballers, which is exactly the category Apple looks at. Report
  and block are both implemented and reach the server, which is the main thing
  they check. Still missing: a terms/EULA the reader agrees to, and a stated
  way to contact you. Worth adding before external review.
- **Account deletion** is required for App Store *release*, not for TestFlight.
  It needs an Edge Function using the service_role key.

### Builds after the first

Bump the build number and repeat steps 4–5; internal testers get it
immediately, and external testers get it without a fresh review unless the
version number changes.

```sh
# pubspec.yaml: 0.1.0+1 -> 0.1.0+2
flutter build ipa
```
