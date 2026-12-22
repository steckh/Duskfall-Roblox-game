-- Duskfall QA: Robux purchases with pretend receipts, no real purchase (Studio
-- only; not part of the game). Set the workspace attribute QAStore before
-- Play. Results: workspace attribute ReceiptLog (ReceiptDone at the end).
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local DS, MS = require(SSS.DataService), require(SSS.MonetizationService)
local YES, LATER = Enum.ProductPurchaseDecision.PurchaseGranted, Enum.ProductPurchaseDecision.NotProcessedYet
local lines, bad = {}, 0
local function check(name: string, got: any, want: any)
	if got ~= want then bad += 1 end
	table.insert(lines, (got == want and "ok    " or "WRONG ") .. name .. (got ~= want and ("  got %s, want %s"):format(tostring(got), tostring(want)) or ""))
	workspace:SetAttribute("ReceiptLog", table.concat(lines, "\n"))
end

local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) do task.wait(0.2) end
local prof = DS:Get(p)
local ECHOES = 3749123542 -- 1,000 Echoes
local tag = "qa-" .. os.time() .. "-"
local function buy(id: string, product: number?) return MS._processReceipt({ PlayerId = p.UserId, PurchaseId = tag .. id, ProductId = product or ECHOES, CurrencySpent = 0 }) end

local e = prof.Echoes or 0
check("a purchase is granted", buy("a"), YES)
check("with its 1,000 Echoes", prof.Echoes, e + 1000)
check("the same receipt again is only confirmed", buy("a"), YES)
check("and pays nothing more", prof.Echoes, e + 1000)

local save = DS.Save
DS.Save = function() return false end
check("the save fails: not confirmed", buy("b"), LATER)
check("the Echoes are there already", prof.Echoes, e + 2000)
check("asked again, still not saved: not confirmed", buy("b"), LATER)
check("and nothing is paid twice", prof.Echoes, e + 2000)
DS.Save = save
check("the save works again: confirmed", buy("b"), YES)
check("still paid once", prof.Echoes, e + 2000)
check("confirmed for good", buy("b"), YES)
check("an unknown product is never confirmed", buy("c", 1), LATER)
check("a player who left is never confirmed", MS._processReceipt({ PlayerId = 1, PurchaseId = tag .. "d", ProductId = ECHOES }), LATER)
table.insert(lines, bad == 0 and "ALL RIGHT" or (bad .. " WRONG"))
workspace:SetAttribute("ReceiptLog", table.concat(lines, "\n"))
workspace:SetAttribute("ReceiptDone", true)
