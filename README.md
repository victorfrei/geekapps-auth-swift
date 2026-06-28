# GeekAppsAuth Swift SDK

Swift SDK for authenticating with GeekApps using SwiftUI. Supports iOS, macOS, and tvOS.

- **Authorization Code + PKCE** — for iOS/macOS apps via `ASWebAuthenticationSession`
- **Device Authorization Grant (RFC 8628)** — for tvOS and IoT devices without a browser

## Requirements

| Platform | Minimum |
|----------|---------|
| iOS      | 16.0    |
| macOS    | 13.0    |
| tvOS     | 16.0    |

## Installation

### Swift Package Manager

In Xcode: **File → Add Package Dependencies**

```
https://github.com/victorfrei/geekapps-auth-swift
```

Or add to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/victorfrei/geekapps-auth-swift", from: "1.0.0")
]
```

## Setup

Create a `GeekAppsAuthClient` and inject it as an environment object at the root of your app.

```swift
import SwiftUI
import GeekAppsAuth

@main
struct MyApp: App {
    let authClient = GeekAppsAuthClient(config: GeekAppsAuthConfig(
        issuer: URL(string: "https://auth.yourdomain.com")!,
        clientId: "your_client_id",
        redirectUri: URL(string: "myapp://callback")!,
        scopes: ["openid", "profile", "email"]
    ))

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(authClient)
        }
    }
}
```

> **Dashboard:** Enable **PKCE Mobile** under your Application → Mobile to allow custom URI scheme redirects. For tvOS, enable **Device Flow** under Application → TV / IoT.

---

## iOS / macOS — Authorization Code + PKCE

Use `GeekAppsSignInButton` or call `signInWithBrowser` directly.

### Ready-made button

```swift
import SwiftUI
import GeekAppsAuth

struct LoginView: View {
    @EnvironmentObject var authClient: GeekAppsAuthClient

    var body: some View {
        VStack(spacing: 20) {
            if let tokens = authClient.tokens {
                Text("Signed in")
                Text(tokens.accessToken)
                    .font(.caption)
                    .lineLimit(2)

                Button("Sign out") {
                    authClient.signOut()
                }
            } else {
                GeekAppsSignInButton(label: "Sign in with GeekApps")

                if let error = authClient.error {
                    Text(error.localizedDescription)
                        .foregroundStyle(.red)
                        .font(.caption)
                }
            }
        }
        .padding()
    }
}
```

### Manual call

```swift
let tokens = try await authClient.signInWithBrowser(presentingWindow: window)
print(tokens.accessToken)
```

### URL scheme setup

Register your redirect URI scheme in `Info.plist`:

```xml
<key>CFBundleURLTypes</key>
<array>
    <dict>
        <key>CFBundleURLSchemes</key>
        <array>
            <string>myapp</string>
        </array>
    </dict>
</array>
```

---

## tvOS — Device Authorization Grant

Use `GeekAppsDeviceFlowView` — it starts the flow, displays the `user_code`, and polls automatically.

```swift
import SwiftUI
import GeekAppsAuth

struct TVLoginView: View {
    @EnvironmentObject var authClient: GeekAppsAuthClient
    @State private var isAuthenticated = false

    var body: some View {
        if isAuthenticated {
            Text("Welcome!")
        } else {
            GeekAppsDeviceFlowView { tokens in
                // Called when the user approves on their phone/computer
                print("Access token:", tokens.accessToken)
                isAuthenticated = true
            }
        }
    }
}
```

The view handles all states automatically:
- Fetches `device_code` and `user_code` from the server
- Displays the `user_code` and `verification_uri` for the user to visit
- Polls `/oauth/device/token` at the server-specified interval
- Shows "Try again" on error or expiry

### Manual device flow

```swift
// 1. Request device_code
let response = try await authClient.startDeviceFlow()

// Show to the user
print("Visit:", response.verificationUri)
print("Code:", response.userCode)

// 2. Poll until authorized (or expired)
let tokens = try await authClient.pollDeviceToken(
    deviceCode: response.deviceCode,
    interval: TimeInterval(response.interval)
)
```

---

## Token refresh

```swift
guard let refreshToken = authClient.tokens?.refreshToken else { return }
let newTokens = try await authClient.refreshTokens(refreshToken: refreshToken)
```

## Sign out

```swift
authClient.signOut()
```

---

## GeekAppsAuthConfig

| Parameter     | Type     | Default                          | Description                        |
|---------------|----------|----------------------------------|------------------------------------|
| `issuer`      | `URL`    | —                                | Base URL of your GeekApps auth server |
| `clientId`    | `String` | —                                | Application client ID from the dashboard |
| `redirectUri` | `URL`    | —                                | Deeplink URI (e.g. `myapp://callback`) |
| `scopes`      | `[String]` | `["openid","profile","email"]` | OAuth scopes to request            |

## GeekAppsAuthClient — published properties

| Property    | Type                   | Description                        |
|-------------|------------------------|------------------------------------|
| `tokens`    | `TokenResponse?`       | Current tokens, `nil` if signed out |
| `isLoading` | `Bool`                 | `true` while a request is in flight |
| `error`     | `GeekAppsAuthError?`   | Last error, `nil` on success        |

## Error handling

All async methods throw `GeekAppsAuthError`:

| Case                  | Description                                  |
|-----------------------|----------------------------------------------|
| `.cancelled`          | User closed the browser                      |
| `.accessDenied`       | User denied the device request               |
| `.expiredToken`       | Device code expired before the user approved |
| `.authorizationPending` | Still waiting — handled automatically by `pollDeviceToken` |
| `.networkError(Error)` | Underlying network failure                  |
| `.serverError(String)` | Server returned an error message            |

---

## License

MIT
