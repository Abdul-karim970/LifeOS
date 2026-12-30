# LifeOS 1.3.17

Local-first personal workspace for macOS and Windows. Fresh desktop installations start with an empty workspace. No user workspace, training records, datasets, or account credentials are distributed.

- Windows 10/11 x64: [Windows build and setup](windows/README.md). The Windows installer is built and smoke-tested by GitHub Actions.
- macOS 13+: build with the instructions below.
- Jupyter experiment logging: copy [lifeos_tracker.py](integrations/lifeos_tracker.py) into your notebook environment; it uses the local app data directory on Windows or macOS. See [Training History](TRAINING_HISTORY.md).

## macOS

A local macOS application containing the approved LifeOS V3 workspace with the final edge-to-edge canvas and collapsible navigation. AppKit provides the native window, menus, keyboard shortcuts, dialogs and durable application-data file; WebKit renders the existing interface.

## Build and run (macOS 13+)

Requires Xcode or the Apple Command Line Tools. No package download, Flutter SDK, Node, backend, account or network is needed to build once the Apple tools are installed.

1. Extract the ZIP.
2. Open Terminal in the extracted LifeOS-Mac directory.
3. Run `bash build.sh`.

The script builds the native executable for your Mac's architecture (Apple Silicon or Intel), creates and locally ad-hoc signs `build/LifeOS.app`, verifies its signature and opens it. Drag the built app into Applications if desired. Rebuild using the same bundle identifier to keep your local data.

The app is intended for personal local use, not App Store distribution; it is not Developer ID signed or notarized. The source was prepared in a Linux environment, where Apple's macOS SDK is unavailable. Actual compilation and native integration testing must take place on your Mac.

## Using LifeOS

- The canvas fills the content area from launch.
- The sidebar button or **Cmd+\** toggles navigation. **Cmd+K** reveals search.
- **Cmd+N** opens quick add; **Cmd+1** returns to Today.
- **Cmd+E** exports a JSON backup; **Cmd+I** restores a backup.
- The canvas, workspaces, groups, notes, dates, recurring tasks, and source-linked completion states retain V3's behaviour.
- Import your existing V3 data using Export backup in V3 and File → Restore Backup in LifeOS. Browser storage and desktop application storage are separate.
- Workspace data is stored in `~/Library/Application Support/LifeOS/workspace.json`. Use backups for portability. Future dated reminders schedule native macOS notifications after permission is granted. See the Reminders section below.

## Sources

- `Sources/main.swift` — AppKit window, WebKit host, local persistence, native dialogs and menu.
- `Resources/LifeOS.html` — editable, self-contained offline frontend.
- `Resources/Info.plist` — app bundle metadata.
- `Resources/Icon.png` — application icon.
- `build.sh` — local macOS build.


## Connect your existing ChatGPT Dot

1. Quit any previous LifeOS app, then rebuild using `bash build.sh` from this package.
2. Install the newly built app at `/Applications/LifeOS.app` if desired (replace the older app, keeping the same bundle identifier). Quit the old app first. Alternatively keep the newly built `build/LifeOS.app`.
3. Run `bash enable-dot.sh` (or pass the full path to the newly built app as an argument) to install the local CLI and enable the private queue. No API key.
4. Test on the Mac:

   ```bash
   "$HOME/Library/Application Support/LifeOS/bin/lifeos-dot" '{"op":"summary"}'
   ```

5. In ChatGPT's desktop app on this Mac, sign in to the same account as your mobile Dot. Connect your Mac to Dot and approve the local-computer access prompt. Account/workspace availability and access controls may vary; do not grant access unless you intend to allow Dot to work on this Mac.
6. Send the following message to Dot, from either mobile or desktop:

   > Use my connected Mac for LifeOS requests, not your cloud computer. Read ~/Library/Application Support/LifeOS/Dot/DOT-GUIDE.md and use ~/Library/Application Support/LifeOS/bin/lifeos-dot for all LifeOS read/write actions. Do not modify workspace.json directly. Remember this workflow for future LifeOS tasks. First run the summary command and show me the results.

7. Once Dot confirms it can reach the Mac and read the summary, ask it to add a task. Verify it appears inside LifeOS.

Your local data remains in Application Support. Dot may receive the specific data it retrieves to respond to your request; only authorize access you are comfortable sharing. The queue is opt-in, does not listen on a network port, and is processed while the app is running (the CLI attempts to open it if needed). The Mac needs to be awake and online for remote Dot requests. Local logic and the CLI protocol have been tested against fixtures; native macOS compilation and live Dot connectivity have not been verified from Linux.

See `Dot/DOT-GUIDE.md` for operations, examples, error handling and disabling integration.


## Native reminders — v1.2

- The macOS app uses UserNotifications to schedule a single alert with the default sound for each pending reminder with a valid future date/time. Changes saved by Dot use the same scheduler.
- Open **Reminders → Enable Notifications**, and allow LifeOS notifications when macOS asks. If blocked, open System Settings → Notifications → LifeOS; allow notifications and sounds. Select Alerts instead of banners if you want them to remain visible.
- Click **Reminders → Test Notification (5 seconds)** for a quick sound/banner test.
- Create a reminder two minutes in the future, then save. Confirm it arrives. Repeat with LifeOS closed after allowing a moment to schedule the notification. Expand the notification and use **Snooze 5 min** or **Dismiss**. Dismiss does not mark a reminder complete.
- Editing, completing, or deleting a reminder cancels obsolete notifications (including obsolete snoozes). Past reminders are not replayed at launch.
- Notifications depend on macOS permissions, Focus, sound settings, sleep and power state. They are not guaranteed to wake a sleeping/powered-off Mac, and the sound is the normal system notification sound, not a continuous alarm.
- All workspace data and reminder schedules stay local. App updates preserve the same bundle ID and workspace data directory. Re-read notification permission after replacing the app.

### Matching phone reminders via Dot

LifeOS local alerts are separate from ChatGPT scheduled phone notifications. They are NOT automatically synced. When you ask Dot to create a LifeOS reminder, also tell it to create a corresponding one-time ChatGPT scheduled task at the same date/time and timezone. Ask it to confirm both results separately. When changing or completing a LifeOS reminder, explicitly ask Dot to update/cancel the matching phone reminder as well. LifeOS changes made directly in the desktop app don't automatically create or update phone tasks. Enable mobile ChatGPT push notifications in settings and OS permissions.

### Upgrade from the Dot-enabled version

1. Export a workspace backup for safety, then quit the old app.
2. Extract this new package and run `bash build.sh` in the extracted directory.
3. If you use Applications, quit the just-built app, replace your old Applications/LifeOS.app with the new build/LifeOS.app, and run `bash enable-dot.sh /Applications/LifeOS.app`. If running from the build folder, use `bash enable-dot.sh "$PWD/build/LifeOS.app"`.
4. Open the upgraded app, grant notification permission and run the test notification. Ask Dot to reread the updated installed DOT-GUIDE.md before requesting phone reminders. The old workspace data is not copied or overwritten by the build.

The notification source has been prepared and structurally checked on Linux. Native Apple SDK compilation and notification behavior (including delivery when closed and snooze actions) must be verified on your Mac.
