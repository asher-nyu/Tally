# Tally release materials

The App Store copy and public support pages in this folder describe Tally’s implemented file, schedule, and reminder behavior. The confirmed price is **Free** and the support address is **asherbloom@nyu.edu**.

## App Store copy

[AppStoreMetadata.json](AppStoreMetadata.json) contains the English name, subtitle, description, keywords, category, copyright, support contact, and review notes. It is a readable content draft, not an App Store Connect API request.

| Field | Draft | Length |
| --- | --- | ---: |
| Name | Tally: Cash Flow | 16 / 30 characters |
| Subtitle | Income, expenses & reminders | 28 / 30 characters |
| Description | Full text in the JSON file | 1,449 / 4,000 characters |
| Keywords | Search terms in the JSON file | 85 / 100 bytes |

The support URL is [tally.asher-nyu.com](https://tally.asher-nyu.com/) and the privacy URL is [tally.asher-nyu.com/privacy](https://tally.asher-nyu.com/privacy). The legacy `/privacy.html` address redirects to `/privacy`; both addresses open the same policy. The review phone number is entered privately in App Store Connect and is intentionally omitted from these project files. No review credentials are required by the app. App Store availability, age-rating answers, and submission status are managed separately.

Apple documents the name and subtitle limits under [App information](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information/) and the description, keyword, and review-contact requirements under [Platform version information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/).

## Public support pages

The static site lives in [website](website). Its authored public files are:

- [Support](website/dist/index.html)
- [Privacy Policy](website/dist/privacy.html)
- [Shared styles](website/dist/styles.css)
- [Automatic copyright year](website/dist/copyright.js)

Both pages use relative links and an embedded favicon derived from Tally’s current icon layers. A small local script updates only the copyright year from the visitor’s device date. Tally’s page code includes no advertising, analytics, external font requests, or contact forms. System light and dark appearance is automatic. Their privacy text covers user-chosen file storage, iCloud and other providers, local reminder information, external websites, voluntary support email, Apple-managed diagnostics, and hosting cookies and connection information.

Vercel hosts the static site at `tally.asher-nyu.com`. [website/vercel.json](website/vercel.json) publishes `website/dist` with clean URLs, which redirect `/privacy.html` to `/privacy`. A September 29, 2026 verification confirmed that support and privacy return their expected pages over HTTPS, the redirect succeeds, and both deployed pages, the stylesheet, and the copyright script exactly match their local source files. App Store drafts, sound provenance notes, and local audio previews are outside the published directory.

## Checks performed

- Parsed both HTML pages and verified their relative page and asset references.
- Checked name, subtitle, description, and keyword lengths against App Store field limits.
- Rendered both pages with headless Chrome at 320, 390, 768, and 1,440 pixels in light and dark appearance; none had horizontal overflow.
- Checked 200% text enlargement at a 640-pixel viewport on both pages.
- Checked keyboard access to the visible skip link and native FAQ disclosure control.
- Verified the exact copyright notice on both pages with simulated device dates in 2026 and 2027.
- Visually inspected the phone support and privacy pages and desktop support page.
- Compared the public privacy text with the in-app Privacy & Support screen; their substantive disclosures agree.

These checks cover the public pages. They do not assert physical-device iCloud validation, a complete accessibility audit, or App Review approval.

## Mac update 1.0.5

Version **1.0.5 (26)** quits Tally when the final Mac window closes. An open
file, Settings, or Privacy & Support window keeps the app running. The next
launch follows the saved launch preference, including the last used file.
Automatic quit finishes pending reminder updates, background scheduling, and
file-bookmark work through the native termination flow. Opening another window
while that work finishes cancels the automatic quit.

The Mac version was submitted on October 12, 2026 and showed **Waiting for Review**,
with automatic release after approval. The What’s New wording is unchanged:
“Bug fixes and improvements.” iPhone and iPad remain on version 1.0.4.
[SubmissionReceipt.json](Updates/1.0.5/SubmissionReceipt.json) records the review
submission and its App Store Connect link.

All **259 Mac unit tests across 19 suites** and **10 Mac window-lifecycle UI tests**
passed. The interface tests cover final-window quit, multiple files, Settings,
Privacy & Support, cancelling the file browser, launch preferences, and an edit
saved immediately before closing the final window. Eight new unit regressions
cover queued reminder additions/removals, background and bookmark completion,
duplicate quit requests, and reopening a window while quit is pending. The iOS
Simulator build passed without installing or booting a simulator.
[Verification.json](Updates/1.0.5/Verification.json) records tests, source matching,
package verification, and upload evidence. The nine product screenshots remain
unchanged.

Development and test apps were removed after submission. The original App Store
installation, version 1.0.4 (25), remains intact and was restored to its previous
running state. Release packages, verified compressed archives, debug symbols,
and test evidence are retained.
[InstallationCleanupVerification.json](Updates/1.0.5/InstallationCleanupVerification.json)
records the final filesystem, Spotlight, application-lookup, and signature checks.

## iPhone, iPad, and Mac update 1.0.4

Version **1.0.4 (25)** uses “Get reminders for scheduled income and expenses.”
in the notification permission banner. Related permission, privacy, empty-state,
validation, editor, and undo wording consistently covers income and expenses.
The App Store descriptions and public privacy page use the same distinction.
Expense-specific payment wording remains appropriate to expenses.

Both the iOS/iPadOS and macOS versions were submitted on October 9, 2026 and
showed **Waiting for Review**, with automatic release after approval. The
What’s New wording is unchanged: “Bug fixes and improvements.”
[SubmissionReceipt.json](Updates/1.0.4/SubmissionReceipt.json) records both
submissions and their App Store Connect links.

All **251 Mac unit tests across 18 suites** passed. Six focused interface cases
passed on each of Mac, iPhone 18 Pro Max, and iPad Air 13-inch, covering the new
copy at standard and largest text sizes, privacy, income and expense totals,
and reminder validation, persistence, cancellation, and disabling.
Xcode did not finalize the iPad result bundle after its complete six-case suite
passed; the full pass log and separate visual captures are retained.
[Verification.json](Updates/1.0.4/Verification.json) records the checks,
production source review, package signatures, iCloud entitlements, and uploads.
[VisualVerificationReport.json](Updates/1.0.4/VisualVerificationReport.json)
records the interface results and private fictional QA captures. The nine
product screenshots are unchanged.

Development and test installations were removed after submission. The App Store
installation remains intact, and release packages, compressed archives, symbols,
and verification evidence are retained.
[InstallationCleanupVerification.json](Updates/1.0.4/InstallationCleanupVerification.json)
records the final application lookup and receipt/signature checks.

## iPhone and iPad update 1.0.2

Version **1.0.2 (23)** makes the filename plain text on iPhone and iPad. Rename and
Share are available in the … menu alongside Settings and Privacy & Support.
Renaming uses the native document browser and preserves the `.tally` extension.

Version **1.0.2 (23)** was submitted on October 3, 2026 at 11:05 AM Eastern Time
and showed **Waiting for Review**, with automatic release after approval. The
What’s New wording is unchanged: “Bug fixes and improvements.”

The final iPhone and iPad simulator runs passed 376 cases on each device. All 251
Mac unit tests passed. The App Store package passed signature and production
iCloud entitlement checks. [Verification.json](Updates/1.0.2/Verification.json)
records the build and checks; [SubmissionReceipt.json](Updates/1.0.2/SubmissionReceipt.json)
records the submission. Verification of the approved App Store installation on
the user’s physical device remains pending.

## Initial submission, build 21

Version **1.0 (21)** was submitted for iOS/iPadOS and macOS on September 29, 2026.
At submission, both platforms showed **Waiting for Review**, with automatic release after
approval. The previous build 18 submissions were removed by the developer before
review. [Submission.md](Submission.md) and [SubmissionReceipt.json](SubmissionReceipt.json)
record those initial submissions and their verification.

Settings provides a per-device launch choice, with **Open last
used file** selected by default and **Show file browser** available as an alternative.
Use Tally → Settings or Command–Comma on Mac; use the … menu in the browser or
an open file on iPhone and iPad. The saved system bookmark follows the file when
its provider supports it; if the file cannot be opened, Tally shows the browser.
[LaunchSettingsVerification.json](LaunchSettingsVerification.json) records the
launch, Settings, and platform validation.

The submitted sound palette has six choices, in this order:
**Ripple** (default), **Pebble**, **Glow**, **Lift**, **Signal**, and **None**.
Ripple retains its original audio; the four other audible options have been
redesigned. Original audio previews are available in
[Sound Previews](Original%20Sound%20Previews/Preview.html).

Existing files and cached reminders remain readable. Retained sound identifiers
map to the new palette; retired choices and missing sound settings use Ripple.
The migration applies when a file or reminder cache is decoded, and pending
notifications are refreshed to use the current audio resources.

[SoundPaletteVerification.json](SoundPaletteVerification.json) records the local
build, sound resource checks, and regression tests for the palette and repeated
preview selection.

`Product Assets/Product Screenshots/Tally-iPhone-03.png` and its matching release
copy in `Release/App Store Screenshots/iPhone/` were recaptured from Release build
21 with Ripple selected. [ProductScreenshotVerification.json](ProductScreenshotVerification.json)
records the fictional scenario, native image dimensions, and capture checks.
The replacement was uploaded and visually verified in App Store Connect before
the iOS submission. The other eight screenshots remain unchanged.

For a future App Store update, reuse this exact What’s New wording:

> Bug fixes and improvements.

Apple does not provide this field for the initial version 1.0.

Unchanged verification reports for builds 17 and 18, along with the original
build 18 submission records, are preserved beside their Xcode archives at
`~/Library/Developer/Xcode/Archives/2026-09-27/Tally Build Verification/`.
Build 21 archives, signed exports, upload logs, verification, and submission
evidence are preserved under `~/Library/Developer/Xcode/Archives/2026-09-29/`.

## Sound provenance

[ToneLibraryRights.md](ToneLibraryRights.md) records the review of the early copied system recordings and their replacement with original synthesized audio before build 18 was submitted. The current default is **Ripple**, with four other original sounds and a silent option. [Design/SoundSources.md](../Design/SoundSources.md) documents the generation process, bundled resources, compatibility, and validation.

Copyright © 2026 Asher Bloom. All rights reserved.
