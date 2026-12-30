# LifeOS for Windows — v1.3.17

Windows 10/11 desktop port of the latest LifeOS 1.3.17 workspace and Training History. The original canvas, drag connections, projects, tasks, notes, calendar, groups, and backup format are retained. Fresh installations begin with an empty workspace; no owner's personal data or account credentials are included.

## Build on Windows
1. Install Node.js LTS (https://nodejs.org/).
2. Extract the whole ZIP to a normal folder.
3. Double-click **build.bat**. Internet access is required to install Electron and the build dependencies.
4. Open the generated **dist/LifeOS-Setup-1.3.17-x64.exe** installer. This is an unsigned personal-use build; Windows may display a publisher warning. Only install a build from source you trust.

Alternatively run `npm ci` and `npm run build` from the project folder. Run `npm start` to test the application before building.

## Data and notifications
- Data: `%APPDATA%\LifeOS\workspace.json`. Installing updates with the same application ID will preserve the data directory. Use File → Export Backup for a portable backup. File → Restore Backup accepts LifeOS JSON exports from macOS.
- Close the window to keep LifeOS running in the system tray. Double-click the tray icon to reopen it. To stop it completely, select Quit LifeOS from the tray.
- Reminders → Test Notification checks Windows notifications. Make sure Notifications and sounds are enabled in Windows Settings, and Do Not Disturb is off.
- Reminders use a notification and default system sound. They work when the window is closed **while LifeOS remains running in the tray**. They will not fire while the PC is off or the app is fully quit. Enable Reminders → Start LifeOS at sign-in if desired. They are not continuous alarms and do not wake a sleeping PC.
- For Dot, use the Dot menu to enable the local command bridge. Then read the generated `%APPDATA%\LifeOS\Dot\DOT-GUIDE.md`. Use the friend's own ChatGPT account and connected PC, not the original owner's account. Phone reminders are separate ChatGPT scheduled tasks.

## Training History
- Includes the same latest shared frontend, dataset deletion and Recently Deleted restoration.
- Save-to-LifeOS import queue: `%APPDATA%\LifeOS\TrainingInbox`. The sender writes a UUID-named JSON file atomically. Invalid files are moved to `Rejected`; a valid import is acknowledged only after workspace data is saved.

## Verification
The Windows build workflow installs the unsigned x64 NSIS installer on a Windows runner and checks clean first launch, persistence, and Training History import. Actual audible notifications, Windows SmartScreen and live Dot connectivity still require physical-PC confirmation.
