//  AnnouncementFixtures.swift — announcements for GlintUI's tests, made the
//  only way one can be made outside GlintCore: by the parser (M7).
//
//  `Announcement`'s initialiser is internal to GlintCore, so nothing in the
//  product can make one the parser would have refused; these tests go
//  through `AnnouncementFeed.parse` too.

import Foundation
import GlintCore

/// One announcement, parsed from the JSON a signed `notices.json` would
/// hold. A title or body the parser refuses is a test bug: it traps.
func announcement(_ id: String = "policy", title: String = "A provider changed its terms",
                  body: String = "Body.") -> Announcement
{
    let entry: [String: String] = ["id": id, "title": title, "body": body]
    let document: [String: Any] = ["sequence": 1, "announcements": [entry]]
    guard let data = try? JSONSerialization.data(withJSONObject: document),
          let parsed = try? AnnouncementFeed.parse(data), let first = parsed.announcements.first
    else { preconditionFailure("the fixture announcement \(id) does not parse") }
    return first
}
