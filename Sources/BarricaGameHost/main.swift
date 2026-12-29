import Darwin
import Foundation

/// Wrapper mínimo empaquetado como `BarricaGameHost.app` (`LSSupportsGameMode = true`,
/// `LSApplicationCategoryType = public.app-category.games`) para que macOS active
/// Game Mode al lanzar juegos de Windows mediante Wine.
guard CommandLine.arguments.count >= 2 else {
    fputs("Uso: BarricaGameHost <ejecutable> [argumentos...]\n", stderr)
    exit(64)
}

let target = CommandLine.arguments[1]
let args = Array(CommandLine.arguments.dropFirst())
var cArgs: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) }
cArgs.append(nil)

execv(target, &cArgs)
perror("BarricaGameHost: execv")
exit(127)
