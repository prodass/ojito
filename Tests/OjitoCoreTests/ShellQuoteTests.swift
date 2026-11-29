import Testing
@testable import OjitoCore

@Suite("ShellQuote")
struct ShellQuoteTests {
    @Test func nombreSimpleQuedaEntreComillasSimples() {
        #expect(ShellQuote.quote("nginx") == "'nginx'")
    }

    @Test func vacioEsUnArgumentoVacio() {
        #expect(ShellQuote.quote("") == "''")
    }

    @Test func comillaSimpleSeCierraYReabre() {
        #expect(ShellQuote.quote("it's") == "'it'\\''s'")
    }

    @Test(arguments: ["a b", "$(rm -rf /)", "`id`", "x; reboot", "a|b", "a&&b", "$HOME", "\"q\"", "line\nbreak"])
    func metacaracteresQuedanInertes(_ input: String) {
        let quoted = ShellQuote.quote(input)
        #expect(quoted.hasPrefix("'") && quoted.hasSuffix("'"))
        #expect(quoted.dropFirst().dropLast() == input[...])
    }

    @Test func uneArgumentosConEspacios() {
        #expect(ShellQuote.join(["docker", "restart", "my app"]) == "'docker' 'restart' 'my app'")
    }
}
