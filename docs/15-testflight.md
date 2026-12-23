# iPhone builds and TestFlight

The `iPhone` workflow in [`.github/workflows/ios.yml`](../.github/workflows/ios.yml) builds the app on a GitHub Mac runner, so nobody needs a Mac to know the iPhone code compiles.

| Job | When it runs | Needs |
|---|---|---|
| iPhone build | Every pull request that touches `ios/`, and pushes to `develop` and `main` | Nothing. It runs the IntuyeKit tests and builds for the Simulator without signing. |
| Sideload build | Pushes to `develop` and `main`, tags, and by hand | Nothing. It builds an unsigned `.ipa` you can install with a free Apple ID, as in [18-sideloading.md](18-sideloading.md). |
| TestFlight | When you start the workflow by hand with "Upload to TestFlight" ticked, or when a `v*` tag is pushed | The Apple account steps and GitHub settings below. Until `APPLE_BUNDLE_ID` exists the job is skipped. |

The build number is the workflow's run number, so every upload is higher than the last. The version is `MARKETING_VERSION` in `ios/project.yml`.

## One-time setup

Do these once, in this order. Only the account holder can do them.

1. **Apple Developer Program.** TestFlight needs a paid membership on your Apple account.
2. **Pick the bundle id.** It's permanent once an app uses it, so use a reverse domain you control, for example `com.yourname.intuye`.
3. **Register it.** In [Certificates, Identifiers and Profiles](https://developer.apple.com/account/resources/identifiers/list), add an App ID of type App with that bundle id, and turn on **Sign in with Apple** and **App Attest**.
4. **Create the app.** In [App Store Connect](https://appstoreconnect.apple.com/apps), add a new iOS app with that bundle id. The name has to be unique on the App Store, so have a second choice ready.
5. **Make an API key.** In App Store Connect, Users and Access, Integrations, App Store Connect API, generate a team key with **Admin** access. Admin lets Xcode create the signing certificate itself. Download the `.p8` file (it can only be downloaded once) and note the key ID and the issuer ID.
6. **Add the GitHub settings.** In the repository, Settings, Secrets and variables, Actions.

| Kind | Name | Value |
|---|---|---|
| Variable | `APPLE_TEAM_ID` | Your Team ID, from Membership details in the developer account |
| Variable | `APPLE_BUNDLE_ID` | The bundle id from step 2 |
| Variable | `API_BASE_URL` | The address of the backend the TestFlight build talks to |
| Secret | `APP_STORE_CONNECT_KEY_ID` | The key ID from step 5 |
| Secret | `APP_STORE_CONNECT_ISSUER_ID` | The issuer ID from step 5 |
| Secret | `APP_STORE_CONNECT_KEY` | The whole contents of the `.p8` file, including the BEGIN and END lines |

Secrets aren't shown to pull requests from forks, and only people with write access can start the workflow by hand.

## A backend for testers

A TestFlight build is a Release build, so it talks to `API_BASE_URL` and can't sign in without a backend it can reach.

| Option | `API_BASE_URL` | Good for |
|---|---|---|
| A hosted server with HTTPS | `https://api.yourdomain` | Anyone you invite |
| Your PC on the same Wi-Fi | `http://192.168.x.x:8000` (run the backend with `-BindHost 0.0.0.0`) | Testing on your own iPhone at home. The app allows plain HTTP only to local network addresses. |

Either way, set `APPLE_TEAM_ID` and `APPLE_BUNDLE_ID` in the backend's `.env` to the same values, since Sign in with Apple and App Attest check them. Start with `APP_ATTEST_MODE=report` and switch to `enforce` once a TestFlight install has registered. TestFlight builds always use the production App Attest environment, which the backend accepts.

## Uploading a build

1. In the repository, Actions, **iPhone**, Run workflow. Pick `develop` or `main` and tick **Upload to TestFlight**. A `v*` tag does the same at release time.
2. The build job runs first. The TestFlight job then archives, signs and uploads, which takes about 15 minutes.
3. App Store Connect processes the build, usually within half an hour, and emails you.
4. In App Store Connect, TestFlight, add yourself to an internal testing group. Install the TestFlight app on your iPhone and accept the invite.

Inviting people outside your team needs a short Beta App Review of the first build, plus the test details App Store Connect asks for.

The app declares that it uses only standard encryption (`ITSAppUsesNonExemptEncryption` is `false`), so builds don't stop at the export compliance question.

## If the TestFlight job fails

| Message | Fix |
|---|---|
| Missing settings | Add the variable or secret it names |
| No profiles for the bundle id were found | Check the App ID from step 3 exists under the same team as `APPLE_TEAM_ID` |
| Cloud signing permission error | The API key needs Admin access |
| No suitable application records were found | Create the app in App Store Connect (step 4) |
| The bundle version must be higher | Run the workflow again, since the run number goes up each time |
