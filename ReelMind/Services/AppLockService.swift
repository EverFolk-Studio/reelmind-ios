import Foundation
import LocalAuthentication
import Observation
import UIKit

@Observable
@MainActor
public final class AppLockService {
    public static let shared = AppLockService()

    public var isLocked: Bool = false
    public var authenticationError: String? = nil
    public var isPermissionDenied: Bool = false
    public var isAppActive: Bool = false
    private var isAuthenticating: Bool = false

    public var isBiometricEnabled: Bool {
        get {
            UserDefaults.standard.bool(forKey: "biometric_lock_enabled")
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "biometric_lock_enabled")
            if newValue {
                SecurityAuditLogger.shared.log(event: "Biometric App Lock enabled by user.", severity: .info)
            } else {
                SecurityAuditLogger.shared.log(event: "Biometric App Lock disabled by user.", severity: .warning)
            }
        }
    }

    private init() {
        if UserDefaults.standard.bool(forKey: "biometric_lock_enabled") {
            self.isLocked = true
        }
    }

    public func lock() {
        if isBiometricEnabled && !isAuthenticating {
            isLocked = true
        }
    }

    @available(iOSApplicationExtension, unavailable)
    public func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString), UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url)
        }
    }

    public func emergencyUnlock() async {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            let fallbackMsg = Locale.current.language.languageCode?.identifier == "es"
                ? "No se pudo verificar el código del dispositivo."
                : "Could not verify device passcode."
            self.authenticationError = error?.localizedDescription ?? fallbackMsg
            self.isLocked = true
            SecurityAuditLogger.shared.log(event: "Emergency unlock blocked: device owner authentication unavailable.", severity: .critical)
            return
        }
        isAuthenticating = true
        defer { isAuthenticating = false }
        let reason = Locale.current.language.languageCode?.identifier == "es"
            ? "Introduce el código del dispositivo para desactivar el bloqueo de ReelMind"
            : "Enter device passcode to disable ReelMind app lock"
        do {
            let success = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            guard success else { return }
        } catch {
            self.authenticationError = error.localizedDescription
            self.isLocked = true
            SecurityAuditLogger.shared.log(event: "Emergency unlock denied: device passcode failed.", severity: .critical)
            return
        }
        self.isBiometricEnabled = false
        self.isLocked = false
        self.authenticationError = nil
        self.isPermissionDenied = false
        SecurityAuditLogger.shared.log(event: "App Lock emergency unlocked after device owner verification.", severity: .warning)
    }

    public func authenticate(forcePrompt: Bool = false) async {
        // Guard against concurrent authentication
        guard !isAuthenticating else { return }
        // Never call LAContext.evaluatePolicy while backgrounded/inactive (e.g. silent CloudKit pushes).
        guard forcePrompt || isAppActive else { return }
        guard isBiometricEnabled else {
            isLocked = false
            return
        }

        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        var error: NSError?

        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            isAuthenticating = true
            defer { isAuthenticating = false }
            let reason = Locale.current.language.languageCode?.identifier == "es"
                ? "Desbloquea tu bóveda personal de ReelMind"
                : "Unlock your private ReelMind vault"

            do {
                let success = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
                if success {
                    self.isLocked = false
                    self.authenticationError = nil
                    self.isPermissionDenied = false
                    SecurityAuditLogger.shared.log(event: "Biometric unlock successful.", severity: .info)
                }
            } catch {
                let nsError = error as NSError
                if nsError.domain == LAErrorDomain && (nsError.code == LAError.biometryNotAvailable.rawValue || nsError.code == 6 || nsError.code == -6) {
                    self.isPermissionDenied = true
                    self.authenticationError = Locale.current.language.languageCode?.identifier == "es"
                        ? "Permiso de Face ID desactivado. Actívalo en Ajustes de iOS > ReelMind."
                        : "Face ID permission denied. Enable it in iOS Settings > ReelMind."
                } else {
                    self.isPermissionDenied = false
                    self.authenticationError = error.localizedDescription
                }
                self.isLocked = true
                SecurityAuditLogger.shared.log(event: "Biometric unlock failed or cancelled: \(error.localizedDescription)", severity: .warning)
            }
        } else {
            // Fail closed: without an enrolled passcode/biometry the owner cannot prove identity,
            // so the vault must remain locked instead of silently unlocking.
            self.isLocked = true
            self.isPermissionDenied = false
            self.authenticationError = "No se pudo desbloquear: configura primero el código de tu dispositivo (y Face ID o Touch ID) en Ajustes de iOS. ReelMind permanece bloqueado por seguridad."
            SecurityAuditLogger.shared.log(event: "Biometric unlock blocked: device owner authentication unavailable.", severity: .critical)
        }
    }
}
