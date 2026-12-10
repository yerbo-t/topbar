import XCTest
@testable import TopbarCore

final class BashLaunchTests: XCTestCase {
    /// Так Claude Code 2.1 запускает команду инструмента Bash (аргументы оболочки, склеенные пробелом; снято 2026-12-10).
    func wrapper(_ quoted: String) -> String {
        "/bin/zsh -c source /Users/me/.claude/shell-snapshots/snapshot-zsh-1-abc.sh 2>/dev/null || true && "
            + "eval '\(quoted)' && pwd -P >| /tmp/claude-2cdb-cwd"
    }

    func testHeredocCommandIsFoundInItsShell() {
        let command = "python3 - <<'EOF'\nimport time\ntime.sleep(15)\nprint('finished')\nEOF"
        let quoted = "python3 - <<'\"'\"'EOF'\"'\"'\nimport time\ntime.sleep(15)\nprint('\"'\"'finished'\"'\"')\nEOF"
        XCTAssertTrue(BashLaunch.isRunning(command, commandLine: wrapper(quoted)))
    }

    func testOtherCommandIsNotFound() {
        XCTAssertFalse(BashLaunch.isRunning("git push", commandLine: wrapper("git status")))
    }

    func testShorterCommandDoesNotMatchALongerOne() {
        XCTAssertFalse(BashLaunch.isRunning("ls", commandLine: wrapper("ls -la")))
    }

    func testCommandOutsideEvalDoesNotCount() {
        // Команда, упомянутая в чужом процессе (редактор, grep), — не запуск инструмента.
        XCTAssertFalse(BashLaunch.isRunning("make test", commandLine: "/usr/bin/grep make test"))
    }

    func testEmptyCommandNeverMatches() {
        XCTAssertFalse(BashLaunch.isRunning("", commandLine: wrapper("")))
    }

    func testToolShellIsToldApartFromOtherChildren() {
        // У процесса Claude Code всегда есть и другие дети: caffeinate, серверы MCP. Команду Bash держит только оболочка.
        XCTAssertTrue(BashLaunch.isToolShell(wrapper("sleep 60")))
        XCTAssertFalse(BashLaunch.isToolShell("caffeinate -i -t 300"))
        XCTAssertFalse(BashLaunch.isToolShell("node /Users/me/.npm/_npx/1/node_modules/.bin/context7-mcp"))
    }
}
