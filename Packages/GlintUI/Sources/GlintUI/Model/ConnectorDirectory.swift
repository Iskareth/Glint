//  ConnectorDirectory.swift — the well-known services a user would name, as
//  claude.ai's connector directory lists them (the owner's decision of
//  2026-11-17, PLAN §3.9: connect a missing service from the popover; DESIGN
//  decisions 286–289).
//
//  **Curated, and it grows with releases.** Each entry was checked against
//  claude.ai's connector directory on 2026-11-17 by its name alone; nothing
//  here is a connector's address, id or uuid, and nothing is read from one.
//  The list only lets the field's words say "you have not connected this" —
//  Glint never connects anything itself, and the card's button opens one
//  constant page (`ActWiring.connectorsPage` [App]).
//
//  An entry is:
//
//    · `name`, the service as the card says it — the directory's own display
//      name, less what the directory adds to the product's own name: a
//      trailing "MCP" (`Atlassian MCP`), a vendor before it (`Intuit
//      QuickBooks`, `Intuit Mailchimp`, `Google Cloud BigQuery`) or a
//      description after it (`Cloudflare Developer Platform`);
//    · `listedAs`, the lower-cased words a listed connection's name holds when
//      it is this service (`claude.ai Atlassian` holds `atlassian`), which is
//      how a listing is matched to it once the user has connected it;
//    · `things`, **the service's own things** — what it keeps, in its own
//      words: Linear's `issue` and `backlog`, Slack's `message` and `channel`,
//      Confluence's `space`. Never one list for all: a generic noun — list,
//      story, template, design, report, table, team, meeting, notes, summary,
//      update, space — is a service's thing only where it really is that
//      service's term (Canva's `design`, Clay's `table`, Confluence's
//      `space`), so "add a slack space" or "the Figma team" names no place;
//    · `products`, every way the words name it: the service itself and, where
//      one connector covers several products, each of them (`Jira` and
//      `Confluence` under Atlassian; `Outlook`, `Teams`, `OneDrive` and
//      `SharePoint` under Microsoft 365), each with its own things where they
//      differ. A product's `cautions` say how much its name alone may be
//      trusted: an **ordinary word** (`linear`, `notion`, `slack`, `box`)
//      never counts written small after `the`; a **person's name**, or a
//      word as often a person's or a team's (`Clay`, `Gong`, `Miro`, `Lucid`,
//      `Apollo`, `Outreach`, `Box`, `Teams`), never counts as a bare
//      destination — "send this to Clay" is to a person — only with one of
//      its own things after it ("add this to my Clay table").
//
//  Left out on purpose: services the directory does not list (GitHub and
//  Zendesk were not found on 2026-11-17), and ones whose name is an ordinary
//  word with nothing to tell it apart (Square, Gamma, Hex, Zoom's "Zoom for
//  Claude", Superhuman Docs).

import Foundation
import GlintCore

/// One way the words name a service.
public struct ConnectorProduct: Sendable, Equatable, Hashable {
    /// How far the name alone may be trusted.
    public enum Caution: Sendable, Equatable, Hashable {
        /// An ordinary word too — `linear`, `notion`, `slack`, `box`: written
        /// small, it never counts after `the` ("put this in the box folder").
        case ordinaryWord
        /// A person's name, or a word as often a person's or a team's —
        /// `Clay`, `Gong`, `Teams`: never a bare destination ("send this to
        /// Clay"), only with one of its own things after it.
        case personName
    }

    /// The product as Glint says it: `Jira`.
    public let name: String
    /// Its lower-cased words, consecutive in the text: `["google", "drive"]`.
    public let words: [String]
    public let cautions: Set<Caution>
    /// Its own things, where they are not its service's: Confluence's `page`
    /// and `space`, never Jira's.
    let ownThings: Set<String>?

    public init(_ name: String, _ words: [String], _ cautions: Caution..., things: Set<String>? = nil) {
        self.name = name
        self.words = words
        self.cautions = Set(cautions)
        ownThings = things
    }
}

/// One service of claude.ai's connector directory.
public struct ConnectorService: Sendable, Equatable, Hashable {
    /// The service as the card says it: `Atlassian`.
    public let name: String
    /// The lower-cased words a listed connection's name holds when it is this
    /// service.
    public let listedAs: [String]
    /// What the service keeps, in its own words.
    public let things: Set<String>
    /// Every way the words name it, the service's own name first.
    public let products: [ConnectorProduct]

    public init(_ name: String, listedAs: [String], things: Set<String>, _ products: [ConnectorProduct]) {
        self.name = name
        self.listedAs = listedAs
        self.things = things
        self.products = products
    }

    /// `product`'s own things: its own where it has them, else the service's.
    public func things(of product: ConnectorProduct) -> Set<String> {
        product.ownThings ?? things
    }

    /// Whether a listed connection — its display name, `claude.ai` and all —
    /// is this service: its name holds every word of `listedAs`.
    public func isListed(as connectionName: String) -> Bool {
        let words = Set(ActRoute.words(of: ActProposal.connectionName(connectionName)))
        return !listedAs.isEmpty && listedAs.allSatisfy(words.contains)
    }
}

public enum ConnectorDirectory {
    private typealias P = ConnectorProduct

    /// Things shared by more than one service, named once.
    private static let tickets: Set<String> = ["issue", "issues", "ticket", "tickets", "bug", "bugs"]
    private static let tasks: Set<String> = ["task", "tasks", "subtask", "subtasks"]
    private static let files: Set<String> = ["file", "files", "folder", "folders"]
    private static let mail: Set<String> = ["email", "emails", "mail", "draft", "drafts"]
    private static let events: Set<String> = ["event", "events", "invite", "invites"]
    private static let crm: Set<String> = ["contact", "contacts", "deal", "deals", "lead", "leads"]

    /// The services, curated (2026-11-17). Issue trackers and project
    /// management, docs and files, chat, mail and calendar, meetings, CRM and
    /// sales, design, dev and deploy, analytics, support, commerce.
    public static let services: [ConnectorService] = [
        // Issue trackers and project management.
        ConnectorService("Linear", listedAs: ["linear"],
                         things: tickets.union(["project", "projects", "cycle", "cycles", "backlog", "triage"]),
                         [P("Linear", ["linear"], .ordinaryWord)]),
        ConnectorService("Asana", listedAs: ["asana"], things: tasks.union(["project", "projects", "portfolio"]),
                         [P("Asana", ["asana"])]),
        // The directory lists it as "Atlassian MCP".
        ConnectorService("Atlassian", listedAs: ["atlassian"],
                         things: tickets.union(["epic", "epics", "sprint", "sprints", "backlog", "board", "boards",
                                                "page", "pages", "space", "spaces", "wiki"]), [
                             P("Atlassian", ["atlassian"]),
                             P("Jira", ["jira"], things: tickets.union(["epic", "epics", "sprint", "sprints",
                                                                         "backlog", "board", "boards"])),
                             P("Confluence", ["confluence"], things: ["page", "pages", "space", "spaces", "wiki"]),
                             P("Bitbucket", ["bitbucket"], things: ["repo", "repos", "repository", "pr", "prs"]),
                             P("Loom", ["loom"], .ordinaryWord, things: ["video", "videos", "recording"]),
                         ]),
        ConnectorService("ClickUp", listedAs: ["clickup"], things: tasks, [P("ClickUp", ["clickup"])]),
        ConnectorService("monday.com", listedAs: ["monday", "com"], things: ["item", "items", "board", "boards"],
                         [P("monday.com", ["monday", "com"])]),
        ConnectorService("Trello", listedAs: ["trello"], things: ["card", "cards", "board", "boards"],
                         [P("Trello", ["trello"])]),
        ConnectorService("Todoist", listedAs: ["todoist"], things: tasks.union(["todo", "todos", "project"]),
                         [P("Todoist", ["todoist"])]),
        ConnectorService("Smartsheet", listedAs: ["smartsheet"], things: ["sheet", "sheets", "row", "rows"],
                         [P("Smartsheet", ["smartsheet"])]),
        ConnectorService("Airtable", listedAs: ["airtable"],
                         things: ["record", "records", "base", "bases", "row", "rows", "table"],
                         [P("Airtable", ["airtable"])]),
        ConnectorService("Adobe Workfront", listedAs: ["workfront"],
                         things: tasks.union(["project", "projects", "request", "requests"]),
                         [P("Workfront", ["workfront"])]),
        ConnectorService("DevRev", listedAs: ["devrev"], things: tickets, [P("DevRev", ["devrev"])]),

        // Docs and files.
        ConnectorService("Notion", listedAs: ["notion"], things: ["page", "pages", "database", "databases"],
                         [P("Notion", ["notion"], .ordinaryWord)]),
        ConnectorService("Google Drive", listedAs: ["google", "drive"], things: files, [
            P("Google Drive", ["google", "drive"]),
            P("Google Drive", ["gdrive"]),
        ]),
        ConnectorService("Google Docs", listedAs: ["google", "docs"],
                         things: ["doc", "docs", "document", "documents"], [
                             P("Google Docs", ["google", "docs"]),
                             P("Google Docs", ["google", "doc"]),
                             P("Google Docs", ["gdocs"]),
                         ]),
        ConnectorService("Google Sheets", listedAs: ["google", "sheets"],
                         things: ["sheet", "sheets", "spreadsheet", "spreadsheets", "row", "rows"], [
                             P("Google Sheets", ["google", "sheets"]),
                             P("Google Sheets", ["google", "sheet"]),
                         ]),
        ConnectorService("Google Slides", listedAs: ["google", "slides"],
                         things: ["slide", "slides", "deck", "decks", "presentation"],
                         [P("Google Slides", ["google", "slides"])]),
        ConnectorService("Dropbox", listedAs: ["dropbox"], things: files, [P("Dropbox", ["dropbox"])]),
        ConnectorService("Box", listedAs: ["box"], things: files, [P("Box", ["box"], .ordinaryWord, .personName)]),
        ConnectorService("Microsoft 365", listedAs: ["microsoft", "365"],
                         things: mail.union(events).union(files)
                             .union(["message", "messages", "chat", "chats", "channel", "channels", "site"]), [
                             P("Microsoft 365", ["microsoft", "365"]),
                             P("Microsoft 365", ["office", "365"]),
                             P("Microsoft 365", ["m365"]),
                             P("Outlook", ["outlook"], .ordinaryWord, things: mail.union(events)),
                             P("OneDrive", ["onedrive"], things: files),
                             P("SharePoint", ["sharepoint"], things: files.union(["site", "sites", "page", "pages"])),
                             P("Teams", ["microsoft", "teams"],
                               things: ["message", "messages", "chat", "chats", "channel", "channels"]),
                             P("Teams", ["ms", "teams"], things: ["message", "messages", "chat", "chats", "channel",
                                                                   "channels"]),
                             P("Teams", ["teams"], .personName,
                               things: ["message", "messages", "chat", "chats", "channel", "channels"]),
                         ]),

        // Chat.
        ConnectorService("Slack", listedAs: ["slack"],
                         things: ["message", "messages", "dm", "dms", "channel", "channels", "thread", "threads",
                                  "canvas"],
                         [P("Slack", ["slack"], .ordinaryWord)]),

        // Mail and calendar.
        ConnectorService("Gmail", listedAs: ["gmail"],
                         things: mail.union(["message", "messages", "thread", "threads", "label", "labels"]),
                         [P("Gmail", ["gmail"])]),
        ConnectorService("Google Calendar", listedAs: ["google", "calendar"], things: events, [
            P("Google Calendar", ["google", "calendar"]),
            P("Google Calendar", ["gcal"]),
        ]),
        ConnectorService("Superhuman Mail", listedAs: ["superhuman", "mail"], things: mail,
                         [P("Superhuman Mail", ["superhuman", "mail"])]),
        ConnectorService("Fastmail", listedAs: ["fastmail"], things: mail, [P("Fastmail", ["fastmail"])]),
        ConnectorService("Calendly", listedAs: ["calendly"], things: ["event", "events", "booking", "bookings"],
                         [P("Calendly", ["calendly"])]),

        // Meetings.
        ConnectorService("Granola", listedAs: ["granola"], things: ["transcript", "transcripts"],
                         [P("Granola", ["granola"], .ordinaryWord, .personName)]),
        ConnectorService("Fireflies", listedAs: ["fireflies"], things: ["transcript", "transcripts"],
                         [P("Fireflies", ["fireflies"], .ordinaryWord, .personName)]),
        ConnectorService("Gong", listedAs: ["gong"], things: ["call", "calls"],
                         [P("Gong", ["gong"], .ordinaryWord, .personName)]),

        // CRM and sales.
        ConnectorService("HubSpot", listedAs: ["hubspot"], things: crm.union(["ticket", "tickets", "company"]),
                         [P("HubSpot", ["hubspot"])]),
        ConnectorService("Salesforce", listedAs: ["salesforce"],
                         things: crm.union(["opportunity", "opportunities", "case", "cases"]),
                         [P("Salesforce", ["salesforce"])]),
        ConnectorService("Attio", listedAs: ["attio"], things: crm.union(["record", "records"]),
                         [P("Attio", ["attio"])]),
        ConnectorService("Pipedrive", listedAs: ["pipedrive"], things: crm.union(["activity", "activities"]),
                         [P("Pipedrive", ["pipedrive"])]),
        ConnectorService("Zoho CRM", listedAs: ["zoho", "crm"], things: crm, [P("Zoho CRM", ["zoho", "crm"])]),
        ConnectorService("Apollo.io", listedAs: ["apollo"], things: ["contact", "contacts", "sequence", "sequences"], [
            P("Apollo.io", ["apollo", "io"]),
            P("Apollo.io", ["apollo"], .personName),
        ]),
        ConnectorService("Clay", listedAs: ["clay"], things: ["table", "tables"],
                         [P("Clay", ["clay"], .ordinaryWord, .personName)]),
        ConnectorService("Outreach", listedAs: ["outreach"], things: ["sequence", "sequences", "prospect", "prospects"],
                         [P("Outreach", ["outreach"], .ordinaryWord, .personName)]),
        ConnectorService("Klaviyo", listedAs: ["klaviyo"], things: ["campaign", "campaigns", "flow", "flows"],
                         [P("Klaviyo", ["klaviyo"])]),
        ConnectorService("Mailchimp", listedAs: ["mailchimp"], things: ["campaign", "campaigns", "audience"],
                         [P("Mailchimp", ["mailchimp"])]),

        // Design.
        ConnectorService("Figma", listedAs: ["figma"], things: ["file", "files", "frame", "frames"],
                         [P("Figma", ["figma"])]),
        ConnectorService("Canva", listedAs: ["canva"], things: ["design", "designs"], [P("Canva", ["canva"])]),
        ConnectorService("Miro", listedAs: ["miro"], things: ["board", "boards"], [P("Miro", ["miro"], .personName)]),
        ConnectorService("Lucid", listedAs: ["lucid"], things: ["diagram", "diagrams"], [
            P("Lucid", ["lucid"], .ordinaryWord, .personName),
            P("Lucidchart", ["lucidchart"]),
        ]),
        ConnectorService("Excalidraw", listedAs: ["excalidraw"], things: ["diagram", "diagrams", "drawing"],
                         [P("Excalidraw", ["excalidraw"])]),
        ConnectorService("Webflow", listedAs: ["webflow"], things: ["page", "pages", "site", "collection"],
                         [P("Webflow", ["webflow"])]),

        // Dev and deploy.
        ConnectorService("Sentry", listedAs: ["sentry"], things: ["issue", "issues", "alert", "alerts"],
                         [P("Sentry", ["sentry"], .ordinaryWord)]),
        ConnectorService("Vercel", listedAs: ["vercel"],
                         things: ["deployment", "deployments", "deploy", "project", "projects"],
                         [P("Vercel", ["vercel"])]),
        ConnectorService("Netlify", listedAs: ["netlify"], things: ["site", "sites", "deploy", "deploys", "deployment"],
                         [P("Netlify", ["netlify"])]),
        ConnectorService("Supabase", listedAs: ["supabase"], things: ["project", "projects", "database"],
                         [P("Supabase", ["supabase"])]),
        ConnectorService("Cloudflare", listedAs: ["cloudflare"], things: ["worker", "workers", "zone", "zones"],
                         [P("Cloudflare", ["cloudflare"])]),
        ConnectorService("Railway", listedAs: ["railway"], things: ["service", "services", "deployment", "deployments"],
                         [P("Railway", ["railway"], .ordinaryWord, .personName)]),
        ConnectorService("PagerDuty", listedAs: ["pagerduty"], things: ["incident", "incidents", "alert", "alerts"],
                         [P("PagerDuty", ["pagerduty"])]),
        ConnectorService("incident.io", listedAs: ["incident", "io"], things: ["incident", "incidents"],
                         [P("incident.io", ["incident", "io"])]),
        ConnectorService("Datadog", listedAs: ["datadog"], things: ["monitor", "monitors", "alert", "alerts"],
                         [P("Datadog", ["datadog"])]),

        // Analytics.
        ConnectorService("PostHog", listedAs: ["posthog"], things: ["insight", "insights", "flag", "flags"],
                         [P("PostHog", ["posthog"])]),
        ConnectorService("Mixpanel", listedAs: ["mixpanel"], things: ["event", "events", "cohort", "cohorts"],
                         [P("Mixpanel", ["mixpanel"])]),
        ConnectorService("Amplitude", listedAs: ["amplitude"], things: ["cohort", "cohorts"],
                         [P("Amplitude", ["amplitude"], .ordinaryWord, .personName)]),
        ConnectorService("BigQuery", listedAs: ["bigquery"], things: ["query", "queries", "dataset", "datasets"],
                         [P("BigQuery", ["bigquery"])]),
        ConnectorService("Snowflake", listedAs: ["snowflake"], things: ["query", "queries", "warehouse"],
                         [P("Snowflake", ["snowflake"], .ordinaryWord, .personName)]),

        // Support.
        ConnectorService("Intercom", listedAs: ["intercom"],
                         things: ["conversation", "conversations", "ticket", "tickets", "article", "articles"],
                         [P("Intercom", ["intercom"], .ordinaryWord)]),
        ConnectorService("Zoho Desk", listedAs: ["zoho", "desk"], things: ["ticket", "tickets"],
                         [P("Zoho Desk", ["zoho", "desk"])]),
        ConnectorService("Freshservice", listedAs: ["freshservice"], things: ["ticket", "tickets", "request", "requests"],
                         [P("Freshservice", ["freshservice"])]),

        // Commerce, finance and contracts.
        ConnectorService("Stripe", listedAs: ["stripe"],
                         things: ["invoice", "invoices", "payment", "payments", "refund", "refunds", "subscription",
                                  "subscriptions"],
                         [P("Stripe", ["stripe"], .ordinaryWord)]),
        ConnectorService("Shopify", listedAs: ["shopify"], things: ["product", "products", "order", "orders"],
                         [P("Shopify", ["shopify"])]),
        ConnectorService("QuickBooks", listedAs: ["quickbooks"],
                         things: ["invoice", "invoices", "bill", "bills", "expense", "expenses"],
                         [P("QuickBooks", ["quickbooks"])]),
        ConnectorService("Docusign", listedAs: ["docusign"], things: ["envelope", "envelopes", "agreement", "agreements"],
                         [P("Docusign", ["docusign"])]),
    ]

    /// The generic nouns that are no service's thing unless that service
    /// really calls them so: held against the list by
    /// `ActConnectRouteTests.genericNounsAreNoOnesThing`.
    public static let genericNouns: Set<String> = [
        "list", "lists", "story", "stories", "template", "templates", "design", "designs", "report", "reports",
        "table", "tables", "team", "teams", "meeting", "meetings", "note", "notes", "summary", "summaries", "update",
        "updates", "space", "spaces",
    ]

    /// Where a generic noun is that service's own term: Canva's designs,
    /// Clay's and Airtable's tables, Confluence's spaces (its service's too).
    public static let ownTermExceptions: [String: Set<String>] = [
        "Canva": ["design", "designs"],
        "Clay": ["table", "tables"],
        "Airtable": ["table"],
        "Atlassian": ["space", "spaces"],
    ]

    /// The service a listed connection is, by its display name.
    public static func service(listed connectionName: String) -> ConnectorService? {
        services.first { $0.isListed(as: connectionName) }
    }

    // MARK: - Each engine's Connect card (lane N of acting with ChatGPT, 2026-12-01)

    // The card names a service from its engine's directory and opens one
    // constant page of its engine's. Claude's are the list above and
    // claude.ai's connectors page — App's `ActWiring.connectorsPage`, byte for
    // byte. ChatGPT's Connect card is after 1.0 (decided 2026-12-01): it has
    // no page and no directory, so the card is never offered with it, and an
    // unconnected service gets a plain answer. Switches with no `default`, so
    // another engine decides each when it is added.

    /// The one page `Connect` opens for `engine`; `nil` where there is none.
    public static func connectorsPage(for engine: EngineID) -> String? {
        switch engine {
        case .claude: "https://claude.ai/settings/connectors"
        case .chatgpt: nil
        }
    }

    /// The services `engine`'s card may name: claude.ai's directory, or none.
    public static func services(for engine: EngineID) -> [ConnectorService] {
        switch engine {
        case .claude: services
        case .chatgpt: []
        }
    }

    /// Whether the words may get the Connect card with `engine` selected:
    /// only where it has a page to open and a directory to name from.
    public static func offersConnect(_ engine: EngineID) -> Bool {
        connectorsPage(for: engine) != nil && !services(for: engine).isEmpty
    }
}
