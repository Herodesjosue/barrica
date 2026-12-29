import Darwin
import Foundation

/// Wrapper mínimo empaquetado como `BarricaGameHost.app` (`LSSupportsGameMode = true`,
/// `LSApplicationCategoryType = public.app-category.games`, `NSAppSleepDisabled = true`)
/// para que macOS active Game Mode, bloquee App Nap y priorice los núcleos de rendimiento
/// (P-cores) de Apple Silicon al lanzar juegos de Windows mediante Wine.
guard CommandLine.arguments.count >= 2 else {
    fputs("Uso: BarricaGameHost <ejecutable> [argumentos...]\n", stderr)
    exit(64)
}

// Solicitar clase de servicio interactiva de máximo rendimiento (P-cores en Apple Silicon).
pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)

let target = CommandLine.arguments[1]
let args = Array(CommandLine.arguments.dropFirst())
var cArgs: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) }
cArgs.append(nil)

execv(target, &cArgs)
perror("BarricaGameHost: execv")
exit(127)
