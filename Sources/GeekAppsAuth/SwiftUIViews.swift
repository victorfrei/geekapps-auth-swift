import SwiftUI

#if canImport(AuthenticationServices)
import AuthenticationServices

// ─── SignInButton ─────────────────────────────────────────────────────────────

/// Botão pronto para iniciar o fluxo de login via browser (Authorization Code + PKCE).
/// Uso: coloque dentro de uma view que tenha @EnvironmentObject GeekAppsAuthClient.
@available(iOS 16.0, macOS 13.0, *)
public struct GeekAppsSignInButton: View {
    @EnvironmentObject private var authClient: GeekAppsAuthClient
    let label: String
    let prompt: GeekAppsAuthConfig.PromptMode?

    public init(label: String = "Entrar", prompt: GeekAppsAuthConfig.PromptMode? = nil) {
        self.label = label
        self.prompt = prompt
    }

    public var body: some View {
        Button(action: {
            Task { @MainActor in
                guard let window = UIApplication.shared.connectedScenes
                    .compactMap({ $0 as? UIWindowScene })
                    .first?.windows.first else { return }
                _ = try? await authClient.signInWithBrowser(presentingWindow: window, prompt: prompt)
            }
        }) {
            HStack {
                Image(systemName: "person.badge.key")
                Text(label)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .disabled(authClient.isLoading)
        .overlay {
            if authClient.isLoading {
                ProgressView()
            }
        }
    }
}
#endif

// ─── DeviceFlowView ───────────────────────────────────────────────────────────

/// View completa para TV/IoT: exibe o user_code e faz polling automático.
@available(iOS 16.0, macOS 13.0, tvOS 16.0, *)
public struct GeekAppsDeviceFlowView: View {
    @EnvironmentObject private var authClient: GeekAppsAuthClient
    @State private var deviceResponse: DeviceAuthorizationResponse?
    @State private var statusMessage: String = "Iniciando..."
    @State private var isPolling: Bool = false
    @State private var errorMessage: String?
    @State private var pollingTask: Task<Void, Never>?

    let onSuccess: (TokenResponse) -> Void

    public init(onSuccess: @escaping (TokenResponse) -> Void) {
        self.onSuccess = onSuccess
    }

    public var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "tv.and.hifispeaker.fill")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)

            if let response = deviceResponse {
                VStack(spacing: 8) {
                    Text("Acesse no seu celular ou computador:")
                        .font(.headline)

                    Text(response.verificationUri)
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    Divider()

                    Text("E digite o código:")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Text(response.userCode)
                        .font(.system(size: 48, design: .monospaced))
                        .bold()
                        .tracking(8)
                }

                if isPolling {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Aguardando autorização...")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                ProgressView()
                Text(statusMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let errorMessage {
                Text(errorMessage)
                    .foregroundStyle(.red)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)

                Button("Tentar novamente") {
                    start()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(32)
        .onAppear { start() }
        .onDisappear { pollingTask?.cancel() }
    }

    private func start() {
        errorMessage = nil
        deviceResponse = nil
        isPolling = false
        statusMessage = "Iniciando..."

        pollingTask?.cancel()
        pollingTask = Task { @MainActor in
            do {
                let response = try await authClient.startDeviceFlow()
                deviceResponse = response
                isPolling = true

                let tokens = try await authClient.pollDeviceToken(
                    deviceCode: response.deviceCode,
                    interval: TimeInterval(response.interval)
                )
                isPolling = false
                onSuccess(tokens)
            } catch GeekAppsAuthError.cancelled {
                isPolling = false
            } catch {
                isPolling = false
                errorMessage = error.localizedDescription
            }
        }
    }
}
