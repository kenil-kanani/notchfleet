import Foundation
import Testing

@testable import NotchFleetKit

struct ServerAddressTests {
    @Test(arguments: [
        ("localhost:3773", "http://localhost:3773/mcp"),
        ("127.0.0.1:3773", "http://127.0.0.1:3773/mcp"),
        ("http://127.0.0.1:3773/", "http://127.0.0.1:3773/mcp"),
        ("http://localhost:3773/mcp", "http://localhost:3773/mcp"),
        ("[::1]:3773", "http://[::1]:3773/mcp"),
        ("big-box.tail1234.ts.net", "https://big-box.tail1234.ts.net/mcp"),
        ("https://Big-Box.tail1234.ts.net/mcp/", "https://big-box.tail1234.ts.net/mcp"),
        ("  https://example.t3.codes  ", "https://example.t3.codes/mcp"),
    ])
    func readsAddressesThePeoplePasteThem(input: String, expected: String) throws {
        #expect(try ServerAddress(parsing: input).mcpURL.absoluteString == expected)
    }

    @Test func emptyInputAsksForAnAddress() {
        #expect(throws: AddressError.empty) { try ServerAddress(parsing: "   ") }
    }

    @Test func plainHTTPOnlyWorksOnThisMac() {
        #expect(throws: AddressError.insecure) { try ServerAddress(parsing: "http://192.168.1.20:3773") }
        #expect(throws: AddressError.insecure) { try ServerAddress(parsing: "http://box.tail1234.ts.net/mcp") }
    }

    @Test(arguments: [
        "https://box.example.com/mcp?code=1234",
        "https://box.example.com/#mcp",
        "https://user:secret@box.example.com",
        "https://box.example.com/settings",
        "ftp://box.example.com",
        "https://",
    ])
    func rejectsWhatIsntAnMCPAddress(input: String) {
        #expect(throws: AddressError.invalid) { try ServerAddress(parsing: input) }
    }

    @Test func thisMacIsLoopbackAtTheDefaultPort() {
        #expect(ServerAddress.thisMac.isLoopback)
        #expect(ServerAddress.thisMac.displayName == "localhost:3773")
        #expect(ServerAddress.thisMac.origin.absoluteString == "http://127.0.0.1:3773")
    }

    @Test func remoteAddressesShowTheirHost() throws {
        let address = try ServerAddress(parsing: "https://big-box.tail1234.ts.net")
        #expect(!address.isLoopback)
        #expect(address.displayName == "big-box.tail1234.ts.net")
    }

    @Test func errorsSayWhatToDo() {
        for error in [AddressError.empty, .invalid, .insecure] {
            #expect(error.errorDescription?.isEmpty == false)
        }
    }
}
