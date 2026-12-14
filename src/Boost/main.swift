import AppKit

// `Boost.app` runs as a menu bar app. The same binary takes diagnostic commands
// for the real hardware: `--display <command>`, `--sound <command>`, `--render <dir>`.
let arguments = Array(CommandLine.arguments.dropFirst())

switch arguments.first {
case "--display":
    exit(DisplayDiagnostics.run(command: arguments.dropFirst().first ?? "--help", arguments: Array(arguments.dropFirst(2))))
case "--sound":
    exit(SoundDiagnostics.run(command: arguments.dropFirst().first ?? "--help", arguments: Array(arguments.dropFirst(2))))
case "--render":
    guard arguments.count >= 2 else { print("--render <dir>"); exit(2) }
    exit(Render.run(to: arguments[1]))
case let other? where other.hasPrefix("--"):
    print("""
        Boost
          (no arguments)              run the menu bar app
          --display <command>         display checks (--display --help)
          --sound <command>           sound checks (--sound --help)
          --render <dir>              write PNGs of the popover
        """)
    exit(other == "--help" ? 0 : 2)
default:
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.setActivationPolicy(.accessory)
    application.run()
}
