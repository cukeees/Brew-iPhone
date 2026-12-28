import AuthenticationServices
import CryptoKit
import SwiftUI

/// (1.0.1) Signing in with a passkey. The passkey belongs to cukees.com, so the iPhone's own sign-in window opens that page.
/// Brew keeps a secret and shows the page only its fingerprint; the page hands back a code that works once, for a few
/// minutes, and only together with that secret. (Another app could start the same page for itself; the person would still have to
/// say yes to cukees.com with their face there. An https callback, iOS 17.4 and later, would rule that out too.)
@MainActor final class PasskeyLogin:NSObject,ObservableObject,ASWebAuthenticationPresentationContextProviding {
    @Published var working = false
    private var window:ASWebAuthenticationSession?

    func start(_ p:Player) async {
        guard !working else { return }
        working = true
        defer { working = false; window = nil }
        var bytes = [UInt8](repeating:0,count:32)
        guard SecRandomCopyBytes(kSecRandomDefault,bytes.count,&bytes) == errSecSuccess else { return }
        let secret = Self.plain(Data(bytes)), shown = Self.plain(Data(SHA256.hash(data:Data(secret.utf8))))
        guard let url = URL(string:API.root.absoluteString + "/passkey?app=" + shown) else { return }
        do {
            let back:URL = try await withCheckedThrowingContinuation { done in
                let once = Once(done)
                let s = ASWebAuthenticationSession(url:url,callbackURLScheme:"cukeesbrew") { url,error in
                    once.finish(url.map { .success($0) } ?? .failure(error ?? URLError(.cancelled)))
                }
                s.presentationContextProvider = self
                s.prefersEphemeralWebBrowserSession = true   // nothing from Safari is needed: the passkey is the sign-in
                window = s
                if !s.start() { once.finish(.failure(URLError(.cannotLoadFromNetwork))) }
            }
            guard back.host == "passkey", back.lastPathComponent.count > 20 else { throw URLError(.badServerResponse) }
            _ = try await API.call("/api/passkey/app",["code":back.lastPathComponent,"secret":secret])
            await p.refresh(entered:true)
        } catch {
            if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin || (error as? URLError)?.code == .cancelled { return }
            p.message = error.localizedDescription
        }
    }
    func presentationAnchor(for session:ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first(where:\.isKeyWindow) ?? ASPresentationAnchor()
    }
    /// The window answers once, but not starting is an answer too.
    private final class Once:@unchecked Sendable {
        private var done:CheckedContinuation<URL,Error>?; private let lock = NSLock()
        init(_ c:CheckedContinuation<URL,Error>) { done = c }
        func finish(_ r:Result<URL,Error>) { lock.lock(); let c = done; done = nil; lock.unlock(); c?.resume(with:r) }
    }
    /// base64url, the way web addresses like it
    nonisolated static func plain(_ d:Data) -> String {
        d.base64EncodedString().replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
    }
}

struct PasskeyButton:View {
    @EnvironmentObject var p:Player
    @StateObject private var login = PasskeyLogin()
    var body:some View {
        Button { Task { await login.start(p) } } label: {
            Label("Sign in with a passkey",systemImage:"person.badge.key.fill").font(.brew(16,"ExtraBold")).frame(maxWidth:.infinity).padding()
                .background(Color.mocha,in:Capsule())
        }.foregroundStyle(Color.cream).disabled(p.busy || login.working)
    }
}
