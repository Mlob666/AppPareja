import SwiftUI
import Combine
import AuthenticationServices
import CryptoKit

@main
struct MiApp: App {
    @StateObject private var session = AppSessionManager()
    
    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(session)
                .preferredColorScheme(.dark)
        }
    }
}

// MARK: - MODELOS Y GESTOR DE SESIÓN + FIREBASE + SPOTIFY
struct SpotifyTrackState: Equatable {
    let isPlaying: Bool
    let title: String
    let artist: String
    let url: String
    let updatedAt: TimeInterval
    
    var isFresh: Bool {
        guard isPlaying, !title.isEmpty else { return false }
        // Consideramos activa la canción si se actualizó hace menos de 2 minutos
        let nowMs = Date().timeIntervalSince1970 * 1000
        return (nowMs - updatedAt) < 120_000
    }
}

final class AppSessionManager: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    // Configuración de tu proyecto Firebase (idéntica a script.js)
    private let firebaseApiKey = "AIzaSyAR5MPETpeVBJ9jp9tsMcb8Oipx8t1oPn8"
    private let databaseURL = "https://pagina-para-mi-vida-default-rtdb.firebaseio.com"
    private let userUIDs: [String: String] = [
        "ZrL4PqYFDEgQ8LKZRFVAZfYBkys2": "user1", // Maxi
        "SQrfzoy6wvSJAwZysVfTgnlIK953": "user2"  // Marta
    ]
    
    // Configuración Spotify PKCE
    private let spotifyClientID = "f398d608f2c2423c8895ea037d51c06b"
    private let spotifyRedirectURI = "apppareja://callback"
    private let spotifyScope = "user-read-currently-playing"
    
    // Estado de Sesión Firebase
    @Published var currentUserKey: String? = nil // "user1" o "user2"
    @Published var userEmail: String = ""
    @Published var isLoggingIn: Bool = false
    @Published var authError: String? = nil
    
    // Estado de Spotify y Perfiles
    @Published var spotifyUser1: SpotifyTrackState? = nil
    @Published var spotifyUser2: SpotifyTrackState? = nil
    @Published var avatarUser1: String = ""
    @Published var avatarUser2: String = ""
    @Published var isSpotifyConnected: Bool = false
    @Published var spotifyStatusMessage: String = ""
    
    private var idToken: String? {
        get { UserDefaults.standard.string(forKey: "fb_id_token") }
        set { UserDefaults.standard.set(newValue, forKey: "fb_id_token") }
    }
    private var refreshToken: String? {
        get { UserDefaults.standard.string(forKey: "fb_refresh_token") }
        set { UserDefaults.standard.set(newValue, forKey: "fb_refresh_token") }
    }
    
    private var syncTimer: AnyCancellable?
    private var authSession: ASWebAuthenticationSession?
    
    override init() {
        super.init()
        restoreSavedSession()
    }
    
    var currentUserName: String {
        switch currentUserKey {
        case "user1": return "Maxi"
        case "user2": return "Marta"
        default: return "Invitado"
        }
    }
    
    // MARK: - Firebase Auth REST
    func restoreSavedSession() {
        if let savedKey = UserDefaults.standard.string(forKey: "fb_user_key"),
           let savedEmail = UserDefaults.standard.string(forKey: "fb_user_email"),
           idToken != nil {
            self.currentUserKey = savedKey
            self.userEmail = savedEmail
            self.isSpotifyConnected = loadSpotifyTokens() != nil
            startSyncLoop()
        }
    }
    
    @MainActor
    func signIn(email: String, password: String) async {
        isLoggingIn = true
        authError = nil
        defer { isLoggingIn = false }
        
        guard let url = URL(string: "https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=\(firebaseApiKey)") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["email": email.trimmingCharacters(in: .whitespaces), "password": password, "returnSecureToken": true]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                authError = "Error de conexión con Firebase."
                return
            }
            if http.statusCode != 200 {
                authError = "Correo o contraseña incorrectos."
                return
            }
            guard let uid = json["localId"] as? String,
                  let profileKey = userUIDs[uid],
                  let token = json["idToken"] as? String,
                  let rToken = json["refreshToken"] as? String else {
                authError = "Esta cuenta no está autorizada."
                return
            }
            
            self.idToken = token
            self.refreshToken = rToken
            self.currentUserKey = profileKey
            self.userEmail = email.trimmingCharacters(in: .whitespaces)
            UserDefaults.standard.set(profileKey, forKey: "fb_user_key")
            UserDefaults.standard.set(self.userEmail, forKey: "fb_user_email")
            
            self.isSpotifyConnected = loadSpotifyTokens() != nil
            startSyncLoop()
        } catch {
            authError = "Error de red: \(error.localizedDescription)"
        }
    }
    
    func signOut() {
        syncTimer?.cancel()
        idToken = nil
        refreshToken = nil
        currentUserKey = nil
        userEmail = ""
        spotifyUser1 = nil
        spotifyUser2 = nil
        isSpotifyConnected = false
        UserDefaults.standard.removeObject(forKey: "fb_user_key")
        UserDefaults.standard.removeObject(forKey: "fb_user_email")
    }
    
    private func refreshFirebaseTokenIfNeeded() async -> String? {
        guard let rToken = refreshToken,
              let url = URL(string: "https://securetoken.googleapis.com/v1/token?key=\(firebaseApiKey)") else {
            return idToken
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = "grant_type=refresh_token&refresh_token=\(rToken)".data(using: .utf8)
        
        if let (data, _) = try? await URLSession.shared.data(for: req),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let newIdToken = json["id_token"] as? String,
           let newRefresh = json["refresh_token"] as? String {
            self.idToken = newIdToken
            self.refreshToken = newRefresh
            return newIdToken
        }
        return idToken
    }
    
    // MARK: - Sincronización Realtime (Leer ambos usuarios + Subir mi Spotify)
    func startSyncLoop() {
        syncTimer?.cancel()
        Task { await syncAllData() }
        syncTimer = Timer.publish(every: 15, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self = self else { return }
                Task { await self.syncAllData() }
            }
    }
    
    @MainActor
    func syncAllData() async {
        guard currentUserKey != nil else { return }
        guard let token = await refreshFirebaseTokenIfNeeded() else { return }
        
        // 1. Si tengo Spotify conectado, consultar mi reproducción actual y subirla a Firebase
        if isSpotifyConnected {
            await pollAndPublishMySpotify(firebaseToken: token)
        }
        
        // 2. Leer estado de Spotify y avatares de ambos desde Firebase
        await fetchFirebaseNode(path: "spotify", token: token) { json in
            if let u1 = json["user1"] as? [String: Any] {
                self.spotifyUser1 = self.parseSpotifyNode(u1)
            }
            if let u2 = json["user2"] as? [String: Any] {
                self.spotifyUser2 = self.parseSpotifyNode(u2)
            }
        }
        
        await fetchFirebaseNode(path: "photos", token: token) { json in
            if let p1 = json["user1"] as? String { self.avatarUser1 = p1 }
            if let p2 = json["user2"] as? String { self.avatarUser2 = p2 }
        }
    }
    
    private func parseSpotifyNode(_ dict: [String: Any]) -> SpotifyTrackState {
        let isPlaying = dict["isPlaying"] as? Bool ?? false
        let title = dict["title"] as? String ?? ""
        let artist = dict["artist"] as? String ?? ""
        let url = dict["url"] as? String ?? ""
        let updatedAt = (dict["updatedAt"] as? NSNumber)?.doubleValue ?? 0
        return SpotifyTrackState(isPlaying: isPlaying, title: title, artist: artist, url: url, updatedAt: updatedAt)
    }
    
    private func fetchFirebaseNode(path: String, token: String, onSuccess: @escaping ([String: Any]) -> Void) async {
        guard let url = URL(string: "\(databaseURL)/\(path).json?auth=\(token)") else { return }
        if let (data, _) = try? await URLSession.shared.data(from: url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            await MainActor.run { onSuccess(json) }
        }
    }
    
    // MARK: - Spotify OAuth PKCE Nativo
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
    
    func connectSpotify() {
        guard currentUserKey != nil else { return }
        let verifier = generateRandomString(length: 64)
        let challenge = sha256Base64URL(verifier)
        let state = generateRandomString(length: 16)
        
        var comps = URLComponents(string: "https://accounts.spotify.com/authorize")!
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: spotifyClientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: spotifyRedirectURI),
            URLQueryItem(name: "scope", value: spotifyScope),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "state", value: state)
        ]
        
        guard let authURL = comps.url else { return }
        
        authSession = ASWebAuthenticationSession(url: authURL, callbackURLScheme: "apppareja") { [weak self] callbackURL, error in
            guard let self = self else { return }
            if let error = error {
                DispatchQueue.main.async {
                    self.spotifyStatusMessage = "Conexión cancelada: \(error.localizedDescription)"
                }
                return
            }
            guard let callbackURL = callbackURL,
                  let items = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems,
                  let code = items.first(where: { $0.name == "code" })?.value else {
                return
            }
            Task {
                await self.exchangeSpotifyCode(code: code, verifier: verifier)
            }
        }
        authSession?.presentationContextProvider = self
        authSession?.prefersEphemeralWebBrowserSession = false
        authSession?.start()
    }
    
    func disconnectSpotify() {
        guard let key = currentUserKey else { return }
        UserDefaults.standard.removeObject(forKey: "spotify_tokens_\(key)")
        isSpotifyConnected = false
        spotifyStatusMessage = "Spotify desconectado."
    }
    
    private struct SpotifyTokens: Codable {
        let accessToken: String
        let refreshToken: String
        let expiresAt: TimeInterval
    }
    
    private func saveSpotifyTokens(_ tokens: SpotifyTokens) {
        guard let key = currentUserKey, let data = try? JSONEncoder().encode(tokens) else { return }
        UserDefaults.standard.set(data, forKey: "spotify_tokens_\(key)")
        DispatchQueue.main.async {
            self.isSpotifyConnected = true
            self.spotifyStatusMessage = "Spotify conectado ✓"
        }
    }
    
    private func loadSpotifyTokens() -> SpotifyTokens? {
        guard let key = currentUserKey,
              let data = UserDefaults.standard.data(forKey: "spotify_tokens_\(key)") else { return nil }
        return try? JSONDecoder().decode(SpotifyTokens.self, from: data)
    }
    
    private func exchangeSpotifyCode(code: String, verifier: String) async {
        guard let url = URL(string: "https://accounts.spotify.com/api/token") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        
        var comps = URLComponents()
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: spotifyClientID),
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "redirect_uri", value: spotifyRedirectURI),
            URLQueryItem(name: "code_verifier", value: verifier)
        ]
        req.httpBody = comps.percentEncodedQuery?.data(using: .utf8)
        
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let access = json["access_token"] as? String,
               let refresh = json["refresh_token"] as? String,
               let expiresIn = json["expires_in"] as? Double {
                let tokens = SpotifyTokens(accessToken: access, refreshToken: refresh, expiresAt: Date().timeIntervalSince1970 + expiresIn)
                saveSpotifyTokens(tokens)
                await syncAllData()
            } else {
                let raw = String(data: data, encoding: .utf8) ?? ""
                await MainActor.run {
                    self.spotifyStatusMessage = "Error Spotify (\(status)): \(raw)"
                }
            }
        } catch {
            await MainActor.run {
                self.spotifyStatusMessage = "Error red Spotify: \(error.localizedDescription)"
            }
        }
    }
    
    private func pollAndPublishMySpotify(firebaseToken: String) async {
        guard let profile = currentUserKey,
              let spToken = await validSpotifyAccessToken(),
              let spURL = URL(string: "https://api.spotify.com/v1/me/player/currently-playing") else {
            await MainActor.run {
                self.spotifyStatusMessage = "Sin token válido de Spotify. Reconecta."
            }
            return
        }
        
        var req = URLRequest(url: spURL)
        req.setValue("Bearer \(spToken)", forHTTPHeaderField: "Authorization")
        
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse else { return }
        
        var payload: [String: Any] = [
            "isPlaying": false,
            "updatedAt": [".sv": "timestamp"]
        ]
        
        if http.statusCode == 200,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let isPlaying = json["is_playing"] as? Bool, isPlaying,
           let item = json["item"] as? [String: Any],
           let title = item["name"] as? String {
            let artists = (item["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ", ") ?? ""
            let extURL = (item["external_urls"] as? [String: Any])?["spotify"] as? String ?? ""
            payload = [
                "title": title,
                "artist": artists,
                "url": extURL,
                "isPlaying": true,
                "updatedAt": [".sv": "timestamp"]
            ]
            await MainActor.run {
                self.spotifyStatusMessage = "Sincronizado: \(title)"
            }
        } else if http.statusCode == 204 || http.statusCode == 200 {
            await MainActor.run {
                self.spotifyStatusMessage = "Spotify conectado (en pausa)"
            }
        } else {
            await MainActor.run {
                self.spotifyStatusMessage = "Spotify respondió HTTP \(http.statusCode)"
            }
            return
        }
        
        guard let fbURL = URL(string: "\(databaseURL)/spotify/\(profile).json?auth=\(firebaseToken)") else { return }
        var fbReq = URLRequest(url: fbURL)
        fbReq.httpMethod = "PUT"
        fbReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        fbReq.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        
        if let (fbData, fbResp) = try? await URLSession.shared.data(for: fbReq),
           let fbHttp = fbResp as? HTTPURLResponse, fbHttp.statusCode != 200 {
            let errText = String(data: fbData, encoding: .utf8) ?? ""
            await MainActor.run {
                self.spotifyStatusMessage = "Error Firebase (\(fbHttp.statusCode)): \(errText)"
            }
        }
    }
    
    private func validSpotifyAccessToken() async -> String? {
        guard let tokens = loadSpotifyTokens() else { return nil }
        if Date().timeIntervalSince1970 < tokens.expiresAt - 60 {
            return tokens.accessToken
        }
        guard let url = URL(string: "https://accounts.spotify.com/api/token") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = "client_id=\(spotifyClientID)&grant_type=refresh_token&refresh_token=\(tokens.refreshToken)".data(using: .utf8)
        
        if let (data, _) = try? await URLSession.shared.data(for: req),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let newAccess = json["access_token"] as? String,
           let expiresIn = json["expires_in"] as? Double {
            let newRefresh = (json["refresh_token"] as? String) ?? tokens.refreshToken
            let updated = SpotifyTokens(accessToken: newAccess, refreshToken: newRefresh, expiresAt: Date().timeIntervalSince1970 + expiresIn)
            saveSpotifyTokens(updated)
            return newAccess
        }
        return nil
    }
    
    private func pollAndPublishMySpotify(firebaseToken: String) async {
        guard let profile = currentUserKey,
              let spToken = await validSpotifyAccessToken(),
              let spURL = URL(string: "https://api.spotify.com/v1/me/player/currently-playing") else {
            await MainActor.run {
                self.spotifyStatusMessage = "Sin token válido de Spotify. Reconecta."
            }
            return
        }
        
        var req = URLRequest(url: spURL)
        req.setValue("Bearer \(spToken)", forHTTPHeaderField: "Authorization")
        
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse else { return }
        
        var payload: [String: Any] = [
            "isPlaying": false,
            "updatedAt": [".sv": "timestamp"]
        ]
        
        if http.statusCode == 200,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let isPlaying = json["is_playing"] as? Bool, isPlaying,
           let item = json["item"] as? [String: Any],
           let title = item["name"] as? String {
            let artists = (item["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ", ") ?? ""
            let extURL = (item["external_urls"] as? [String: Any])?["spotify"] as? String ?? ""
            payload = [
                "title": title,
                "artist": artists,
                "url": extURL,
                "isPlaying": true,
                "updatedAt": [".sv": "timestamp"]
            ]
            await MainActor.run {
                self.spotifyStatusMessage = "Sincronizado: \(title)"
            }
        } else if http.statusCode == 204 || http.statusCode == 200 {
            await MainActor.run {
                self.spotifyStatusMessage = "Spotify conectado (en pausa)"
            }
        } else {
            await MainActor.run {
                self.spotifyStatusMessage = "Spotify respondió HTTP \(http.statusCode)"
            }
            return
        }
        
        guard let fbURL = URL(string: "\(databaseURL)/spotify/\(profile).json?auth=\(firebaseToken)") else { return }
        var fbReq = URLRequest(url: fbURL)
        fbReq.httpMethod = "PUT"
        fbReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        fbReq.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        
        if let (fbData, fbResp) = try? await URLSession.shared.data(for: fbReq),
           let fbHttp = fbResp as? HTTPURLResponse, fbHttp.statusCode != 200 {
            let errText = String(data: fbData, encoding: .utf8) ?? ""
            await MainActor.run {
                self.spotifyStatusMessage = "Error Firebase (\(fbHttp.statusCode)): \(errText)"
            }
        }
    }
    
    private func generateRandomString(length: Int) -> String {
        let chars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
        return String((0..<length).map { _ in chars.randomElement()! })
    }
    
    private func sha256Base64URL(_ input: String) -> String {
        let hash = SHA256.hash(data: Data(input.utf8))
        return Data(hash).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

// MARK: - NAVEGACIÓN INFERIOR (INICIO / CUENTA)
struct MainTabView: View {
    @EnvironmentObject var session: AppSessionManager
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: Int = 0
    
    init() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(red: 20/255, green: 13/255, blue: 28/255, alpha: 0.98)
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }
    
    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(onGoToAccount: { selectedTab = 1 })
                .tabItem {
                    Label("Inicio", systemImage: "heart.fill")
                }
                .tag(0)
            
            AccountView()
                .tabItem {
                    Label("Mi Cuenta", systemImage: "person.crop.circle.fill")
                }
                .tag(1)
        }
        .tint(Color(red: 255/255, green: 123/255, blue: 156/255)) // #ff7b9c
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task { await session.syncAllData() }
            }
        }
    }
}

// MARK: - PANTALLA 1: INICIO
struct HomeView: View {
    @EnvironmentObject var session: AppSessionManager
    var onGoToAccount: () -> Void
    
    @State private var paginaActual: Int = 0
    @State private var ahora: Date = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    
    private static let startDate: Date = {
        ISO8601DateFormatter().date(from: "2023-03-08T23:04:00+01:00") ?? Date()
    }()
    
    private static let reunionDate: Date = {
        ISO8601DateFormatter().date(from: "2026-12-16T09:00:00+01:00") ?? Date()
    }()
    
    var body: some View {
        ZStack {
            Color(red: 13/255, green: 10/255, blue: 18/255)
                .ignoresSafeArea()
            
            ScrollView {
                VStack(spacing: 18) {
                    // 1. Carrusel "JUNTOS POR"
                    VStack(spacing: 14) {
                        TabView(selection: $paginaActual) {
                            TarjetaVista1(desde: Self.startDate, hasta: ahora)
                                .padding(.horizontal, 4)
                                .tag(0)
                            
                            TarjetaVista2(desde: Self.startDate, hasta: ahora)
                                .padding(.horizontal, 4)
                                .tag(1)
                        }
                        .tabViewStyle(.page(indexDisplayMode: .never))
                        .frame(height: 155)
                        
                        HStack(spacing: 8) {
                            Circle()
                                .fill(paginaActual == 0 ? Color.white : Color.white.opacity(0.2))
                                .frame(width: 6, height: 6)
                            Circle()
                                .fill(paginaActual == 1 ? Color.white : Color.white.opacity(0.2))
                                .frame(width: 6, height: 6)
                        }
                        .animation(.easeInOut(duration: 0.25), value: paginaActual)
                    }
                    
                    // 2. Nuestras horas
                    TarjetaNuestrasHoras(ahora: ahora)
                    
                    // 3. Días para vernos
                    TarjetaReencuentro(ahora: ahora, destino: Self.reunionDate)
                    
                    // 4. Nuestra música 🎵
                    TarjetaSpotify(onGoToAccount: onGoToAccount)
                    
                    Spacer(minLength: 24)
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
            }
        }
        .onReceive(timer) { fecha in
            self.ahora = fecha
        }
    }
}

// MARK: - TARJETA 4: NUESTRA MÚSICA 🎵
struct TarjetaSpotify: View {
    @EnvironmentObject var session: AppSessionManager
    var onGoToAccount: () -> Void
    
    var body: some View {
        VStack(spacing: 18) {
            Text("Nuestra música 🎵")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Color(red: 255/255, green: 158/255, blue: 187/255))
            
            if session.currentUserKey == nil {
                VStack(spacing: 12) {
                    Text("Inicia sesión en tu cuenta para ver y compartir lo que están escuchando.")
                        .font(.system(size: 13))
                        .foregroundColor(Color(red: 188/255, green: 170/255, blue: 198/255))
                        .multilineTextAlignment(.center)
                    
                    Button(action: onGoToAccount) {
                        Text("Ir a Mi Cuenta 🧡")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(Color(red: 26/255, green: 16/255, blue: 36/255))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(Color(red: 255/255, green: 123/255, blue: 156/255))
                            .cornerRadius(16)
                    }
                }
                .padding(.vertical, 8)
            } else {
                HStack(spacing: 14) {
                    PerfilSpotifyColumna(
                        nombre: "Maxi",
                        estado: session.spotifyUser1,
                        avatarBase64: session.avatarUser1
                    )
                    
                    PerfilSpotifyColumna(
                        nombre: "Marta",
                        estado: session.spotifyUser2,
                        avatarBase64: session.avatarUser2
                    )
                }
                
                if !session.isSpotifyConnected {
                    Button(action: onGoToAccount) {
                        Text("Conectar mi Spotify")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(Color(red: 16/255, green: 35/255, blue: 24/255))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(Color(red: 30/255, green: 215/255, blue: 96/255)) // #1ed760
                            .cornerRadius(18)
                    }
                    .padding(.top, 4)
                }
            }
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 42/255, green: 22/255, blue: 54/255),
                    Color(red: 26/255, green: 16/255, blue: 36/255)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .cornerRadius(24)
        .overlay(
            RoundedRectangle(cornerRadius: 24)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.4), radius: 12, x: 0, y: 6)
    }
}

struct PerfilSpotifyColumna: View {
    let nombre: String
    let estado: SpotifyTrackState?
    let avatarBase64: String
    
    var body: some View {
        VStack(spacing: 10) {
            // Burbuja de canción o reposo
            if let track = estado, track.isFresh {
                Button {
                    if let url = URL(string: track.url) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    VStack(spacing: 4) {
                        Text("♫ Escuchando")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(Color(red: 30/255, green: 215/255, blue: 96/255))
                        
                        Text(track.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        
                        Text(track.artist)
                            .font(.system(size: 11))
                            .foregroundColor(Color(red: 188/255, green: 170/255, blue: 198/255))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 82)
                    .padding(.horizontal, 8)
                    .background(Color(red: 30/255, green: 19/255, blue: 38/255))
                    .cornerRadius(16)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(Color(red: 30/255, green: 215/255, blue: 96/255).opacity(0.45), lineWidth: 1)
                    )
                }
            } else {
                Text("Sin música por ahora")
                    .font(.system(size: 12))
                    .foregroundColor(Color(red: 188/255, green: 170/255, blue: 198/255))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .frame(height: 82)
                    .padding(.horizontal, 8)
                    .background(Color(red: 30/255, green: 19/255, blue: 38/255))
                    .cornerRadius(16)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(Color.white.opacity(0.12), lineWidth: 1)
                    )
            }
            
            // Avatar circular
            AvatarView(base64String: avatarBase64, size: 76)
            
            Text(nombre)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white)
        }
        .frame(maxWidth: .infinity)
    }
}

struct AvatarView: View {
    let base64String: String
    let size: CGFloat
    
    private var uiImage: UIImage? {
        guard !base64String.isEmpty else { return nil }
        let clean = base64String.components(separatedBy: ",").last ?? base64String
        guard let data = Data(base64Encoded: clean, options: .ignoreUnknownCharacters) else { return nil }
        return UIImage(data: data)
    }
    
    var body: some View {
        Group {
            if let img = uiImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color(red: 39/255, green: 23/255, blue: 47/255)
                    Image(systemName: "person.fill")
                        .font(.system(size: size * 0.42))
                        .foregroundColor(Color(red: 160/255, green: 149/255, blue: 168/255))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(
            Circle()
                .stroke(Color(red: 255/255, green: 158/255, blue: 187/255).opacity(0.45), lineWidth: 2)
        )
    }
}

// MARK: - PANTALLA 2: MI CUENTA (LOGIN + SPOTIFY)
struct AccountView: View {
    @EnvironmentObject var session: AppSessionManager
    @State private var email: String = ""
    @State private var password: String = ""
    
    var body: some View {
        ZStack {
            Color(red: 13/255, green: 10/255, blue: 18/255)
                .ignoresSafeArea()
            
            ScrollView {
                VStack(spacing: 20) {
                    Text("Mi Cuenta 🧡")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(Color(red: 255/255, green: 158/255, blue: 187/255))
                        .padding(.top, 16)
                    
                    if session.currentUserKey == nil {
                        // Formulario de Inicio de Sesión
                        VStack(spacing: 14) {
                            Text("Inicia sesión con tu cuenta para identificar tu perfil y sincronizar tu Spotify.")
                                .font(.system(size: 13))
                                .foregroundColor(Color(red: 188/255, green: 170/255, blue: 198/255))
                                .multilineTextAlignment(.center)
                            
                            TextField("Correo electrónico", text: $email)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(13)
                                .background(Color(red: 18/255, green: 12/255, blue: 27/255))
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.2), lineWidth: 1))
                            
                            SecureField("Contraseña", text: $password)
                                .padding(13)
                                .background(Color(red: 18/255, green: 12/255, blue: 27/255))
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.2), lineWidth: 1))
                            
                            if let error = session.authError {
                                Text(error)
                                    .font(.system(size: 12))
                                    .foregroundColor(Color(red: 255/255, green: 158/255, blue: 187/255))
                            }
                            
                            Button {
                                Task {
                                    await session.signIn(email: email, password: password)
                                    password = ""
                                }
                            } label: {
                                if session.isLoggingIn {
                                    ProgressView()
                                        .tint(Color(red: 26/255, green: 16/255, blue: 36/255))
                                        .frame(maxWidth: .infinity)
                                        .padding(13)
                                } else {
                                    Text("Entrar 🧡")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundColor(Color(red: 26/255, green: 16/255, blue: 36/255))
                                        .frame(maxWidth: .infinity)
                                        .padding(13)
                                }
                            }
                            .background(Color(red: 255/255, green: 123/255, blue: 156/255))
                            .cornerRadius(12)
                            .disabled(session.isLoggingIn || email.isEmpty || password.isEmpty)
                        }
                        .padding(22)
                        .background(
                            LinearGradient(
                                colors: [
                                    Color(red: 42/255, green: 22/255, blue: 54/255),
                                    Color(red: 26/255, green: 16/255, blue: 36/255)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .cornerRadius(24)
                        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.08), lineWidth: 1))
                    } else {
                        // Panel de Perfil Conectado
                        VStack(spacing: 16) {
                            AvatarView(
                                base64String: session.currentUserKey == "user1" ? session.avatarUser1 : session.avatarUser2,
                                size: 84
                            )
                            
                            VStack(spacing: 4) {
                                Text("Hola, \(session.currentUserName)")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundColor(.white)
                                
                                Text(session.userEmail)
                                    .font(.system(size: 13))
                                    .foregroundColor(Color(red: 188/255, green: 170/255, blue: 198/255))
                            }
                            
                            Divider().background(Color.white.opacity(0.15))
                            
                            // Sección Spotify
                            VStack(spacing: 10) {
                                Text("Conexión con Spotify")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(Color(red: 255/255, green: 158/255, blue: 187/255))
                                
                                if session.isSpotifyConnected {
                                    Text("Tu cuenta de Spotify está vinculada y compartiendo tu música en vivo.")
                                        .font(.system(size: 12))
                                        .foregroundColor(Color(red: 30/255, green: 215/255, blue: 96/255))
                                        .multilineTextAlignment(.center)
                                    
                                    Button {
                                        session.disconnectSpotify()
                                    } label: {
                                        Text("Desconectar Spotify")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 9)
                                            .background(Color.white.opacity(0.12))
                                            .cornerRadius(14)
                                    }
                                } else {
                                    Text("Conecta tu cuenta para que \(session.currentUserKey == "user1" ? "Marta" : "Maxi") vea lo que escuchas al instante.")
                                        .font(.system(size: 12))
                                        .foregroundColor(Color(red: 188/255, green: 170/255, blue: 198/255))
                                        .multilineTextAlignment(.center)
                                    
                                    Button {
                                        session.connectSpotify()
                                    } label: {
                                        Text("Conectar mi Spotify")
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundColor(Color(red: 16/255, green: 35/255, blue: 24/255))
                                            .padding(.horizontal, 20)
                                            .padding(.vertical, 11)
                                            .background(Color(red: 30/255, green: 215/255, blue: 96/255))
                                            .cornerRadius(18)
                                    }
                                }
                                
                                if !session.spotifyStatusMessage.isEmpty {
                                    Text(session.spotifyStatusMessage)
                                        .font(.system(size: 11))
                                        .foregroundColor(Color(red: 188/255, green: 170/255, blue: 198/255))
                                }
                            }
                            
                            Divider().background(Color.white.opacity(0.15))
                            
                            Button {
                                session.signOut()
                            } label: {
                                Text("Cerrar sesión")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(Color(red: 255/255, green: 123/255, blue: 156/255))
                            }
                        }
                        .padding(22)
                        .frame(maxWidth: .infinity)
                        .background(
                            LinearGradient(
                                colors: [
                                    Color(red: 42/255, green: 22/255, blue: 54/255),
                                    Color(red: 26/255, green: 16/255, blue: 36/255)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .cornerRadius(24)
                        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.08), lineWidth: 1))
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }
}

// MARK: - TARJETAS ANTERIORES (JUNTOS POR, NUESTRAS HORAS, REENCUENTRO)
struct TarjetaVista1: View {
    let desde: Date
    let hasta: Date
    
    private var desglose: (dias: Int, horas: Int, minutos: Int, segundos: Int) {
        let diff = max(0, Int(hasta.timeIntervalSince(desde)))
        return (diff / 86400, (diff % 86400) / 3600, (diff % 3600) / 60, diff % 60)
    }
    
    var body: some View {
        TarjetaEstiloPareja(titulo: "JUNTOS POR") {
            let t = desglose
            HStack(spacing: 0) {
                CeldaTiempo(valor: "\(t.dias)", etiqueta: "días", mostrarSeparador: true)
                CeldaTiempo(valor: String(format: "%02d", t.horas), etiqueta: "horas", mostrarSeparador: true)
                CeldaTiempo(valor: String(format: "%02d", t.minutos), etiqueta: "minutos", mostrarSeparador: true)
                CeldaTiempo(valor: String(format: "%02d", t.segundos), etiqueta: "segundos", mostrarSeparador: false)
            }
        }
    }
}

struct TarjetaVista2: View {
    let desde: Date
    let hasta: Date
    
    private static let calendarioEspana: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Madrid") ?? .current
        return cal
    }()
    
    private var componentes: DateComponents {
        Self.calendarioEspana.dateComponents([.year, .month, .day, .hour, .minute], from: desde, to: hasta)
    }
    
    var body: some View {
        TarjetaEstiloPareja(titulo: "JUNTOS POR") {
            let c = componentes
            HStack(spacing: 0) {
                CeldaTiempo(valor: "\(max(0, c.year ?? 0))", etiqueta: "años", mostrarSeparador: true)
                CeldaTiempo(valor: "\(max(0, c.month ?? 0))", etiqueta: "meses", mostrarSeparador: true)
                CeldaTiempo(valor: "\(max(0, c.day ?? 0))", etiqueta: "días", mostrarSeparador: true)
                CeldaTiempo(valor: String(format: "%02d", max(0, c.hour ?? 0)), etiqueta: "horas", mostrarSeparador: true)
                CeldaTiempo(valor: String(format: "%02d", max(0, c.minute ?? 0)), etiqueta: "minutos", mostrarSeparador: false)
            }
        }
    }
}

struct TarjetaNuestrasHoras: View {
    let ahora: Date
    
    private static let tzChile = TimeZone(identifier: "America/Santiago") ?? .current
    private static let tzValencia = TimeZone(identifier: "Europe/Madrid") ?? .current
    
    private static let formatterChile: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        df.timeZone = tzChile
        return df
    }()
    
    private static let formatterValencia: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        df.timeZone = tzValencia
        return df
    }()
    
    private var textoDiferencia: String {
        let secChile = Self.tzChile.secondsFromGMT(for: ahora)
        let secValencia = Self.tzValencia.secondsFromGMT(for: ahora)
        let deltaMinutos = abs(secValencia - secChile) / 60
        let horas = deltaMinutos / 60
        let minutos = deltaMinutos % 60
        let textoHoras = "\(horas) \(horas == 1 ? "hora" : "horas")"
        return minutos > 0 ? "\(textoHoras) y \(minutos) min\nde diferencia" : "\(textoHoras)\nde diferencia"
    }
    
    var body: some View {
        VStack(spacing: 18) {
            Text("Nuestras horas 🕛")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Color(red: 255/255, green: 158/255, blue: 187/255))
            
            HStack(spacing: 6) {
                CajaZonaHoraria(banderaLugar: "🇨🇱 Chile", hora: Self.formatterChile.string(from: ahora))
                
                HStack(spacing: 4) {
                    LineaDiscontinua().frame(minWidth: 6)
                    Text(textoDiferencia)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(red: 255/255, green: 158/255, blue: 187/255))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .fixedSize(horizontal: true, vertical: true)
                        .layoutPriority(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 7)
                        .background(Color(red: 30/255, green: 19/255, blue: 38/255))
                        .cornerRadius(13)
                        .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.white.opacity(0.15), lineWidth: 1))
                    LineaDiscontinua().frame(minWidth: 6)
                }
                
                CajaZonaHoraria(banderaLugar: "🇪🇸 Valencia", hora: Self.formatterValencia.string(from: ahora))
            }
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(
                colors: [Color(red: 42/255, green: 22/255, blue: 54/255), Color(red: 26/255, green: 16/255, blue: 36/255)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        )
        .cornerRadius(24)
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.08), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.4), radius: 12, x: 0, y: 6)
    }
}

struct CajaZonaHoraria: View {
    let banderaLugar: String
    let hora: String
    
    var body: some View {
        VStack(spacing: 8) {
            Text(banderaLugar)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(red: 255/255, green: 158/255, blue: 187/255))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(hora)
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(.white)
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(width: 96)
        .padding(.vertical, 16)
        .padding(.horizontal, 4)
        .background(Color(red: 30/255, green: 19/255, blue: 38/255))
        .cornerRadius(18)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.13), lineWidth: 1))
    }
}

struct LineaDiscontinua: View {
    var body: some View {
        GeometryReader { geo in
            Path { path in
                path.move(to: CGPoint(x: 0, y: geo.size.height / 2))
                path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height / 2))
            }
            .stroke(Color.white.opacity(0.25), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
        }
        .frame(height: 2)
    }
}

struct TarjetaReencuentro: View {
    let ahora: Date
    let destino: Date
    
    private var restante: (dias: Int, horas: Int, minutos: Int, terminado: Bool) {
        let diff = Int(destino.timeIntervalSince(ahora))
        if diff <= 0 { return (0, 0, 0, true) }
        return (diff / 86400, (diff % 86400) / 3600, (diff % 3600) / 60, false)
    }
    
    var body: some View {
        let r = restante
        VStack(spacing: 20) {
            Text("Días para vernos")
                .font(.system(size: 21, weight: .bold))
                .foregroundColor(Color(red: 255/255, green: 208/255, blue: 226/255))
            
            HStack(spacing: 12) {
                CajaCuentaRegresiva(valor: String(format: "%02d", r.dias), etiqueta: "días")
                CajaCuentaRegresiva(valor: String(format: "%02d", r.horas), etiqueta: "horas")
                CajaCuentaRegresiva(valor: String(format: "%02d", r.minutos), etiqueta: "min")
            }
            
            if r.terminado {
                Text("¡Por fin juntos! 🧡")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color(red: 248/255, green: 180/255, blue: 208/255))
            }
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(
                colors: [Color(red: 52/255, green: 27/255, blue: 68/255), Color(red: 34/255, green: 21/255, blue: 46/255)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        )
        .cornerRadius(25)
        .overlay(RoundedRectangle(cornerRadius: 25).stroke(Color(red: 255/255, green: 184/255, blue: 215/255).opacity(0.17), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.25), radius: 14, x: 0, y: 6)
    }
}

struct CajaCuentaRegresiva: View {
    let valor: String
    let etiqueta: String
    
    var body: some View {
        VStack(spacing: 4) {
            Text(valor)
                .font(.system(size: 32, weight: .heavy))
                .foregroundColor(.white)
                .monospacedDigit()
                .lineLimit(1)
            Text(etiqueta)
                .font(.system(size: 12))
                .foregroundColor(Color(red: 237/255, green: 187/255, blue: 209/255))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .padding(.horizontal, 6)
        .background(Color(red: 12/255, green: 6/255, blue: 21/255).opacity(0.38))
        .cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }
}

struct TarjetaEstiloPareja<Content: View>: View {
    let titulo: String
    @ViewBuilder let contenido: Content
    
    var body: some View {
        VStack(spacing: 18) {
            Text(titulo)
                .font(.system(size: 13, weight: .bold))
                .tracking(1.5)
                .foregroundColor(Color(red: 255/255, green: 158/255, blue: 187/255))
            contenido
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(
                colors: [Color(red: 42/255, green: 22/255, blue: 54/255), Color(red: 26/255, green: 16/255, blue: 36/255)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        )
        .cornerRadius(24)
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.08), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.4), radius: 12, x: 0, y: 6)
    }
}

struct CeldaTiempo: View {
    let valor: String
    let etiqueta: String
    let mostrarSeparador: Bool
    
    var body: some View {
        ZStack(alignment: .trailing) {
            VStack(spacing: 6) {
                Text(valor)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundColor(.white)
                    .monospacedDigit()
                Text(etiqueta)
                    .font(.system(size: 11))
                    .foregroundColor(Color(red: 160/255, green: 149/255, blue: 168/255))
            }
            .frame(maxWidth: .infinity)
            if mostrarSeparador {
                Rectangle()
                    .fill(Color.white.opacity(0.15))
                    .frame(width: 1, height: 32)
            }
        }
    }
}