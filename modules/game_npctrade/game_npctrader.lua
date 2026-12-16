controllerNpcTrader = Controller:new()
controllerNpcTrader.widthConsole = controllerNpcTrader.DEFAULT_CONSOLE_WIDTH
controllerNpcTrader.creatureName = ""
controllerNpcTrader.outfit = nil
controllerNpcTrader.buttons = {}
controllerNpcTrader.isTradeOpen = false
controllerNpcTrader.legacyMode = false
controllerNpcTrader.npcTalkConnected = false

function controllerNpcTrader:isLegacyMode()
    return self.legacyMode
end

-- A shop that trades in something other than gold announces itself over this,
-- right after the shop list: "<label>|<balance>". The goods packet only ever
-- carries the player's gold (protocolgame.cpp, sendSaleItemList), so without
-- this the window would price everything in "gold" and show the player's coin
-- purse next to costs denominated in task points or hourly tokens.
local SHOP_CURRENCY_OPCODE = 203

-- The bank half of the player's gold, sent straight after the goods packet on
-- every refresh (SHOP_BANK_BALANCE_OPCODE, src/const.h). An NPC pays out of the
-- purse first and the bank for the rest, so the goods packet's one money field
-- is only half of what the shop will take.
local SHOP_BANK_BALANCE_OPCODE = 204

-- What each item in the open shop does, shown when it is hovered. Sent after
-- the shop list, one "<clientId>|<text>" line per item; the goods packet has
-- no room for it.
local SHOP_ITEM_INFO_OPCODE = 206

-- The Buyback tab's list (OTSERV data/buyback/buyback.lua): JSON, sent when a
-- buyback NPC's window opens and after every sale and buyback. Requests go back on
-- the same opcode from npc_legacy_ui.lua.
local BUYBACK_OPCODE = 121

local function onBuyback(protocol, code, buffer)
    if not (controllerNpcTrader:isLegacyMode() and setShopBuyback) then
        return true
    end
    local ok, payload = pcall(json.decode, buffer)
    if ok and type(payload) == 'table' and payload.action == 'buyback' then
        setShopBuyback(payload)
    end
    return true
end

local function onShopItemInfo(protocol, code, buffer)
    if not (controllerNpcTrader:isLegacyMode() and setShopItemInfo) then
        return true
    end

    local info = {}
    for line in string.gmatch(buffer, '[^\n]+') do
        local clientId, text = string.match(line, '^(%d+)|(.*)$')
        if clientId then
            info[tonumber(clientId)] = text
        end
    end
    setShopItemInfo(info)
    return true
end

local function onShopBankBalance(protocol, code, buffer)
    if controllerNpcTrader:isLegacyMode() and setShopBankBalance then
        setShopBankBalance(tonumber(buffer))
    end
    return true
end

local function onShopCurrency(protocol, code, buffer)
    local label, balance = string.match(buffer, "^(.-)|(.*)$")
    if not label then
        return false
    end

    -- Only the legacy window reads this; the redesigned one still prices in
    -- gold and is unreachable on this protocol anyway.
    if controllerNpcTrader:isLegacyMode() and setShopCurrency then
        setShopCurrency(label, tonumber(balance))
    end
    return true
end

function controllerNpcTrader:onInit()
    ProtocolGame.registerExtendedOpcode(SHOP_CURRENCY_OPCODE, onShopCurrency)
    ProtocolGame.registerExtendedOpcode(SHOP_BANK_BALANCE_OPCODE, onShopBankBalance)
    ProtocolGame.registerExtendedOpcode(SHOP_ITEM_INFO_OPCODE, onShopItemInfo)
    ProtocolGame.registerExtendedOpcode(BUYBACK_OPCODE, onBuyback)
end

function controllerNpcTrader:onGameStart()
    self.legacyMode = not g_game.getFeature(GameNpcWindowRedesign)
    if self:isLegacyMode() then
        self:legacy_init()
    end

    self:registerEvents(g_game, {
        onNpcChatWindow = function(data)
            onNpcChatWindow(data)
        end,
        onOpenNpcTrade = function(...)
            self:startEquippedImbuementsTracking()
            if self:isLegacyMode() then
                onOpenNpcTrade(...)
            else
                self:onOpenNpcTrade(...)
            end
        end,
        onPlayerGoods = function(money, items)
            if self:isLegacyMode() then
                onPlayerGoods(money, items)
            else
                self:onPlayerGoods(money, items)
            end
        end,
        onUpdateImbuementTracker = function(items)
            self:onUpdateEquippedImbuements(items)
        end,
        onNpcChatWindowClose = function()
            self:stopEquippedImbuementsTracking()
            if self:isLegacyMode() then
                self:legacy_hide()
            else
                self:onCloseNpcTrade()
            end
        end,
        onCloseNpcTrade = function()
            self:stopEquippedImbuementsTracking()
            if self:isLegacyMode() then
                self:legacy_hide()
            else
                self:onCloseNpcTrade()
            end
        end
    })
end

function controllerNpcTrader:connectNpcTalkEvent()
    if self:isLegacyMode() or self.npcTalkConnected then
        return
    end

    connect(g_game, {
        onTalk = onNpcTalk
    })
    self.npcTalkConnected = true
end

function controllerNpcTrader:disconnectNpcTalkEvent()
    if not self.npcTalkConnected then
        return
    end

    disconnect(g_game, {
        onTalk = onNpcTalk
    })
    self.npcTalkConnected = false
end

function controllerNpcTrader:onTerminate()
    ProtocolGame.unregisterExtendedOpcode(SHOP_CURRENCY_OPCODE, onShopCurrency)
    ProtocolGame.unregisterExtendedOpcode(SHOP_BANK_BALANCE_OPCODE, onShopBankBalance)
    ProtocolGame.unregisterExtendedOpcode(SHOP_ITEM_INFO_OPCODE, onShopItemInfo)
    ProtocolGame.unregisterExtendedOpcode(BUYBACK_OPCODE, onBuyback)
    if self:isLegacyMode() then
        self:legacy_terminate()
    else
        self:onCloseNpcTrade()
    end
end

function controllerNpcTrader:onGameEnd()
    if self:isLegacyMode() then
        self:legacy_hide()
    else
        self:onCloseNpcTrade()
    end
end

function controllerNpcTrader:onCloseNpcTrade()
    if self:isLegacyMode() then
        self:legacy_hide()
    else
        self:disconnectNpcTalkEvent()
        if controllerNpcTrader.ui and controllerNpcTrader.ui:isVisible() then
            controllerNpcTrader:unloadHtml()
        end
        controllerNpcTrader.isTradeOpen = false
        if controllerNpcTrader.sellAllWithDelayEvent then
            removeEvent(controllerNpcTrader.sellAllWithDelayEvent)
            controllerNpcTrader.sellAllWithDelayEvent = nil
        end
        -- Clean up state
        controllerNpcTrader.buyItems = {}
        controllerNpcTrader.sellItems = {}
        controllerNpcTrader.playerItems = {}
        controllerNpcTrader.playerMoney = nil
        controllerNpcTrader.selectedItem = nil
        controllerNpcTrader.tradeItems = {}
        controllerNpcTrader.currentList = {}
        controllerNpcTrader.allTradeItems = {}
    end
end

function sellAll(...) -- Vbot Call
    if controllerNpcTrader:isLegacyMode() then
        sellAllLegacy(...)
    else
        controllerNpcTrader:sellAll(...)
    end
end

function isTrading(...) -- Vbot Call
    if controllerNpcTrader:isLegacyMode() then
        return isTradingLegacy(...)
    end

    return controllerNpcTrader.isTradeOpen == true
end

function getSellItems(...) -- Vbot Call
    if controllerNpcTrader:isLegacyMode() then
        return getSellItemsLegacy(...)
    end

    return controllerNpcTrader.sellItems or {}
end

function getBuyItems(...) -- Vbot Call
    if controllerNpcTrader:isLegacyMode() then
        return getBuyItemsLegacy(...)
    end

    return controllerNpcTrader.buyItems or {}
end

function getSellQuantity(item) -- Vbot Call
    if controllerNpcTrader:isLegacyMode() then
        return getSellQuantityLegacy(item)
    end

    if type(item) == 'number' then
        item = Item.create(item)
    end

    return controllerNpcTrader:getSellQuantity(item)
end

function canTradeItem(item) -- Vbot Call
    if controllerNpcTrader:isLegacyMode() then
        return canTradeItemLegacy(item)
    end

    if type(item) == 'number' then
        item = Item.create(item)
    end

    local tradeEntry = item
    if item and not item.ptr then
        for _, entry in ipairs(controllerNpcTrader.sellItems or {}) do
            if entry.ptr:getId() == item:getId() and entry.ptr:getSubType() == item:getSubType() then
                tradeEntry = entry
                break
            end
        end

        if tradeEntry == item then
            for _, entry in ipairs(controllerNpcTrader.buyItems or {}) do
                if entry.ptr:getId() == item:getId() and entry.ptr:getSubType() == item:getSubType() then
                    tradeEntry = entry
                    break
                end
            end
        end
    end

    if not tradeEntry or not tradeEntry.ptr then
        return false
    end

    return controllerNpcTrader:canTradeItem(tradeEntry)
end

function closeNpcTrade(...) -- Vbot Call
    if controllerNpcTrader:isLegacyMode() then
        return closeNpcTradeLegacy(...)
    end

    return g_game.closeNpcTrade()
end
