import Foundation

@main
struct DroidBoxMCPEntry {
    static func main() {
        let server = MCPServer()
        server.runStdioLoop()
    }
}
