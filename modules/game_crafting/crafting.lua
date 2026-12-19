local CODE = 108

local window = nil
local categories = nil
local craftPanel = nil
local itemsList = nil
local refineInput = nil
local refineInputHint = nil
local refineInputPos = nil
-- What was slotted, as much of it as the client can see. A container item has
-- no stable instance id here -- Item exposes getId, getCountOrSubType and
-- getTier and nothing that survives a move -- so this is a fingerprint, and it
-- cannot tell two identical items apart. It does not have to: it only has to
-- notice that the index now holds something ELSE.
local refineInputSig = nil

-- The slotted item's tooltip, docked beside the window and redrawn after every
-- roll (game_itemtooltip.requestPreview). Lives in rootWidget, not the window,
-- because it sits outside the window's rect.
local refinePreview = nil
local PREVIEW_GAP = 2
local PREVIEW_DELAY = 250
local previewEvent = nil

-- Declared up here rather than beside revalidateRefineInput: a local is only in
-- scope for functions defined BELOW it, and onExtendedOpcode -- which sits
-- earlier in this file -- has to fingerprint the item the server re-points to.
local function itemSignature(item)
  if not item then
    return nil
  end

  return {id = item:getId(), count = item:getCountOrSubType(), tier = item:getTier()}
end

local function signatureMatches(item, signature)
  return item ~= nil and signature ~= nil
    and item:getId() == signature.id
    and item:getCountOrSubType() == signature.count
    and item:getTier() == signature.tier
end

local craftAmount = nil
local craftAmountLabel = nil

local selectedCategory = nil
local selectedCraftId = nil
local Crafts = {weaponsmith = {}, armorsmith = {}, alchemist = {}, tools = {}, enchanter = {}, jeweller = {}}
local money = 0
local craftingButton = nil

-- Material counts used to be read once, when the client asked for the recipe
-- lists on login, and again only when a crafting station was used or something
-- was crafted. An item picked up after that was invisible to the window, which
-- kept showing what the player held at login. Everything below is the resync.
--
-- Debounced: emptying a corpse fires one container event per item, and each one
-- would otherwise be its own round trip.
local REFRESH_DELAY = 250

-- Container events only fire for containers that are actually OPEN, so loot
-- landing in a closed backpack changes nothing the client can see. This is the
-- backstop for that, and it runs only while the window is on screen.
local REFRESH_INTERVAL = 2000

local refreshEvent = nil
local refreshTicker = nil

function requestRefresh()
  if refreshEvent then
    return
  end

  refreshEvent = scheduleEvent(function()
    refreshEvent = nil

    local protocolGame = g_game.getProtocolGame()
    if not window or not protocolGame then
      return
    end

    -- The visible tab only. The others are not on screen and each is its
    -- own message; selectCategory asks again when the player switches.
    protocolGame:sendExtendedOpcode(CODE, json.encode({
      action = "refresh",
      data = selectedCategory and {category = selectedCategory} or nil
    }))
  end, REFRESH_DELAY)
end

local function onItemsChanged()
  if window and window:isVisible() then
    -- Immediately, not on the next server round trip: the slot resolves from
    -- the live container the client already holds, so there is nothing to wait
    -- for and a stale item should never be on screen for even one frame.
    revalidateRefineInput()
    requestRefresh()
    -- A crystal used on the slotted item straight from the bag changes it
    -- without a refineInput message, so any item change re-asks, debounced.
    schedulePreview()
  end
end

local function startRefreshTicker()
  if refreshTicker then
    return
  end

  refreshTicker = cycleEvent(function()
    if window and window:isVisible() then
      -- Backstop for anything that empties the slot without firing a container
      -- event -- a relog, a container reopened at a different id.
      revalidateRefineInput()
      requestRefresh()
    end
  end, REFRESH_INTERVAL)
end

local function stopRefreshTicker()
  removeEvent(refreshTicker)
  refreshTicker = nil
end

function init()
  connect(
    g_game,
    {
      onGameStart = create,
      onGameEnd = destroy
    }
  )

  ProtocolGame.registerExtendedOpcode(CODE, onExtendedOpcode)

  -- Anything that changes what the player is carrying re-pulls the counts while
  -- the window is open. Container covers the backpack, LocalPlayer the worn
  -- slots; both are class-level connects, the same way game_containers and
  -- game_npctrade take these.
  connect(LocalPlayer, {onInventoryChange = onItemsChanged})
  connect(Container, {
    onAddItem = onItemsChanged,
    onRemoveItem = onItemsChanged,
    onUpdateItem = onItemsChanged,
    -- Closing the container the slotted item lives in empties the slot without
    -- touching any item, so none of the three above would fire.
    onClose = onItemsChanged
  })

  -- No keybind and no topbar button: the window opens only when the server
  -- says so -- when the player uses an anvil (crafting_registration.lua on the
  -- server) -- and the server closes it again when they walk away from it.

  if g_game.isOnline() then
    create()
  end
end

function terminate()
  disconnect(
    g_game,
    {
      onGameStart = create,
      onGameEnd = destroy
    }
  )

  ProtocolGame.unregisterExtendedOpcode(CODE, onExtendedOpcode)

  disconnect(LocalPlayer, {onInventoryChange = onItemsChanged})
  disconnect(Container, {
    onAddItem = onItemsChanged,
    onRemoveItem = onItemsChanged,
    onUpdateItem = onItemsChanged,
    onClose = onItemsChanged
  })

  if craftingButton then
    craftingButton:destroy()
    craftingButton = nil
  end

  destroy()
end

function create()
  if window then
    return
  end

  window = g_ui.displayUI("crafting")
  window:hide()

  categories = window:getChildById("categories")
  craftPanel = window:getChildById("craftPanel")
  itemsList = window:getChildById("itemsList")

  refineInput = craftPanel:getChildById("refineInput")
  refineInputHint = craftPanel:getChildById("refineInputHint")

  local tooltips = modules.game_itemtooltip
  refinePreview = tooltips and tooltips.createPreviewWidget(rootWidget)
  if refinePreview then
    -- The preview resizes itself on every draw, so both moving the window and
    -- a redraw re-place it.
    connect(window, {onGeometryChange = placePreview})
    connect(refinePreview, {onGeometryChange = placePreview})
  end

  craftAmount = craftPanel:getChildById("craftAmount")
  craftAmountLabel = craftPanel:getChildById("craftAmountLabel")
  craftAmount.onValueChange = function()
    renderCraftAmount()
  end

  -- Same shape game_actionbar uses for its slots: the drag manager offers the
  -- dragged widget, and currentDragThing is the Thing under it.
  refineInput.onDrop = function(self, draggedWidget, mousePos)
    if not draggedWidget or not draggedWidget.currentDragThing then
      return false
    end

    local thing = draggedWidget.currentDragThing
    if not thing:isItem() then
      return false
    end

    setRefineInput(thing)
    return true
  end

  refineInput.onMouseRelease = function(self, mousePos, mouseButton)
    if mouseButton == MouseRightButton then
      setRefineInput(nil)
      return true
    end
    return false
  end

  local protocolGame = g_game.getProtocolGame()
  if protocolGame then
    protocolGame:sendExtendedOpcode(CODE, json.encode({action = "fetch"}))
  end
end

function destroy()
  stopRefreshTicker()
  removeEvent(refreshEvent)
  refreshEvent = nil
  removeEvent(previewEvent)
  previewEvent = nil

  if refinePreview then
    if modules.game_itemtooltip then
      modules.game_itemtooltip.clearPreview(refinePreview)
    end
    if not refinePreview:isDestroyed() then
      refinePreview:destroy()
    end
    refinePreview = nil
  end

  if window then
    categories = nil
    craftPanel = nil
    itemsList = nil
    -- Cleared with the rest: these point into the window that is about to be
    -- destroyed, and selectCategory would touch them again on the next login.
    refineInput = nil
    refineInputHint = nil
    -- Both cleared with the widgets: they describe a slot in the session that
    -- is ending, and carrying them into the next login would have the first
    -- revalidate reasoning about a container that is no longer open.
    refineInputPos = nil
    refineInputSig = nil
    craftAmount = nil
    craftAmountLabel = nil

    selectedCategory = nil
    selectedCraftId = nil
    Crafts = {weaponsmith = {}, armorsmith = {}, alchemist = {}, tools = {}, enchanter = {}, jeweller = {}}

    window:destroy()
    window = nil
  end
end

function onExtendedOpcode(protocol, code, buffer)
  local status, json_data =
    pcall(
    function()
      return json.decode(buffer)
    end
  )

  if not status then
    -- json_data is pcall's error message here; `data` is the payload local
    -- declared below, which is still nil at this point -- concatenating it
    -- threw a second error out of the opcode handler instead of logging.
    g_logger.error("[Crafting] JSON error: " .. tostring(json_data))
    return false
  end

  if type(json_data) ~= "table" then
    return false
  end

  -- destroy() clears the window and every widget local with it on onGameEnd,
  -- and a payload still in the socket buffer can land after that. create()
  -- builds the window before it asks for anything, so nothing legitimate is
  -- dropped here.
  if not window then
    return false
  end

  local action = json_data.action
  -- "money" carries a bare number here; every other action carries a table.
  local data = json_data.data
  if action ~= "money" and action ~= "crafted" and action ~= "show" and action ~= "close"
      and type(data) ~= "table" then
    return false
  end

  if action == "fetch" then
    if type(data.category) ~= "string" then
      return false
    end
    -- The refining list is re-sent every time the slot changes, so the server
    -- flags the first message of a set as a replacement. Without it each
    -- re-send would stack another copy of the same functions.
    if data.reset or not Crafts[data.category] then
      Crafts[data.category] = {}
    end
    for i = 1, #(data.crafts or {}) do
      table.insert(Crafts[data.category], data.crafts[i])
    end
    if data.category == selectedCategory then
      rebuildItemsList()
    end
    if data.category == "weaponsmith" and not selectedCategory then
      selectCategory("weaponsmith")
      selectItem(1)
    end
  elseif action == "materials" then
    local list = Crafts[data.category]
    if not list or type(data.from) ~= "number" or type(data.materials) ~= "table" then
      return
    end

    for i = 1, #data.materials do
      local material = data.materials[i]
      -- The recipe this index names may be gone: the refining tab rebuilds its
      -- own list whenever the slot changes, so a chunk can land against a list
      -- the client has already replaced.
      local craft = list[data.from + i - 1]
      if craft and type(craft.materials) == "table" and type(material) == "table" then
        for x = 1, #material do
          local mats = craft.materials[x]
          if mats then
            mats.player = material[x]
          end
        end
      end
    end

    -- Redraw when the chunk actually covers the recipe on screen. This was
    -- keyed on from == 1, and the server pages at ten, so refreshed counts for
    -- anything past the tenth recipe reached the table and never the window --
    -- the Furnace tab had twenty-one recipes.
    --
    -- renderCraftAmount rather than selectItem: selectItem resets the batch
    -- slider to one, which a refresh arriving mid-craft would now do out from
    -- under the player.
    local last = data.from + #data.materials - 1
    if window and window:isVisible() and selectedCategory == data.category
        and selectedCraftId and selectedCraftId >= data.from and selectedCraftId <= last then
      renderCraftAmount()
    end
  elseif action == "money" then
    money = data
    craftPanel:recursiveGetChildById("playerMoney"):setText(comma_value(money))
  elseif action == "show" then
    selectItem(selectedCraftId)
    show()
  elseif action == "close" then
    hide()
  elseif action == "refineInput" then
    -- Authoritative slot state. The drop handler fills the slot optimistically,
    -- so this is what clears it when the server refused the item, and when an
    -- upgrade destroyed it. Anything else and the slot is simply re-pointed at
    -- the live item, which is how it survives a roll without being re-dropped.
    if data and (data.clientId or 0) == 0 then
      refineInputPos = nil
      refineInputSig = nil
      setRefineItemInfo(nil, nil, nil)
    else
      -- Adopt the server's coordinates rather than keeping the ones sent at
      -- drop time. A craft consumes shards out of the same container, and if
      -- they sat ahead of the item everything after them shifts down a slot --
      -- the server re-finds the item by identity, and this is how that
      -- correction reaches the widget instead of it re-resolving a stale index
      -- and drawing the neighbour.
      if data.container and data.slot then
        refineInputPos = {x = 0xFFFF, y = data.container + 0x40, z = data.slot}

        -- Re-fingerprint against whatever the server just pointed at. Without
        -- this the signature still describes the item as it was BEFORE the
        -- roll -- a refine changes the tier, an upgrade can change the id --
        -- and the next revalidate would read the correction as a stranger and
        -- throw the slot away.
        local container = g_game.getContainers()[data.container]
        refineInputSig = itemSignature(container and container:getItem(data.slot) or nil)
      end
      setRefineItemInfo(data.upgrade, data.rarityName, data.rarity)
    end
    refreshRefineInput()
    -- Sent after every drop, clear and roll, so this is where the preview
    -- learns the item changed.
    updatePreview()
  elseif action == "crafted" then
    onItemCrafted()
  end
end

function onItemCrafted()
  if selectedCategory and selectedCraftId then
    local craft = Crafts[selectedCategory][selectedCraftId]
    if craft then
      for i = 1, #craft.materials do
        local materialWidget = craftPanel:getChildById("craftLine" .. i)
        materialWidget:setImageSource("/images/crafting/craft_line" .. i .. "on")
        scheduleEvent(
          function()
            materialWidget:setImageSource("/images/crafting/craft_line" .. (i == 2 and 5 or i))
          end,
          850
        )
      end
      local button = craftPanel:getChildById("craftButton")
      button:disable()
      scheduleEvent(
        function()
          button:enable()
        end,
        860
      )
    end
  end
end

function onSearch()
  scheduleEvent(
    function()
      local searchInput = window:recursiveGetChildById("searchInput")
      local text = searchInput:getText():lower()
      if text:len() >= 1 then
        local children = itemsList:getChildCount()
        for i = children, 1, -1 do
          local child = itemsList:getChildByIndex(i)
          local name = child:getChildById("name"):getText():lower()
          if name:find(text) then
            child:show()
            child:focus()
            selectItem(i)
          else
            child:hide()
          end
        end
      else
        local children = itemsList:getChildCount()
        for i = children, 1, -1 do
          local child = itemsList:getChildByIndex(i)
          child:show()
          child:focus()
          selectItem(i)
        end
      end
    end,
    25
  )
end

-- Per-tab name for the list panel. Keyed on the internal category id, which is
-- unchanged -- only the tab labels in crafting.otui were renamed.
local DEFAULT_LIST_TITLE = "Craftable Items"
local LIST_TITLES = {
  weaponsmith = "Refining"
}

-- The tab that refines instead of crafting. Must match Refining.category on
-- the server (data/crafting/refining.lua).
local REFINE_CATEGORY = "weaponsmith"

-- Tabs that modify a slotted item instead of producing one, and so show the
-- input slot. Both keys must match a system's .category server-side --
-- Refining.category and Socketing.category. The category travels with every
-- setInput message so the server knows which of the two owns the slot.
local INPUT_CATEGORIES = {
  [REFINE_CATEGORY] = true,
  jeweller = true,
}

-- The "Based on N" line beside the craft button. Only refining sends a basis;
-- every other tab leaves it blank.
function setRefineBasis(value)
  local label = craftPanel and craftPanel:recursiveGetChildById("refineBasis")
  if label then
    label:setText(value and ("Based on " .. value) or "")
  end
end

-- Points the slot at the item that is really in the backpack rather than at a
-- copy of its sprite.
--
-- setItem, not setItemId: the Item carries its own position, and that is what
-- lets hovering the slot fetch the server-side tooltip and show the item's real
-- (upgraded) stats -- UIItem:onHoverChange calls game_itemtooltip.requestTooltip
-- before it checks isVirtual, so a virtual slot still gets a tooltip as long as
-- it holds a real item.
--
-- Re-resolved from the container every time rather than held onto: refining
-- rewrites the item's attributes in place and the container re-sends that slot
-- afterwards, so the Item the drop handed over goes stale.
-- Upgrade level and rarity either side of the slot. The rarity colour comes
-- from game_itemtooltip so the word matches the colour the tooltip paints for
-- the same item.
function setRefineItemInfo(upgrade, rarityName, rarityId)
  if not craftPanel then
    return
  end

  local upgradeLabel = craftPanel:getChildById("refineUpgrade")
  if upgradeLabel then
    upgradeLabel:setText(upgrade and ("+" .. upgrade) or "")
  end

  local rarityLabel = craftPanel:getChildById("refineRarity")
  if rarityLabel then
    rarityLabel:setText(rarityName or "")
    local color = rarityId and modules.game_itemtooltip
      and modules.game_itemtooltip.getRarityColor(rarityId)
    rarityLabel:setColor(color or "#afafaf")
  end
end

function updatePreview()
  local tooltips = modules.game_itemtooltip
  if not refinePreview or not tooltips then
    return
  end

  local item = refineInputPos and refineInput and refineInput:getItem() or nil
  if item and window and window:isVisible() then
    tooltips.requestPreview(refinePreview, item)
  else
    tooltips.clearPreview(refinePreview)
  end
end

function schedulePreview()
  if previewEvent or not refineInputPos then
    return
  end
  previewEvent = scheduleEvent(function()
    previewEvent = nil
    updatePreview()
  end, PREVIEW_DELAY)
end

-- Right of the window, top level with the crafting panel; left of it when the
-- screen has no room on the right.
function placePreview()
  if not refinePreview or refinePreview:isDestroyed() or not window then
    return
  end

  local rect = window:getRect()
  local size = refinePreview:getSize()
  local x = rect.x + rect.width + PREVIEW_GAP
  if x + size.width > g_window.getWidth() then
    x = rect.x - size.width - PREVIEW_GAP
  end
  local y = craftPanel and craftPanel:getY() or rect.y
  y = math.min(y, g_window.getHeight() - size.height)
  refinePreview:setPosition({x = math.max(0, x), y = math.max(0, y)})
end

function refreshRefineInput()
  if not refineInput then
    return
  end

  if not refineInputPos then
    refineInput:setItem(nil)
    return
  end

  local container = g_game.getContainers()[refineInputPos.y - 0x40]
  refineInput:setItem(container and container:getItem(refineInputPos.z) or nil)
end

-- The slot remembers a container index, never the item, so the index alone is
-- not enough to know what is in it. Two things go wrong on their own:
--
--   the index empties  -- item dragged out, sold, consumed, container closed
--   the index survives but now holds something ELSE -- the player reordered
--                         the bag, or removed an item ahead of this one and
--                         everything after it slid down a slot
--
-- The second is the one that put a stranger in the slot. Checking the
-- fingerprint catches both, and a move within the same container is repaired by
-- finding the item again rather than dropping it.
--
-- Clearing locally would not be enough either: the server holds the same stale
-- reference and would price or socket against it, so both paths go back through
-- setRefineInput, which tells it.
function revalidateRefineInput()
  if not refineInput or not refineInputPos then
    return
  end

  local container = g_game.getContainers()[refineInputPos.y - 0x40]
  local item = container and container:getItem(refineInputPos.z) or nil

  if signatureMatches(item, refineInputSig) then
    refreshRefineInput()
    return
  end

  -- Moved, most likely within the bag it was already in, so look there before
  -- giving up. First match wins: two identical items in one container are
  -- indistinguishable from here, and picking either is better than showing a
  -- weapon the player never slotted.
  if container then
    for slot = 0, container:getCapacity() - 1 do
      if signatureMatches(container:getItem(slot), refineInputSig) then
        setRefineInput(container:getItem(slot))
        return
      end
    end
  end

  setRefineInput(nil)
  setRefineItemInfo(nil, nil, nil)
end

-- Tells the server which item is slotted, or that the slot was cleared, and
-- remembers where it is so the slot can be re-pointed at the live item after a
-- roll. The position is the protocol one the client already keeps on every
-- item: a container item carries {0xFFFF, containerId | 0x40, slot}
-- (src/client/container.h:37), which is what the server decodes.
function setRefineInput(thing)
  if not refineInput then
    return
  end

  local protocolGame = g_game.getProtocolGame()
  if not protocolGame then
    return
  end

  if thing then
    refineInputPos = thing:getPosition()
    refineInputSig = itemSignature(thing)
    refreshRefineInput()

    protocolGame:sendExtendedOpcode(CODE, json.encode({
      action = "setInput",
      data = {
        -- Names the tab so the server hands the slot to Refining or Socketing.
        category = selectedCategory,
        position = {x = refineInputPos.x, y = refineInputPos.y, z = refineInputPos.z}
      }
    }))
  else
    refineInputPos = nil
    refineInputSig = nil
    refreshRefineInput()
    updatePreview()
    protocolGame:sendExtendedOpcode(CODE, json.encode({
      action = "setInput",
      data = {category = selectedCategory}
    }))
  end
end

function selectCategory(category)
  if selectedCategory then
    local oldCatBtn = categories:getChildById(selectedCategory .. "Cat")
    if oldCatBtn then
      oldCatBtn:setOn(false)
    end
  end

  local newCatBtn = categories:getChildById(category .. "Cat")
  if newCatBtn then
    newCatBtn:setOn(true)
    selectedCategory = category

    -- The list panel carries one static title in crafting.otui, shared by every
    -- tab, so a per-tab name has to be set here.
    itemsList:setText(LIST_TITLES[category] or DEFAULT_LIST_TITLE)

    -- Leaving the tab drops the slot so the server is not still pricing an
    -- item nothing on screen refers to.
    local refining = INPUT_CATEGORIES[category] == true
    if refineInput then
      refineInput:setVisible(refining)
      refineInputHint:setVisible(refining)
      if not refining then
        setRefineInput(nil)
        setRefineItemInfo(nil, nil, nil)
      end
    end

    itemsList:destroyChildren()

    selectedCraftId = nil

    for i = 1, 6 do
      local materialWidget = craftPanel:getChildById("material" .. i)
      materialWidget:setItem(nil)
      materialWidget:removeTooltip()
      craftPanel:getChildById("count" .. i):setText("")
    end

    craftPanel:getChildById("craftOutcome"):setItem(nil)
    craftPanel:recursiveGetChildById("totalCost"):setText("")
    setRefineBasis(nil)

    rebuildItemsList()

    -- Only the visible tab is refreshed, so the new one is pulled on arrival.
    requestRefresh()
  end
end

-- Builds the rows for the selected category.
--
-- Split out of selectCategory so a fetch can refresh the list in place.
-- Refining re-sends its list every time the slot changes, and the rows used to
-- be built only inside selectCategory -- so after dropping an item you had to
-- click the tab again before anything appeared.
function rebuildItemsList()
  if not itemsList or not selectedCategory or not Crafts[selectedCategory] then
    return
  end

  itemsList:destroyChildren()

  local list = Crafts[selectedCategory]
  for i = 1, #list do
    local craft = list[i]
    local w = g_ui.createWidget("ItemListItem")
    w:setId(i)
    w:getChildById("item"):setItemId(craft.clientId)
    w:getChildById("name"):setText(craft.name)
    -- Refining rows carry their own second line ("Max ilvl N"). The other tabs
    -- send no subtitle and keep the required-level text.
    w:getChildById("level"):setText(craft.subtitle or ("Required Level " .. craft.level))
    -- Set on the row and on its icon: the icon is a child widget and swallows
    -- the hover, so a tooltip on the row alone never shows when the pointer is
    -- over the crystal itself.
    if craft.description then
      w:setTooltip(craft.description)
      w:getChildById("item"):setTooltip(craft.description)
    end
    itemsList:addChild(w)
  end

  -- Hold the current selection across a re-send where it still exists, so a
  -- reprice does not bounce the panel back to the first row.
  local keep = selectedCraftId
  if not (keep and list[keep]) then
    keep = (#list > 0) and 1 or nil
  end

  if keep then
    local w = itemsList:getChildByIndex(keep)
    if w then
      w:focus()
    end
  end
  selectItem(keep)
end

-- How many the slider is asking for. One whenever the recipe is single, so
-- every multiplication below is safe to apply unconditionally.
function getCraftAmount()
  local craft = Crafts[selectedCategory] and Crafts[selectedCategory][selectedCraftId]
  if not craft or (craft.maxBatch or 1) <= 1 or not craftAmount then
    return 1
  end

  return math.max(1, craftAmount:getValue())
end

-- Everything on the panel that scales with the batch. Called on selection and
-- again on every slider move, so the materials, the total and the outcome
-- stack all agree with the number being asked for.
function renderCraftAmount()
  local craft = Crafts[selectedCategory] and Crafts[selectedCategory][selectedCraftId]
  if not craft then
    return
  end

  local amount = getCraftAmount()

  for i = 1, 6 do
    local materialWidget = craftPanel:getChildById("material" .. i)
    materialWidget:setItem(nil)
    materialWidget:removeTooltip()
    craftPanel:getChildById("count" .. i):setText("")
  end

  for i = 1, #craft.materials do
    local material = craft.materials[i]
    local needed = material.count * amount
    local materialWidget = craftPanel:getChildById("material" .. i)
    materialWidget:setItemId(material.id)
    if material.name and material.name ~= "" then
      materialWidget:setTooltip((material.name:gsub("^%l", string.upper)))
    end

    local count = craftPanel:getChildById("count" .. i)
    count:setText(material.player .. "\n" .. needed)
    count:setColor(material.player >= needed and "#FFFFFF" or "#FF0000")
  end

  local outcome = craftPanel:getChildById("craftOutcome")
  outcome:setItemId(craft.clientId)
  outcome:setItemCount(craft.count * amount)
  outcome:setTooltip(craft.description or "")

  craftPanel:recursiveGetChildById("totalCost"):setText(comma_value(craft.cost * amount))
  setRefineBasis(craft.basedOn)

  if craftAmountLabel and craftAmountLabel:isVisible() then
    craftAmountLabel:setText("Amount: " .. amount)
  end
end

function selectItem(id)
  local craftId = tonumber(id)
  local craft = Crafts[selectedCategory] and Crafts[selectedCategory][craftId]

  for i = 1, 6 do
    local materialWidget = craftPanel:getChildById("material" .. i)
    materialWidget:setItem(nil)
    materialWidget:removeTooltip()
    craftPanel:getChildById("count" .. i):setText("")
  end

  -- A category can legitimately have zero recipes configured yet (see
  -- data/crafting/<profession>.lua on the server -- only armorsmith ships
  -- with an example). onExtendedOpcode's "fetch" handler unconditionally
  -- calls selectItem(1) for weaponsmith on login regardless of whether it
  -- has any recipes, so this has to tolerate craft being nil rather than
  -- crash -- leave the panel cleared/no-selection instead.
  if not craft then
    selectedCraftId = nil
    craftPanel:getChildById("craftOutcome"):setItem(nil)
    craftPanel:recursiveGetChildById("totalCost"):setText("")
    setRefineBasis(nil)
    if craftAmount then
      craftAmount:setVisible(false)
      craftAmountLabel:setVisible(false)
    end
    return
  end

  selectedCraftId = craftId

  -- The slider covers 1..maxBatch and is hidden for anything single. Reset to
  -- 1 on every selection so a batch picked for one recipe is not silently
  -- carried into the next.
  local maxBatch = craft.maxBatch or 1
  if craftAmount then
    craftAmount:setVisible(maxBatch > 1)
    craftAmountLabel:setVisible(maxBatch > 1)
    if maxBatch > 1 then
      craftAmount:setMinimum(1)
      craftAmount:setMaximum(maxBatch)
      craftAmount:setValue(1)
    end
  end

  renderCraftAmount()

end

function craftItem()
  if selectedCategory and selectedCraftId then
    local protocolGame = g_game.getProtocolGame()
    if protocolGame then
      protocolGame:sendExtendedOpcode(CODE, json.encode({
        action = "craft",
        data = {
          category = selectedCategory,
          craftId = selectedCraftId,
          amount = getCraftAmount()
        }
      }))
    end
  end
end

function show()
  if not window then
    return
  end
  window:show()
  window:raise()
  window:focus()

  -- Resync on open, so the window shows current counts rather than the ones
  -- from login.
  requestRefresh()
  startRefreshTicker()
  updatePreview()
end

function hide()
  if not window then
    return
  end
  window:hide()
  stopRefreshTicker()
  updatePreview()
end

function comma_value(amount)
  local formatted = amount
  while true do
    formatted, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", "%1.%2")
    if (k == 0) then
      break
    end
  end
  return formatted
end
