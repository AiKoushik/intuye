import AuthenticationServices
import IntuyeKit
import SwiftUI

/// Welcome → which variety → rough level → Sign in with Apple. Permissions are asked later, in context.
/// The language, its varieties and the sample sentence come from the server's language pack.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0
    @State private var dialect = ""
    @State private var level = 0
    @State private var nonce = Nonce.random()
    @State private var error: String?
    @State private var busy = false
    /// What the server says about itself: nil while checking, .some(nil) when it can't be reached.
    @State private var about: AboutDTO??
    @State private var showServer = false
    @State private var testName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            Spacer(minLength: Space.xl)
            switch step {
            case 0: welcome
            case 1: dialectStep
            default: levelAndSignIn
            }
            Spacer()
            if let error { ErrorBanner(message: error) }
            serverRow
        }
        .padding(.horizontal, Space.margin)
        .padding(.bottom, Space.l)
        .background(LC.Color.canvas)
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : Motion.spring, value: step)
        .task { about = .some(await APIClient.about(at: model.api.baseURL)) }
        .sheet(isPresented: $showServer) { ServerSheet().presentationDetents([.medium]) }
    }

    /// Which server this is, and a way to change it. Quiet unless the server can't be reached or isn't the built-in one.
    @ViewBuilder private var serverRow: some View {
        let unreachable = about == .some(nil)
        if unreachable || ServerConfig.isCustom {
            Button { showServer = true } label: {
                HStack(spacing: Space.s) {
                    Image(systemName: unreachable ? "exclamationmark.triangle" : "server.rack")
                    Text(unreachable ? "Can't reach \(ServerConfig.label(model.api.baseURL))" : ServerConfig.label(model.api.baseURL))
                    Spacer()
                    Text("Change").foregroundStyle(LC.Color.accent)
                }
                .font(.lcCaption)
                .foregroundStyle(unreachable ? LC.Color.danger : LC.Color.textSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(unreachable ? "Can't reach the server. Change server" : "Server \(ServerConfig.label(model.api.baseURL)). Change")
        } else {
            Button("Server") { showServer = true }.font(.lcCaption).foregroundStyle(LC.Color.textTertiary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Intuye").font(.headline).foregroundStyle(LC.Color.accent)
                Text("in-TOO-yeh: “sense it”. \(model.lang.name) in your own words.").font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
            }
            .accessibilityElement(children: .combine)
            Text("Say it your way.").font(.lcDisplay)
            Text("Speak English, \(model.lang.name) or a mix. Get \(model.lang.name) back that stays close to what you said.")
                .font(.lcBody).foregroundStyle(LC.Color.textSecondary)
            if let pairs = model.lang.ui?.examplePairs, !pairs.isEmpty {
                InterlinearLine(pairs: pairs).lcCard()
                Text("Tap a word to see its partner.").font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
            }
            VStack(alignment: .leading, spacing: Space.m) {
                promise(.sea, "text.bubble", "Say anything, in any mix", "English, \(model.lang.name) or both at once")
                promise(.sage, "calendar", "Get ready for what's coming up", "The dentist, a meeting, dinner with friends")
                promise(.sand, "rectangle.stack", "Keep 5 to 10 words a day", "Picked from what you actually say")
            }
            .padding(.top, Space.s)
            Button("Continue") { step = 1 }.buttonStyle(.lcPrimary).padding(.top, Space.l)
        }
    }

    private var dialectStep: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("Which \(model.lang.name)?").font(.lcDisplay)
            if let note = model.lang.ui?.varietyNote {
                Text(note).font(.lcBody).foregroundStyle(LC.Color.textSecondary)
            }
            ForEach(model.lang.varieties) { v in
                choice(v.label, selected: (dialect.isEmpty ? model.lang.defaultVariety : dialect) == v.code) { dialect = v.code }
            }
            Button("Continue") { step = 2 }.buttonStyle(.lcPrimary).padding(.top, Space.l)
        }
    }

    private var levelAndSignIn: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("Where are you now?").font(.lcDisplay)
            ForEach([(0, "Just starting"), (2, "I get by"), (4, "I can hold a conversation")], id: \.0) { value, name in
                choice(name, selected: level == value) { level = value }
            }
            SignInWithAppleButton(.continue) { request in
                nonce = Nonce.random()
                request.requestedScopes = [.fullName]
                request.nonce = Nonce.sha256(nonce)
            } onCompletion: { result in
                Task { await handle(result) }
            }
            .signInWithAppleButtonStyle(.black)
            .frame(height: 52)
            .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .disabled(busy)
            .padding(.top, Space.l)
            Text("We never see your Apple ID password. Audio stays on your iPhone.")
                .font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
            if case .some(.some(let a)) = about, a.testSignIn == true { testSignIn }
            Link("Privacy policy", destination: model.api.privacyURL).font(.lcCaption)
        }
    }

    /// Your own development server offers a name-only sign-in, for sideloaded builds that can't use Sign in with Apple.
    private var testSignIn: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Test sign-in").font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
            HStack(spacing: Space.s) {
                TextField("Your name", text: $testName)
                    .textContentType(.givenName).submitLabel(.go).onSubmit { Task { await signInForTesting() } }
                    .padding(.horizontal, Space.m).frame(height: 44)
                    .background(LC.Color.surface, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(LC.Color.hairline, lineWidth: 1))
                Button("Go") { Task { await signInForTesting() } }.buttonStyle(.lcSubtle).frame(minWidth: 72).fixedSize()
                    .disabled(busy || testName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(.top, Space.s)
    }

    private func signInForTesting() async {
        let name = testName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        busy = true; defer { busy = false }
        do {
            try await model.api.testSignIn(name: name)
            await finishSignIn()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Saves the choices from onboarding once there's a session, whichever way you signed in.
    private func finishSignIn() async {
        _ = try? await model.api.updateSettings(["dialect": dialect.isEmpty ? model.lang.defaultVariety : dialect])
        _ = try? await model.api.updateLevel(level)
        if level == 0 { UserDefaults.standard.set(0.75, forKey: "voice.rate") }  // beginners start slower (docs/research/ux)
        await model.didSignIn()
        model.selectedTab = .say
    }

    private func choice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.lcBody).foregroundStyle(LC.Color.textPrimary)
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? LC.Color.accent : LC.Color.borderStrong)
            }
            .lcCard()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func handle(_ result: Result<ASAuthorization, Error>) async {
        busy = true; defer { busy = false }
        switch result {
        case .failure(let e):
            if (e as? ASAuthorizationError)?.code != .canceled { error = "Apple sign-in didn't finish. Try again." }
        case .success(let auth):
            guard let cred = auth.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = cred.identityToken, let token = String(data: tokenData, encoding: .utf8) else {
                error = "Apple sign-in didn't return a token. Try again."; return
            }
            let name = [cred.fullName?.givenName, cred.fullName?.familyName].compactMap { $0 }.joined(separator: " ")
            do {
                try await model.api.signInWithApple(identityToken: token, rawNonce: nonce, displayName: name.isEmpty ? nil : name)
                await finishSignIn()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func promise(_ tint: Tint, _ symbol: String, _ title: String, _ sub: String) -> some View {
        HStack(spacing: Space.m) {
            TintTile(tint: tint, symbol: symbol, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.lcBody.weight(.semibold))
                Text(sub).font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
