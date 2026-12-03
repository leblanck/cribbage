<p align="center">
  <img src="icon.png" alt="Cribbage icon" width="160">
</p>

<h1 align="center">Cribbage</h1>

A macOS cribbage game in SwiftUI and SceneKit. You play one-on-one against a computer opponent on a 3D table with a wooden board, pegs and animated cards.

<p align="center">
  <img src="docs/screenshot.jpg" alt="Cribbage running: the 3D table mid-hand, with the coach suggesting a play">
</p>

## Run

```sh
./scripts/build-app.sh            # builds build/Cribbage.app (release, ad-hoc signed)
open build/Cribbage.app

./scripts/build-app.sh --install  # also copies it into /Applications
```

`--install` quits a running copy before replacing it. To install somewhere else, set `INSTALL_DIR`, for example `INSTALL_DIR=~/Applications ./scripts/build-app.sh --install`.

During development you can also use `swift run Cribbage`. Run the tests with `swift test`.

Requires macOS 14+ and Xcode / Swift 6 toolchain.

## How to play

- **Discard:** click two cards to select them, then **Send to Crib** (or press Return).
- **Cut:** when you're the non-dealer, click the deck or press **Cut**.
- **Pegging:** click a card to play it. Cards you can't play are dimmed. When none fit under 31, press **Go**.
- **The show:** hands are counted in order (non-dealer, dealer, crib), and the sidebar itemizes each score. Press **Continue** to move on.
- ⌘N starts a new game. ⌘, opens Settings (difficulty, sound, coach). ⌘⇧S opens Statistics.

## Saving and statistics

The game in progress saves automatically after every move and resumes the next time you open the app. Lifetime statistics track your record, streaks, skunks, average hand and crib, and your best hand. Games abandoned with New Game don't count. Both are stored as JSON in `~/Library/Application Support/Cribbage/`.

## Coach mode

Coach mode is on by default. You can turn it off, or turn its two parts on and off separately, in Settings.
- **Discards:** ranks your best discards by expected points (hand value over every possible starter, plus or minus the crib). Clicking a suggestion selects those cards. After you discard, the coach shows how your choice ranked.
- **Pegging:** on your turn, lists each playable card with what it scores now and how many points the computer is likely to score in reply, and names the main threat (for example, "a J gives them 31 + a run of 3").

The coach uses the same analysis as the Hard computer, and only uses cards you can see.

## Rules implemented

Standard two-player six-card cribbage to 121:
- Cut for first deal (low card deals); the deal alternates after that.
- His heels (2 for the dealer when the starter is a jack).
- Pegging scores fifteens, thirty-one, pairs, pair royal, double pair royal, runs (cards in any order), go, and last card.
- The show scores fifteens, pairs, runs (including double/triple runs), flushes (4 in hand, 5 with the starter; the crib only counts a 5-card flush), and his nobs.
- The game ends the moment someone reaches 121, including partway through a count. Skunks (<91) and double skunks (<61) are reported.

## Layout

- `Sources/CribbageCore`: pure rules engine (`CribbageGame`), scoring (`Scoring`) and AI (`CribbageAI`). No UI dependencies; fully unit-tested.
- `Sources/CribbageApp`: SwiftUI app. `TableScene` builds the 3D scene and lays out cards and pegs from game state. `CardArt` draws card faces and the felt/wood textures procedurally. `GameController` handles the opponent's turns and timing.
- `SoundEngine` synthesizes every sound effect at runtime with AVAudioEngine, so the app ships no audio files.
- `scripts/make-icon.swift` turns `icon.png` into `AppIcon.icns`, placing it in the standard macOS rounded-square shape. `build-app.sh` runs it automatically.
- `Cribbage --snapshot out.png --stage discard|pegging|crib [--size WxH]` renders the 3D table offscreen. `Cribbage --coach-snapshot out.png` renders the pegging-hint panel. `Cribbage --write-demo-save` replaces the saved game with a scripted mid-game position, so the app opens straight into it (this is how `docs/screenshot.jpg` was taken; back up your `savegame.json` first). These are useful for visual checks.

## AI

- **Hard:** chooses its discard by expected value: the average hand score over all 46 possible starters, plus or minus a sampled estimate of the crib (added when the computer deals, subtracted when it doesn't). For pegging it scores each legal card by the points it earns now, minus the points you can expect to score in reply, given the cards it hasn't seen. Some simple heuristics adjust that (for example, lead with a card under 5, and hold low cards for later).
- **Easy:** keeps the four cards worth the most on their own (with some randomness) and pegs greedily or at random.

The AI never looks at your hand.

## To-do

### Next up
- [ ] **Count your own hands, with muggins.** An optional mode where you enter your own hand and crib counts. If you miss points, the computer can claim them (muggins).

### Smaller additions
- [ ] **Game speed setting:** control how long the computer pauses before each move.
- [ ] **Auto-advance through the counting:** an option to skip pressing Continue after each count.
- [ ] **Keyboard play:** keys 1–6 to select and play cards.
- [ ] **Floating score labels:** a "+2" above the board when a peg moves.
- [ ] **Colorblind-friendly pegs:** an alternative to the red and blue pegs.

### Bigger projects
- [ ] **Game variants:** five-card cribbage, three players, and match play (first to win several games).
- [ ] **Online play against a friend** over Game Center. This means reworking the game logic so moves can come in over the network.
- [ ] **VoiceOver support** for the 3D table.
