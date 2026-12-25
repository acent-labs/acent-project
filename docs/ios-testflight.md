# iOS TestFlight upload

This document covers App Store Connect setup, GitHub Actions secrets, and how to ship `ACENTProjectiOS` (`com.acent.project.ios`, Team ID `88UAF8RKTZ`) to TestFlight.

The upload workflow is `.github/workflows/ios-testflight.yml`. It runs on the GitHub Actions `xcode-27` runner, which includes Xcode 27 or later and the iOS 27 SDK or later. Starting April 2027, App Store Connect requires iOS and iPadOS apps to be built with the iOS 27 SDK or later, included in Xcode 27 or later (`ITMS-90725`). Before archiving, the workflow prints `xcodebuild -version` and `xcrun --sdk iphoneos --show-sdk-version`, and fails if the active iOS SDK major version is below 27. It archives with `xcodebuild archive`, then uploads with `xcodebuild -exportArchive` using `iOS/ExportOptions.plist` (`method = app-store-connect`, `destination = upload`). A required reviewer on the GitHub environment `acent-project-ios-testflight` must approve the run before App Store Connect credentials are used.

The first TestFlight build cannot be uploaded until the App Store Connect app record and API key exist. Do not put a placeholder `https://testflight.apple.com/join/...` URL in the README until Apple approves External Testing and issues the real public link.

## App Store Connect setup

1. Sign in to [Apple Developer](https://developer.apple.com/account) as a member of team `88UAF8RKTZ`.
2. Open **Certificates, Identifiers & Profiles → Identifiers** and register an App ID:
   - Platform: iOS
   - Bundle ID: Explicit, `com.acent.project.ios`
   - Capabilities: none beyond the default App ID unless a later iOS feature needs them
3. Sign in to [App Store Connect](https://appstoreconnect.apple.com) with an Account Holder, Admin, or App Manager account.
4. Create the app record:
   - **My Apps → + → New App**
   - Platforms: iOS
   - Name: `ACENT Project`
   - Primary language: Korean or English
   - Bundle ID: `com.acent.project.ios`
   - SKU: a unique value such as `acent-project-ios`
   - User Access: Full Access
5. Create an App Store Connect API key:
   - **Users and Access → Integrations → App Store Connect API → Team Keys**
   - Click **Generate API Key** (or **+**)
   - Name: `ACENT Project iOS TestFlight`
   - Access: **App Manager** or **Admin**
   - Download the `.p8` file immediately. Apple shows it only once.
   - Copy the **Key ID** and **Issuer ID**. The Issuer ID is the UUID at the top of the Keys page.

Keep the `.p8` file, Key ID, and Issuer ID out of git, issues, and chat logs.

Automatic signing uses this API key. The workflow passes `-allowProvisioningUpdates`, `-authenticationKeyPath`, `-authenticationKeyID`, and `-authenticationKeyIssuerID` so the runner can create or download the Apple Distribution certificate and App Store provisioning profile for `com.acent.project.ios`.

## GitHub repository setup

A repository admin must create the environment and secrets before the first upload.

1. Open **Settings → Environments → New environment**.
2. Name the environment exactly `acent-project-ios-testflight`.
3. Enable **Required reviewers** and add the person who must approve TestFlight uploads.
4. Optionally restrict deployment branches to `main` and tags matching `ios-v*`.
5. Add these three **environment secrets** (not repository variables):

| Secret | Value |
|---|---|
| `APP_STORE_CONNECT_API_KEY_P8` | Full contents of the downloaded `.p8` file, including the `BEGIN PRIVATE KEY` and `END PRIVATE KEY` lines |
| `APP_STORE_CONNECT_API_KEY_ID` | Key ID from App Store Connect |
| `APP_STORE_CONNECT_API_ISSUER_ID` | Issuer ID UUID from App Store Connect |

If any of these secrets is missing, the workflow fails with the secret name and a pointer to this document. Secret values are never printed. The temporary `.p8` file is deleted in an `if: always()` step.

## Run the workflow

Use either trigger:

- **Actions → iOS TestFlight → Run workflow** on `main`. Optional inputs:
  - `marketing_version`: defaults to `CFBundleShortVersionString` in `Resources/Info.plist`
  - `build_number`: defaults to `github.run_number`
- Push a tag named `ios-v*` (for example `ios-v0.11.152`). Tag runs use the same defaults.

The job waits on `acent-project-ios-testflight`. A required reviewer opens the run and clicks **Review deployments → Approve and deploy**. After approval, the `xcode-27` runner checks that Xcode 27+ and the iOS 27+ SDK are active, archives `ACENTProjectiOS`, and uploads the build to App Store Connect.

Each upload needs a unique `CFBundleVersion`. If App Store Connect rejects a duplicate build number, rerun with a higher `build_number`.

## Approve the upload and enable the public TestFlight link

1. In App Store Connect, open **ACENT Project → TestFlight**. Processing usually takes several minutes.
2. Answer export compliance if asked. `iOS/ACENTProjectiOS/Info.plist` sets `ITSAppUsesNonExemptEncryption` to `false`.
3. Internal testers on the App Store Connect team can install the build after processing.
4. For a public invite:
   - Create an **External Testing** group
   - Add the processed build
   - Fill in Test Information (beta description, contact, privacy policy URL)
   - Submit the build for **Beta App Review**
5. After Apple approves the build, open the external group, enable **Public Link**, and copy the URL. It looks like `https://testflight.apple.com/join/` followed by Apple’s invite code.
6. Update the **iOS (TestFlight)** section in `README.md` and `README.ko.md` with that real URL. Do not invent a join code.

## 한국어 요약

- 대상 앱은 `ACENTProjectiOS`, Bundle ID `com.acent.project.ios`, Team ID `88UAF8RKTZ`이다.
- App Store Connect에 같은 Bundle ID로 앱 레코드를 만들고, **App Manager** 또는 **Admin** 역할의 API Key(`.p8`, Key ID, Issuer ID)를 발급한다.
- GitHub 환경 이름은 `acent-project-ios-testflight`이며, 필수 검토자를 지정한다. 시크릿은 `APP_STORE_CONNECT_API_KEY_P8`, `APP_STORE_CONNECT_API_KEY_ID`, `APP_STORE_CONNECT_API_ISSUER_ID` 세 개다.
- 업로드 워크플로는 GitHub Actions `xcode-27` 러너에서 실행한다. 2027년 4월부터 App Store Connect는 Xcode 27 이상에 포함된 iOS 27 SDK 이상으로 빌드한 iOS·iPadOS 앱만 받는다(`ITMS-90725`). 아카이브 전에 활성 SDK major가 27 미만이면 실패한다.
- **Actions → iOS TestFlight**에서 수동 실행하거나 `ios-v*` 태그를 푸시한다. 검토자가 승인한 뒤에만 App Store Connect로 업로드한다.
- 외부 테스트 공개 링크(`https://testflight.apple.com/join/...`)는 Apple Beta App Review가 첫 빌드를 승인한 뒤에만 README에 넣는다. 가짜 링크를 만들지 않는다.
