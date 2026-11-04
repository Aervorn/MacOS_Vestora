<p align="center">
  <img src="Design/Vestora-icon.svg" width="128" alt="Vestora icon" />
</p>

<h1 align="center">Vestora</h1>

<p align="center">
  <a href="https://github.com/Aervorn/MacOS_Vestora/releases/latest"><img src="https://img.shields.io/github/v/release/Aervorn/MacOS_Vestora?label=version&color=8B5CF6" alt="Latest version" /></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-1C1B33?logo=apple&logoColor=white" alt="macOS 26+" />
  <img src="https://img.shields.io/badge/Apple%20Silicon%20%26%20Intel-universal-60A5FA" alt="Universal app" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2DD4BF" alt="MIT License" /></a>
</p>

<p align="center">
  🇬🇧 English · <a href="README.fr.md">🇫🇷 Français</a>
</p>

---

Vestora tracks your **RSUs** (restricted stock units granted by your employer) on macOS, and works out what selling them would cost you in taxes **in France**.

You enter or import your grants, their vestings and your sales; Vestora shows what your shares are worth at the current price, which ones you can sell, which ones are still in their holding period, and the tax due on a sale, real or planned. Everything stays on your Mac, in a native interface, in light or dark mode.

Vestora's interface is in French, since it implements French tax rules (screen and menu names below are translated). It follows one stock listed in US dollars on a US exchange.

> [!NOTE]
> **Built with the help of AI.** Vestora is a personal project I built with [Claude](https://claude.ai), Anthropic's AI assistant: my skills alone wouldn't have been enough to code it entirely by myself. I decided what the app should do, made the design choices and tested every version with my own data; Claude wrote a large part of the code. Just being upfront about it.

> [!IMPORTANT]
> **Vestora isn't tax advice.** Its calculations follow the rules of the French qualified free-share regime as I understand them; they're meant to estimate and prepare, not to replace a professional or the tax administration.

## 📸 Screenshots

<p align="center">
  <img src="docs/screenshots/dashboard.png" width="800" alt="Vestora dashboard" />
</p>

| Lots | Sales |
|:---:|:---:|
| <img src="docs/screenshots/lots.png" width="400" alt="Lots" /> | <img src="docs/screenshots/sales.png" width="400" alt="Sales" /> |
| **Simulator** | **Taxes** |
| <img src="docs/screenshots/simulator.png" width="400" alt="Simulator" /> | <img src="docs/screenshots/tax.png" width="400" alt="Taxes" /> |

<p align="center">
  <b>Household income</b><br />
  <img src="docs/screenshots/income.png" width="400" alt="Household income" />
</p>

*Screenshots taken in demo mode: a fictitious portfolio of Apple shares, no real data.*

## ✨ Features

### 📊 Dashboard

The dashboard, shown at launch, gives the value of the shares you hold, can sell, are still holding and have yet to receive at the current price, your unrealized acquisition gain and capital gain, the stock price from one day to the full history (up to 19 years) with the prices of your vestings, upcoming events (vestings, shares becoming sellable), the breakdown by grant and your latest sales. The top banner shows the price, the €/$ rate and the New York Stock Exchange hours in Paris time (daylight saving changes included).

### 📦 Grants and lots

- A grant groups its vestings (lots): date, quantity, price at vesting and exchange rate.
- **Vesting schedule**: generates the lots of a grant (larger first vesting, then quarterly).
- **Enter a vesting**: applies the price from your broker's statement and the ECB rate to all lots of a date, including those still in their holding period.
- **CSV import** of a tracking spreadsheet (one row per lot), and **import of vesting prices** (`date;price`). A grant that already exists isn't imported twice.
- **Check prices and rates**: compares the values you entered with the stock's close ([Twelve Data](https://twelvedata.com)) and the ECB reference rate ([Frankfurter](https://frankfurter.dev)), with adjustable tolerances, and tells you which price rule your broker seems to use (close, previous close, open, high/low average).
- A lot can only be sold from its vesting date, and no earlier than 2 years after the grant.
- **Limitations:** quantities and prices are entered in today's shares (split-adjusted history, as most brokers show it). A split only needs to be recorded for values entered in pre-split units.

### 💸 Sales

Each real sale records its broker, price, rate, fees (broker fees in $, exchange and transfer fees in €) and the lots sold, allocated automatically from oldest to newest or chosen by hand. The rate you got when bringing the dollars home gives the exchange gain or loss. Imported sales without a price or rate are flagged for completion.

### 🧮 Simulator

How much would a sale bring in, after fees and taxes?

- A number of shares, or a **target net amount**: Vestora then finds the number of shares.
- At the current price and rate, or at the ones you enter.
- Selling the oldest lots first, those with the highest or lowest value at vesting, or quantities chosen lot by lot; a comparison shows the effect of each order.
- The tax shown is the **additional** tax for the year, taking into account the sales already made that year and your household.

### 🏛️ Taxes

The Taxes screen computes the tax on a year of sales and the estimated tax notice:

- acquisition gain = value at vesting (price × rate); a capital loss is offset against the lot's acquisition gain;
- **€300,000 annual threshold**: 50% allowance below it, salary rules above it (employment social charges, 10% employee contribution, 10% deduction shared with your salary);
- capital gain at the 12.8% flat rate + social charges; carried-forward losses;
- income tax computed by difference, with the family quotient cap, tax reductions and credits;
- estimated CEHR (with smoothing) and CDHR, and the **quotient system** (article 163-0 A) for exceptional income;
- the boxes to fill in on your tax return.

Each year's parameters (brackets, rates, thresholds) can be edited; a year that isn't known yet reuses the previous one's, flagged as provisional.

- **Limitations:** only the **qualified** free-share regime with allowance (€300,000 threshold) is supported, for French tax residents. No other regimes (older plans, non-qualified plans), foreign tax or wealth tax (IFI).

### 🏠 Household income

One sheet per year with the boxes of your tax return (salaries, investment income, donations, childcare, home help…), entered by hand or **imported from the PDF summary** of your online tax return. Vestora works out your taxable income, reductions and credits, and compares its calculation, line by line, with the imported tax notice.

### 📰 News

Public articles about your stock's company, in French and English (Yahoo Finance and Google News), without duplicates. Sources known to be paywalled are hidden by default.

### 🙈 Hidden mode

The eye button in the toolbar, **View › Hide Amounts**, or ⇧⌘H: personal amounts and share counts are replaced with dots (`•••• €`). The price, rate, dates and percentages stay visible. Vestora starts hidden and hides again every time the screen locks or the Mac sleeps; the menu bar then only shows the price.

### 🎭 Demo mode

Settings › Demo shows a fictitious portfolio (two Apple share grants, two sales and an invented household) to show the app around or take screenshots. It lives in a separate in-memory database: your data is neither shown nor modified, and the demo is turned off at every launch.

### 🔐 Lock

Vestora can ask for Touch ID (or your login password) at launch, then after sleep or screen lock.

### 💾 Encrypted backup

Settings › Backup: every day (if your data changed), Vestora writes a `.vestora` archive to `iCloud Drive/Vestora` or a folder of your choice, and keeps the 30 most recent.

- **AES-256-GCM** encryption, with a key derived from your password (PBKDF2-HMAC-SHA256, 600,000 iterations). Without the password an archive is unreadable, on iCloud too.
- Restoring shows what the archive contains before replacing your data, and first keeps a safety copy of your current data.
- **Limitations:** keep your password in a password manager: without it, no archive can be restored. The Twelve Data key isn't backed up.

### 🖥️ Menu bar

The stock price, the value of your shares or both, in the menu bar; a click opens a panel with the value you hold and can sell.

## 🧩 Compatibility

**macOS 26 (Tahoe) or later**, on Apple Silicon and Intel Macs.

- One stock at a time, listed in **US dollars** on a US exchange (Twelve Data symbol, e.g. `AAPL`).
- Taxes: French tax residents, qualified free shares.
- Works with any broker: values are entered as its statements show them.

## ⚙️ Getting started

1. **Settings › Market data**: choose the stock to follow (symbol and company name) and paste a free [Twelve Data](https://twelvedata.com/register) key (800 credits a day; Vestora uses about 200). Without a key, the rate is the latest ECB rate and the price isn't read.
2. **Lots**: add your grants (or import your spreadsheet), then their vesting schedule.
3. **Sales**: record your past sales.
4. **Household income** and **Taxes**: fill in your household so the taxes are right.
5. **Settings › Backup**: choose a password to turn on the daily backup.

## 🔐 Required permissions

| Permission | Why | When |
|---|---|---|
| **Keychain** | The Twelve Data key and the backup password are stored there. | On first use; after an update, macOS may ask again: click **Always Allow**. |
| **Touch ID** | App lock (optional). | At launch and on wake, if the lock is on. |
| **iCloud Drive** | Writing backups to `iCloud Drive/Vestora`. | On the first backup. |

## 🔒 Privacy

Vestora collects nothing and sends nothing about you: no account, no analytics, no tracking. Your grants, sales and income stay on your Mac (`~/Library/Application Support/Vestora/Vestora.store`) and, encrypted, in your own backups. The only network requests are:

- the stock price and the €/$ rate (Twelve Data, with your key);
- the ECB reference rate (Frankfurter);
- news (public Yahoo Finance and Google News feeds, searched with the stock symbol and company name);
- updates (this GitHub repository);
- the official income tax brackets, if you ask to read them again (service-public.gouv.fr).

None of these requests contains your quantities, amounts or income.

## 📥 Installation

1. Download `Vestora-x.y.z.dmg` from the [latest release](https://github.com/Aervorn/MacOS_Vestora/releases/latest).
2. Open it and drag **Vestora** onto the **Applications** folder.
3. Launch Vestora from your Applications folder.

> [!WARNING]
> **Vestora isn't notarized by Apple.** It's signed with the author's own certificate, not with a paid Apple Developer account, so macOS blocks it the first time it's opened. This is expected; you only need to allow it once:
>
> 1. Open Vestora: macOS says it can't verify it. Click **Done**.
> 2. Open **System Settings › Privacy & Security** and scroll down to the **Security** section.
> 3. Next to the message about Vestora, click **Open Anyway**, then confirm with your password.
>
> If you prefer the Terminal: `xattr -dr com.apple.quarantine /Applications/Vestora.app`
>
> You can check that the download is genuine by comparing its SHA-256 checksum (`shasum -a 256 Vestora-x.y.z.dmg`) with the one given in the release notes.

## 🔄 Updating

Vestora updates itself: it checks for a new version once a day and offers to install it, with its release notes (or use **Vestora › Rechercher les mises à jour…**). Updates are signed, and Vestora refuses any file that wasn't signed by the author. Automatic checking can be turned off in **Settings › Updates**. Your data and settings are kept.

## 📝 Changelog

### 0.1.1
- First public version.
- Stock of your choice (symbol and company name), and a free-text broker on each sale.
- **Hidden mode**: amounts and share counts are replaced with dots (eye button, View menu or ⇧⌘H). On at launch and after every lock.
- **Sales**: new layout, figures in tiles and the gross proceeds highlighted.
- Cards tinted by role in the Simulator, Household income and Taxes: blue for input, purple for results, teal for parameters.
- **Demo mode** with a fictitious portfolio, **About** window, New York Stock Exchange hours in Paris time on the dashboard.
- New app icon made for macOS 26: it adapts to the light, dark, clear and tinted icon styles.

### 0.1.0
- First (unpublished) version: grants, vestings and sales, imports, tax engine, simulator, dashboard, household income, encrypted backup, Sparkle updates.

## 🛠️ Building from source

Requirements: Xcode 26 or later, macOS 26 or later, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (the Xcode project is generated from `project.yml`).

```bash
brew install xcodegen
git clone https://github.com/Aervorn/MacOS_Vestora.git
cd MacOS_Vestora
xcodegen generate
open Vestora.xcodeproj
```

Choose the **Vestora** scheme and **My Mac**, then **Product › Run** (⌘R). Tests run with **Product › Test** (⌘U). The project is set to **Sign to Run Locally**: no Apple developer account is needed. After a `git pull` that adds or removes files, run `xcodegen generate` again.

```
Vestora/
├── VestoraApp.swift        entry point, SwiftData database, windows and menus
├── Core/                   UI-free logic (tested): taxes, simulator, imports, backup, formatting
├── Models/                 SwiftData models, backup snapshot and restore
├── Services/               market data (Twelve Data, ECB), news, backup, keychain, lock, updates
├── Views/                  SwiftUI interface
└── AppIcon.icon            app icon (Icon Composer)
VestoraTests/               tests (Swift Testing)
Design/                     icon layers, DMG background and the scripts that generate them
scripts/make-dmg.sh         builds the DMG of a release and the Sparkle appcast
```

To build a DMG like the published ones, `scripts/make-dmg.sh` generates the project, archives the app, checks its signature and creates the disk image. It needs [create-dmg](https://github.com/create-dmg/create-dmg) (`brew install create-dmg`) and a signing certificate, whose name is set at the top of the script. It also signs the DMG for Sparkle and rewrites `appcast.xml`, which needs an EdDSA key in your keychain (`generate_keys`, shipped with Sparkle) whose public part is in `project.yml`.

## 🤝 Contributing & issues

Bug reports, ideas and pull requests are welcome!

- **Found a bug?** [Open an issue](https://github.com/Aervorn/MacOS_Vestora/issues/new) with your macOS version, what you did and what happened. A screenshot in **hidden mode** helps a lot, without revealing your figures.
- **A tax calculation that looks wrong?** Say which rule is involved and, if possible, the reference (BOFiP, article of the CGI): that's the most useful.
- **A pull request?** Keep it focused on one change, and make sure the tests pass (⌘U). Interface texts are in French.

## ⚠️ Disclaimer

Vestora is provided **“as is”, without any warranty**. Its calculations are estimates: they are neither tax advice, nor financial advice, nor a recommendation to buy or sell. Always check your tax returns against official documents, or with a professional. The author can't be held responsible for any data loss, calculation error or other damage.

Vestora isn't affiliated with any broker, any share issuer or Twelve Data. Their names are used only to describe how the app works.

## 📄 License

Vestora is released under the [MIT License](LICENSE).

Updates use [Sparkle](https://sparkle-project.org), released under the MIT License.
