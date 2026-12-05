//  PopoverChips.swift — the popover offers no chips from M10a (lane P2; the
//  plan's §2 row for the chips; DESIGN decision 327).
//
//  Typed requests are the way: the bare field takes the words, and `⌘1–⌘5`
//  went with the chips (decision 305). The actions stay in `actions.json`
//  and their code stays — Settings › Actions is hidden for 1.0, as decision
//  234 hid the act chips — so a later build can offer them again by
//  changing this one rule. `ActionsWiring.chips()` [App] hands what it made
//  through here (`AppOffersNoChipsGrepTests`), so the popover's chip row is
//  never drawn and no chip turn can start.

import Foundation

public enum PopoverChips {
    /// The chips a popover offers, of those `made` from the mode's actions:
    /// none, in M10a.
    public static func offered(_ made: [ChipItem]) -> [ChipItem] {
        _ = made
        return []
    }
}
