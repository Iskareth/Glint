//  ActProposalSlackTests.swift — which held call is a Slack message, on each
//  engine by its own names (lane C of acting with ChatGPT; the build plan's
//  D3).
//
//  Before lane C, `isSlack` compared every binding's server with Claude's
//  `claude.ai Slack`, so a ChatGPT call to its `Slack` connector read as not
//  Slack: Slack's entities went unread, its message cap was another's, and the
//  withheld line's Slack reason could never fire. Claude's answer is as
//  `ActProposalTests.aSlackConnectionIsSlackWithoutATable` has always held it.

import Foundation
import Testing
@testable import GlintCore

private func chatgpt(_ connection: String, tool: String = "slack_send_message",
                     input: JSONValue = ["channel_id": "C1", "message": "Hi"]) throws -> ActProposal
{
    try ActProposal.held(engine: .chatgpt, serverName: connection, toolName: tool, input: input).get()
}

@Suite("Slack, on each engine by its own names")
struct ActProposalSlackTests {
    /// ChatGPT's Slack connector is Slack, in any case, with any tool of it.
    /// Mutation: compare ChatGPT's with Claude's `claude.ai Slack` again —
    /// every case here goes red.
    @Test(arguments: ["Slack", "slack", "SLACK", "sLaCk"])
    func chatGPTsSlackConnectorIsSlackInAnyCase(_ connection: String) throws {
        #expect(try chatgpt(connection).binding.isSlack, "\(connection)")
        #expect(try chatgpt(connection, tool: "slack_create_canvas").binding.isSlack, "\(connection)")
        #expect(try chatgpt(connection, tool: "slack_read_channel", input: ["channel_id": "C1"]).binding.isSlack)
    }

    /// Another connection is not Slack on ChatGPT — nor is Claude's name for
    /// it, nor a name that merely holds the word.
    @Test(arguments: ["Linear", "Notion", "claude.ai Slack", "Slack Huddles", "Slacker", "Slac"])
    func anotherChatGPTConnectionIsNotSlack(_ connection: String) throws {
        #expect(try !chatgpt(connection).binding.isSlack, "\(connection)")
    }

    /// Claude's answer is unchanged: `claude.ai Slack` is Slack with a table or
    /// without; ChatGPT's bare `Slack` is no Claude server, so not Slack there.
    @Test func claudesAnswerIsUnchanged() throws {
        let send = try ActProposal.held(serverName: "claude.ai Slack", toolName: "mcp__claude_ai_Slack__slack_send_message",
                                        input: ["channel_id": "C1", "message": "Hi"]).get()
        #expect(send.binding.isSlack)
        let canvas = try ActProposal.held(serverName: "claude.ai Slack",
                                          toolName: "mcp__claude_ai_Slack__slack_create_canvas",
                                          input: ["message": "Hi"]).get()
        #expect(canvas.binding.isSlack)
        let bare = try ActProposal.held(serverName: "Slack", toolName: "mcp__Slack__slack_send_message",
                                        input: ["message": "Hi"]).get()
        #expect(!bare.binding.isSlack)
        #expect(ActFixture.slack().isSlack && ActFixture.slack(.slackSendMessage).isSlack)
        #expect(!ActFixture.linear().isSlack && !ActFixture.notion().isSlack && !ActFixture.learned().isSlack)
    }

    /// What the answer decides on ChatGPT: Slack's message cap — a message
    /// over Slack's 4,000 scalars and under the 20,000 any other field may
    /// hold is refused only where it is Slack's.
    @Test func itDecidesTheMessageCap() throws {
        let path = ActFieldPath(key: "message")
        #expect(ActFields.scalarCap(for: path, in: try chatgpt("Slack").binding) == ActFields.slackMessageScalarCap)
        #expect(ActFields.scalarCap(for: path, in: try chatgpt("Linear").binding) == ActFields.totalScalarCap)
        let long: JSONValue = ["channel_id": "C1", "message": .string(String(repeating: "a", count: 5_000))]
        let slack = ActSanitiser.sanitise(try chatgpt("Slack", input: long), sentSelection: "", typedPrompt: "")
        #expect(slack.report.capsHit == [.field(path, cap: ActFields.slackMessageScalarCap)])
        #expect(!ActSanitiser.sanitise(try chatgpt("Linear", input: long), sentSelection: "", typedPrompt: "")
            .report.isRefused)
    }
}
