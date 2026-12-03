# Dao-Boy

An iPhone and Apple Watch app with three daily rings: Strain, Qi and Mindfulness. It reads Apple Health and WHOOP data, keeps a meditation timer with a gong, guides breathing on the watch and suggests evening stretches. The look is a green phosphor screen with panda drawings. The interface is in Russian. [Описание по-русски](README.ru.md).

<img src="docs/screenshots/iphone-dashboard.png" alt="iPhone dashboard with the three rings" width="280">

<img src="design/render-watch-screens.png" alt="Apple Watch screens: rings, strain, Qi, mindfulness, breathing session, complication">

## The three rings

- **Strain** comes from WHOOP strain, or from time in heart rate zones in Apple Health.
- **Qi** starts from recovery: WHOOP recovery, or heart rate variability, sleep and resting heart rate from Apple Health. It is then adjusted by rules from the Huangdi Neijing, the Nanjing, Zhuangzi and Baopuzi: the ratio of pulse to breath, a regular sleep time, not lying in bed too long, not overworking the day before, and time spent in practice. The formula and the quotes are in [docs/qi-formula.md](docs/qi-formula.md).
- **Mindfulness** counts minutes of meditation, breathing and qigong.

WHOOP comes first when it has the data; Apple Health fills the gaps.

## How it is built

| Folder | What is inside |
|---|---|
| `Packages/RingsCore` | Ring formulas, models, WHOOP data types. `swift test` runs 110 tests |
| `Shared/RingsUI` | The design system: phosphor screen, rings, segment bars, complications |
| `Shared/AppShared` | HealthKit reading and writing, data for widgets through a shared Keychain group |
| `iOS`, `iOSWidgets` | The iPhone app and its widgets |
| `Watch`, `WatchWidgets` | Watch screens, the breathing session and complications |
| `backend` | Vercel functions for WHOOP OAuth. Tokens are encrypted with AES-256-GCM and kept in Neon Postgres. `npm test` runs 33 tests |

Swift and SwiftUI, watchOS, WidgetKit, Live Activities, XcodeGen; TypeScript on Vercel for the backend.

## Running it

```bash
xcodegen generate      # creates Tracker.xcodeproj
open Tracker.xcodeproj # pick your team, then run the Tracker scheme on your iPhone
```

In the app: onboarding, then access to Health, then WHOOP if you have one. A Debug build has demo data under Settings → Debug.

Tests:

```bash
scripts/e2e.sh   # core logic, watch UI and iPhone UI in simulators
```

The WHOOP backend needs `DATABASE_URL`, `TOKEN_ENC_KEY`, `APP_CALLBACK_URL`, `WHOOP_REDIRECT_URI`, `WHOOP_CLIENT_ID` and `WHOOP_CLIENT_SECRET` in Vercel. The schema is in `backend/db/schema.sql`.

## License

MIT
