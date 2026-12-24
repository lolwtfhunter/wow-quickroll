-- Part 3 of the SavedVariables persistence workaround - runs AFTER
-- QuickRollSettingsDB_Restore.lua (the symlinked live save file, which
-- reassigns QuickRollSettingsDB to a brand-new table holding the real
-- saved data) but BEFORE QuickRoll.lua's own code. See QuickRollCapture.lua
-- for the full theory this is testing.
--
-- Merges the real saved data (currently sitting in the NEW table the
-- restore step just created) INTO the client's ORIGINAL table object
-- (captured by QuickRollCapture.lua before the restore step ran), then
-- points the global back at that original object - so whichever table the
-- client's own save mechanism is actually bound to is the one that ends up
-- both correctly populated AND the one QuickRoll.lua's own code (and any
-- later in-session mutation) continues to operate on, keeping them as the
-- same object for the rest of this session.
if type(_QuickRollOriginalTable) == "table" and _QuickRollOriginalTable ~= QuickRollSettingsDB then
    if type(QuickRollSettingsDB) == "table" then
        for k, v in pairs(QuickRollSettingsDB) do
            _QuickRollOriginalTable[k] = v
        end
    end
    QuickRollSettingsDB = _QuickRollOriginalTable
end
_QuickRollOriginalTable = nil
