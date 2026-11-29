/// Three-way merge of one note flag (`spec/RULES.md` section 5): the side that changed it wins.
public enum FlagMerge {
    /// Two booleans that both differ from the base agree, so this never conflicts. Without a recorded
    /// base (edits made before base flags existed) the local value stands, as it used to.
    public static func merge(base: Bool?, local: Bool, remote: Bool) -> Bool {
        guard let base else { return local }
        return local != base ? local : remote
    }
}
