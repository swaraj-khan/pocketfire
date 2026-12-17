# Releasing to TestFlight

Pocketfire uploads to TestFlight from GitHub Actions ([`.github/workflows/testflight.yml`](.github/workflows/testflight.yml)).
Push a version tag and, about 20 minutes later, the build is on testers' iPhones.

```sh
git tag v0.2.0
git push origin v0.2.0
```

The tag sets the version (`0.2.0`), and the workflow run number sets the build number, so every upload is unique.
You can also start an upload by hand: **Actions ▸ TestFlight ▸ Run workflow**. That keeps the version from `project.yml`.

## One-time setup

You need a paid Apple Developer Program membership and the **Admin** role in App Store Connect.

### 1. Create the app in App Store Connect

1. Go to [App Store Connect ▸ Apps](https://appstoreconnect.apple.com/apps) and click **+ ▸ New App**.
2. Platform **iOS**, name **Pocketfire** (or any free name), primary language **English**.
3. **Bundle ID:** pick the one from `POCKETFIRE_BUNDLE_ID` in `Config/Signing.xcconfig` (`com.swarajkhan.pocketfire`).
   If it isn't in the list, register it at [Certificates, IDs & Profiles ▸ Identifiers](https://developer.apple.com/account/resources/identifiers/list)
   first, or build once to your iPhone from Xcode, which registers it for you.
4. **SKU:** anything, e.g. `pocketfire`.

### 2. Create an App Store Connect API key

1. Go to [Users and Access ▸ Integrations ▸ App Store Connect API](https://appstoreconnect.apple.com/access/integrations/api).
2. Under **Team Keys**, click **+**, name it `GitHub Actions` and choose the **Admin** role.
   Admin is required because the workflow lets Xcode create the distribution certificate for you (cloud signing).
3. Download the `AuthKey_XXXXXXXXXX.p8` file. **You can only download it once.**
4. Note the **Key ID** (in the table) and the **Issuer ID** (above the table).

### 3. Add the GitHub secrets

In the repository, open **Settings ▸ Secrets and variables ▸ Actions ▸ New repository secret** and add:

| Secret | Value |
|---|---|
| `APP_STORE_CONNECT_KEY_ID` | The Key ID, e.g. `2X9R4HXF34` |
| `APP_STORE_CONNECT_ISSUER_ID` | The Issuer ID, a UUID |
| `APP_STORE_CONNECT_KEY_P8` | The whole contents of the `.p8` file, including the `-----BEGIN PRIVATE KEY-----` lines |
| `DEVELOPMENT_TEAM` | Your 10-character team ID ([Membership details](https://developer.apple.com/account#MembershipDetailsCard)) |

Or from the terminal with the GitHub CLI:

```sh
gh secret set APP_STORE_CONNECT_KEY_ID --body "2X9R4HXF34"
gh secret set APP_STORE_CONNECT_ISSUER_ID --body "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
gh secret set APP_STORE_CONNECT_KEY_P8 < ~/Downloads/AuthKey_2X9R4HXF34.p8
gh secret set DEVELOPMENT_TEAM --body "ABCDE12345"
```

### 4. Invite testers

After the first build finishes processing:

- **Internal testers** (up to 100 people on your App Store Connect team) can install it right away.
  Open the app ▸ **TestFlight ▸ Internal Testing ▸ +** and add them.
- **External testers** (anyone, up to 10,000) need a short Beta App Review for the first build of each version.
  Create a group under **External Testing**, add the build, and turn on a **public link** to share with anyone.

Testers install the **TestFlight** app from the App Store and open your invite or public link.

## Troubleshooting

- **"Missing secret"**: a secret from step 3 isn't set, or its name is misspelled.
- **"No profiles for … were found"**: the API key isn't Admin, or the bundle ID isn't registered to your team.
- **"The bundle version must be higher"**: an earlier upload used a bigger build number. Bump it with a manual run,
  or change the `build=` line in the workflow to add an offset.
- **"Invalid Bundle … increased-memory-limit"**: open the identifier in Certificates, IDs & Profiles and enable
  **Increased Memory Limit**. Xcode normally does this automatically.
- **"… continued-processing.gpu" / Background GPU Access**: Translate Screen asks for background GPU time.
  Enable **Background GPU Access** on the identifier the same way. Xcode normally does this automatically too.
