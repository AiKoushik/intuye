# Try Intuye on your iPhone without TestFlight

TestFlight needs the paid Apple Developer Program. Until then you can install Intuye on your own iPhone with a free Apple ID and [Sideloadly](https://sideloadly.io), and point it at the backend on your computer. Everything runs on your phone and your PC, and nothing goes through a hosted server.

A free Apple ID signs apps for 7 days at a time, so you reinstall (or let Sideloadly refresh) once a week. Your data stays on the backend, so nothing is lost when you do.

## What you need

* An iPhone on iOS 26 or later, on the same Wi-Fi as your computer
* A Windows PC or a Mac with Sideloadly. On Windows, install iTunes and iCloud from Apple's website (not the Microsoft Store versions), because Sideloadly needs their device drivers
* An Apple ID. A separate one just for this is a good idea, since Sideloadly signs in with it
* The backend set up once with `scripts/run-backend.ps1` (or `scripts/run-backend.sh` on a Mac), as in the README

## 1. Get the app

Every push to `develop` builds an unsigned copy of the app on GitHub.

1. Open the repository on GitHub, then **Actions**, then the **iPhone** workflow.
2. Open the newest run on `develop` that has a green **Sideload build**. You can also start one with **Run workflow**.
3. Under **Artifacts**, download **Intuye-unsigned-ipa** and unzip it. Inside is `Intuye-unsigned.ipa`.

## 2. Install it with Sideloadly

1. Connect the iPhone with a cable and tap **Trust** on the phone if it asks.
2. Open Sideloadly, drag `Intuye-unsigned.ipa` onto it, type your Apple ID and press **Start**. Enter the code Apple sends if it asks for one.
3. On the iPhone, open **Settings**, **General**, **VPN & Device Management**, tap your Apple ID under Developer App and choose **Trust**.
4. The first time, iOS asks you to turn on **Developer Mode** in **Settings**, **Privacy & Security**. The phone restarts, and then Intuye opens.

## 3. Start the backend for your phone

On Windows, from the repository folder

```powershell
.\scripts\run-backend.ps1 -Phone
```

On a Mac

```bash
scripts/run-backend.sh --phone
```

`-Phone` makes the backend reachable on your Wi-Fi, turns on test sign-in and prints the address to type into the app, something like `192.168.1.20:8000`. If Windows asks, allow Python on **private networks**.

## 4. Connect the app

1. Open Intuye. At the bottom it says it can't reach the built-in server. Tap **Change**.
2. Type the address the backend printed and tap **Save**. Intuye checks it can reach your computer first.
3. Close Intuye (swipe it away) and open it again. Allow **Local Network** when iOS asks.
4. Go through the welcome screens. At the end, type your name under **Test sign-in** and tap **Go**.

You can change the server later in **Settings**, under About. Switching servers signs you out, because each server has its own accounts.

## What's different in a sideloaded build

| Feature | Sideloaded | TestFlight or App Store |
|---|---|---|
| Sign in | Test sign-in with a name, only on your own development server | Sign in with Apple |
| App Attest | Off (a free Apple ID can't use it), so the backend runs with `APP_ATTEST_MODE=off` | On |
| How long it lasts | 7 days, then reinstall or refresh in Sideloadly | 90 days per TestFlight build |
| Widgets and controls | Installed, but a free Apple ID can't make the shared app group, so the Today widget shows "Open Intuye" and the Capture toggle always reads Off. Talk and Review still work | Show your numbers |
| App IDs | Two (the app and its widget extension). A free Apple ID gets three a week | Not limited |
| Everything else | The same | The same |

Test sign-in and `APP_ATTEST_MODE=off` are refused when `ENV=production`, so a real server can't be opened up this way by mistake.

## If something goes wrong

| What you see | What to do |
|---|---|
| "Couldn't reach" when saving the address | Check the backend window is still running, the phone and PC are on the same Wi-Fi (not a guest network), and Python is allowed through the firewall on private networks |
| "Untrusted Developer" | Trust your Apple ID in **VPN & Device Management** (step 2.3) |
| The app closes straight away after a week | The 7 days are up. Reinstall the same `.ipa` with Sideloadly; your data is on the backend |
| Sideloadly says you've reached the App ID limit | A free Apple ID can register 10 app IDs a week. Wait, or use the same bundle ID each time |
| No Test sign-in at the end of onboarding | The backend isn't running with `-Phone`, or the app is still pointed at another server |
