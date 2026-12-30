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

### 🗓️ Timeline

Past and upcoming vestings, lots becoming sellable and sales on a single timeline, next to the dashboard or full page with the stock price, in chronological or reverse order.

### 🙈 Hidden mode

The eye button in the toolbar, or ⇧⌘H: personal amounts and share counts are replaced with dots (`•••• €`). The price, rate, dates and percentages stay visible. Vestora opens hidden and hides again every time it locks.

### 🎭 Demo mode

“Voir la démonstration” (see the demo), on the welcome screen (use **Verrouiller** to get back to it), shows a fictitious portfolio (two Apple share grants, two sales and an invented household) to show the app around or take screenshots. Your data is neither shown nor modified.

### 🔐 Lock

Your data is encrypted on disk with your password, asked when the app opens (or Touch ID if you turn it on). Vestora locks when the screen locks, when the Mac sleeps, or with the **Verrouiller** (lock) button.

### 💾 Encrypted backup

Every day (if your data changed), Vestora writes a `.vestora` archive to `iCloud Drive/Vestora` or a folder of your choice, and keeps the 30 most recent. **Exporter** (export) writes one wherever you like.

- **AES-256-GCM** encryption, with a key derived from your password (PBKDF2-HMAC-SHA256, 600,000 iterations). Without the password an archive is unreadable, on iCloud too.
- Before restoring, Vestora puts a copy of your current data aside.
- **Limitations:** keep your password in a password manager: without it, nothing can be recovered. The Twelve Data key isn't backed up.

### 🖥️ Menu bar

The stock price, the value of your shares or both; its menu gives the value you hold and can sell.

## 🧩 Compatibility

**macOS 26 (Tahoe) or later**, on Apple Silicon and Intel Macs.

- One stock at a time, listed in **US dollars** on a US exchange (Twelve Data symbol, e.g. `AAPL`).
- Taxes: French tax residents, qualified free shares.
- Works with any broker: values are entered as its statements show them.

## ⚙️ Getting started

1. On first launch, **Créer un portefeuille** (create a portfolio) with a password of at least 8 characters, or import a `.vestora` backup.
2. **Settings**: choose the stock to follow (symbol and company name) and paste a free [Twelve Data](https://twelvedata.com/register) key (800 credits a day). Without a key, the rate is the latest ECB rate and the price isn't read.
3. **Lots**: add your grants (or import your spreadsheet), then their vesting schedule.
4. **Sales**: record your past sales.
5. **Income** and **Taxes**: fill in your household so the taxes are right.

**Coming from version 0.1?** Before updating, use **Settings › Backup › Sauvegarder maintenant** (back up now). On the first launch of 0.2, choose that archive (in `iCloud Drive/Vestora` or your folder) and type its password: 0.2 doesn't read the old database directly, which stays untouched on your Mac.

## 🔐 Required permissions

| Permission | Why | When |
|---|---|---|
| **Keychain** | The Twelve Data key is stored there, and your password if you turn on Touch ID. | On first use; after an update, macOS may ask again: click **Always Allow**. |
| **Touch ID** | Opening the app (optional). | On opening and after a lock. |
| **iCloud Drive** | Writing backups to `iCloud Drive/Vestora`. | On the first backup. |

## 🔒 Privacy

Vestora collects nothing and sends nothing about you: no account, no analytics, no tracking. Your grants, sales and income stay on your Mac (encrypted in `~/Library/Application Support/io.github.aervorn.vestora/`) and in your own backups. The only network requests are:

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

Vestora updates itself: it checks for a new version each time it opens, then every 24 hours, and shows it at the bottom of the sidebar. Click that row to read what's new and install it. To check right away, use the menu **Vestora › Rechercher les mises à jour…**. Updates are signed, and Vestora refuses any file that wasn't signed by the author. Automatic checking can be turned off in **Settings › Updates**. Your data and settings are kept.

## 📝 Changelog

### 0.4.0
- **Updates**: Vestora now checks for a new version each time it opens, then every 24 hours, even with its window closed. Your choice for automatic checking is kept.
- **Updates**: starting with the next one, the sidebar row shows the download progress, and Vestora comes back to the front once it is installed.
- **Updates**: Vestora doesn't restart while you're filling something in: it tells you, and you restart it when you're done. When quitting, it waits for a save or backup in progress to finish.
- New: box **7UQ** (donations to organizations helping people in need, made from October 14, 2025) is recognized, both when typed and when importing your tax return.
- Fix: the cap on **donations at 75%** is €2,000 a year from 2025 income on, with at most €1,000 for donations made up to October 13, 2025. Vestora stopped at €1,000 and underestimated the tax reduction.

### 0.3.1
- New: in Settings, the **appearance** (System, Light, Dark) is one click away, and the text of the pop-up menus has the same size as the rest.
- New: an update opens in a **window with its release notes**, from the **Mises à jour** row or the menu **Vestora › Rechercher les mises à jour…**, even while the app is locked.
- **Simulator**: when the household of the year isn't filled in, the previous year's is used and flagged, instead of a zero income that underestimated the tax.
- Fix: the simulator and the dashboard ignored the reference incomes read from imported tax notices, unlike the Taxes screen (CEHR smoothing).
- Fix: when comparing a sale split over two years, carried-forward losses could be counted twice.
- Fix: importing a corrected tax notice again didn't always update the following year, and importing a tax return again lost the role chosen for an unknown box.
- **Hidden mode** fix: broker fees in dollars, and share counts in some messages, stayed visible.
- Fix: after restoring a backup, Settings still showed the previous stock and splits.
- Fix: the price check could compare an old vesting with a much later trading day.
- Removing a tax return box asks for confirmation.
- Twelve Data and update errors are shown in French.

### 0.3.0
- A **shared look** with my other apps (Navloom, Nuvora, Flux, Glypho): same buttons, windows, About box, menus and colors.
- **Color themes and font choice** in Settings: pick an accent color and any installed font, with a sample sentence underneath.
- Keyboard shortcuts are shown as keys (⌘ ,) in the sidebar.
- **Updates**: the sidebar row shows a dot when a new version exists, and **update notes** show in the language of the app.
- Errors and confirmations are shown as a banner or a short toast instead of a system box.

### 0.2.0
- **Before updating from 0.1**: use Settings › Backup › Sauvegarder maintenant (back up now), then import that archive on the first launch of 0.2.
- Vestora is rewritten with Tauri, Rust and React, with a new interface: sidebar, toolbar and three-column settings.
- New **timeline** of vestings, shares becoming sellable and sales, in either order.
- Your data is now encrypted on disk, opened with your password or Touch ID.
- Charts with axes, sale cards of equal size and a reorganized Taxes view.
- The window comes back with its size and position.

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

Requirements: macOS 26, the Xcode command line tools, [Rust](https://rustup.rs), [Node.js](https://nodejs.org) and [pnpm](https://pnpm.io).

```bash
git clone https://github.com/Aervorn/MacOS_Vestora.git
cd MacOS_Vestora
pnpm install
pnpm tauri dev     # run the app
cargo test         # run the tests
pnpm tauri build   # build the app
```

No Apple developer account is needed.

```
crates/vestora-core/        UI-free logic (tested): taxes, simulator, imports, backup
src-tauri/                  Tauri application: market data, news, files, keychain, menu bar
src/                        React interface
Design/                     icon layers, DMG background and the scripts that generate them
scripts/release.sh          builds a release: DMG, Tauri updates and appcast
swift/                      previous Swift version (0.1), kept for reference
```

Publishing with `scripts/release.sh` also needs [create-dmg](https://github.com/create-dmg/create-dmg), a signing certificate, a Tauri update key and Sparkle's `sign_update` tool.

## 🤝 Contributing & issues

Bug reports, ideas and pull requests are welcome!

- **Found a bug?** [Open an issue](https://github.com/Aervorn/MacOS_Vestora/issues/new) with your macOS version, what you did and what happened. A screenshot in **hidden mode** helps a lot, without revealing your figures.
- **A tax calculation that looks wrong?** Say which rule is involved and, if possible, the reference (BOFiP, article of the CGI): that's the most useful.
- **A pull request?** Keep it focused on one change, and make sure the tests pass (`cargo test`). Interface texts are in French.

## ⚠️ Disclaimer

Vestora is provided **“as is”, without any warranty**. Its calculations are estimates: they are neither tax advice, nor financial advice, nor a recommendation to buy or sell. Always check your tax returns against official documents, or with a professional. The author can't be held responsible for any data loss, calculation error or other damage.

Vestora isn't affiliated with any broker, any share issuer or Twelve Data. Their names are used only to describe how the app works.

## 📄 License

Vestora is released under the [MIT License](LICENSE).
