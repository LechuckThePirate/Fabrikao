local ADDON, ns = ...
local L = ns.L

-- The start screen of the window, under a welcome line and the search box (with "Consolidate alts" on, of every character):
--   top left      the professions (icon, skill bar and name; "Can train: ..." when a trainer can teach the next rank)
--   bottom left   what the bags allow to craft now (a click opens the game's profession window on the recipe)
--   right         what can be learned, the whole height of the screen: the ranks a trainer can teach and the recipes the skill reaches
--                 that are not known, by profession, the one with the nearest trainer or vendor first. A click on a rank or a recipe
--                 opens under it the trainers and vendors that teach it, nearest first, with the map and waypoint buttons; a right
--                 click opens the recipe's panel
-- A quadrant scrolls when its content is taller than it; with nothing to scroll the bar is not there and the space goes to the content
-- (AutoScroll.lua). What is under the groups, the ranks and the recipes is folded until it is opened, and it is kept (ns.char.folded).
--   ns.Overview_Create(parent, top) -> the frame      ns.Overview_Refresh()   all of it
--   ns.Overview_LayoutCraft()                         only "can craft now" (the bags changed)

local GAP, TITLE_H = 8, 26
local TOP_H = 84 -- the welcome line, the search box and the row of the toggle
local PROFESSION_H, ROW_H, TRAINER_H, HEADER_H = 48, 28, 36, 26
local MAX_CRAFT, LEARN_PER_GROUP, TEACHERS_MAX = 100, 25, 8
local PLUS, MINUS = "Interface\\Buttons\\UI-PlusButton-Up", "Interface\\Buttons\\UI-MinusButton-Up"
local DIM = "|cff9a9a9a"

local overview
local quadrants = {}

---------------------------------------------------------------------------------------------------
-- Small pieces
---------------------------------------------------------------------------------------------------
-- A pool of frames of one kind: next() hands out the next one shown, reset() hides what was handed out.
local function newPool(make)
    local pool = { items = {}, used = 0 }
    function pool.reset()
        for i = 1, pool.used do pool.items[i]:Hide() end
        pool.used = 0
    end
    function pool.next()
        pool.used = pool.used + 1
        local item = pool.items[pool.used]
        if not item then
            item = make()
            pool.items[pool.used] = item
        end
        item:Show()
        return item
    end
    return pool
end

-- A group is folded until it is opened: ns.char.folded[kind][key] is false once it has been (and true if folded again).
local function isFolded(kind, key)
    local folded = ns.char.folded
    return not (folded ~= nil and folded[kind] ~= nil and folded[kind][key] == false)
end

local function setFolded(kind, key, value)
    local folded = {}
    for k, v in pairs(ns.char.folded or {}) do folded[k] = v end
    local inKind = {}
    for k, v in pairs(folded[kind] or {}) do inKind[k] = v end
    inKind[key] = value and true or false
    folded[kind] = inKind
    ns.char.folded = folded
end

local function openProfession(profession)
    if ns.UI_ShowRecipes then ns.UI_ShowRecipes(profession) end
end

local function difficultyColor(difficulty)
    return ns.DIFFICULTY_COLORS[difficulty or ns.DIFFICULTY_LAST]
end

---------------------------------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------------------------------
local function showProfessionTooltip(button)
    local p = button.profession
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:SetText(p.name, 1, 1, 1)
    if p.learned == false then
        GameTooltip:AddLine(L["Not learned"], 1, 0.82, 0)
    elseif p.holders and #p.holders > 0 then
        -- the whole account ("Consolidate alts"): the skill of each character that has it
        if p.mine then GameTooltip:AddLine(L["%s: %d / %d"]:format(ns.Roster_NameOf(nil), p.rank, p.maxRank), 1, 0.82, 0) end
        for _, holder in ipairs(p.holders) do
            GameTooltip:AddLine(L["%s: %d / %d"]:format(ns.Roster_ColoredName(holder), holder.rank, holder.maxRank), 1, 0.82, 0)
        end
    else
        GameTooltip:AddLine(L["Skill: %d / %d"]:format(p.rank, p.maxRank), 1, 0.82, 0)
    end
    local nextRank = ns.Professions_NextRank(p)
    if nextRank then
        GameTooltip:AddLine(L["You can train %s at a trainer"]:format(nextRank), 0.25, 1, 0.25)
    else
        local notice = ns.Professions_Notice(p)
        if notice then GameTooltip:AddLine(notice, 0.25, 1, 0.25) end
    end
    if p.hasRecipes then
        GameTooltip:AddLine(L["Click to see its recipes"], 0.7, 0.7, 0.7)
    else
        GameTooltip:AddLine(L["This profession has no recipes"], 0.7, 0.7, 0.7)
        GameTooltip:AddLine(L["Click to see its trainers"], 0.7, 0.7, 0.7)
    end
    GameTooltip:Show()
end

local function newProfessionRow(content)
    local b = CreateFrame("Button", nil, content)
    b:SetHeight(PROFESSION_H)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(38, 38)
    b.icon:SetPoint("LEFT", 6, 0)
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 8, -1)
    b.bar = CreateFrame("StatusBar", nil, b)
    b.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    b.bar:SetHeight(13)
    b.bar:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMRIGHT", 8, 1)
    b.bar:SetPoint("RIGHT", -10, 0)
    local back = b.bar:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0, 0, 0, 0.5)
    b.barText = b.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.barText:SetPoint("CENTER")
    -- "Can train: Journeyman": the skill is close enough to the cap of its rank and a trainer can teach the next one
    b.train = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.train:SetPoint("TOPRIGHT", -10, -4)
    b.train:SetTextColor(0.25, 1, 0.25)
    b.train:Hide()
    -- (the name can be long with the alts that have the profession after it: it stops short of the notice)
    b.name:SetPoint("RIGHT", b.train, "LEFT", -8, 0)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b:SetScript("OnClick", function(self) openProfession(self.profession) end)
    b:SetScript("OnEnter", showProfessionTooltip)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

-- A title inside a quadrant with a line under it (not clickable).
local function newSection(content)
    local text = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    text:SetJustifyH("LEFT")
    local line = content:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 0.82, 0, 0.35)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -2)
    line:SetPoint("RIGHT", content, "RIGHT", -8, 0)
    text.line = line
    function text:SetShownWithLine(shown)
        self:SetShown(shown)
        self.line:SetShown(shown)
    end
    return text
end

-- The title of a group a click folds: + or - in front, the name and a line under it.
local function newGroupHeader(content, onClick)
    local b = CreateFrame("Button", nil, content)
    b:SetHeight(HEADER_H - 2)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(14, 14)
    b.icon:SetPoint("LEFT", 4, 0)
    b.profIcon = b:CreateTexture(nil, "ARTWORK")
    b.profIcon:SetSize(18, 18)
    b.profIcon:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.text:SetPoint("LEFT", b.profIcon, "RIGHT", 6, 0)
    b.note = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.note:SetPoint("RIGHT", -8, 0)
    b.note:SetTextColor(0.25, 1, 0.25)
    local line = b:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 0.82, 0, 0.35)
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT", 4, 0)
    line:SetPoint("BOTTOMRIGHT", -4, 0)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b:SetScript("OnClick", function(self) onClick(self.kind, self.key) end)
    return b
end

-- One line with an icon, a name that takes what is left and a small text on the right.
local function newLine(content)
    local b = CreateFrame("Button", nil, content)
    b:SetHeight(ROW_H)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(22, 22)
    b.icon:SetPoint("LEFT", 6, 0)
    b.skillText = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    b.skillText:SetPoint("RIGHT", -8, 0)
    b.skillText:SetJustifyH("RIGHT")
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.name:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
    b.name:SetPoint("RIGHT", b.skillText, "LEFT", -8, 0)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

-- a row of "You can craft now": a click does what the Craft button of the recipe's panel does
local function newCraftRow(content)
    local b = newLine(content)
    b:SetScript("OnClick", function(self)
        local craft = self.craft
        -- only the playing character crafts: another one's row just tells
        if craft and not craft.owner then ns.Craft_Open(craft.recipe.id, craft.skillLine) end
    end)
    b:SetScript("OnEnter", function(self)
        local craft = self.craft
        if not craft then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if not (craft.recipe.db and ns.RecipeDB_ShowProductTooltip(self, craft.recipe.id, craft.recipe.db)) then
            GameTooltip:SetText(craft.recipe.name, 1, 1, 1)
        end
        if craft.owner then
            GameTooltip:AddLine(L["%d possible with the bags of %s"]:format(craft.craftable, ns.Roster_NameOf(craft.owner)), 0.7, 0.7, 0.7)
            GameTooltip:AddLine(L["Log in with that character to craft it."], 0.7, 0.7, 0.7)
        else
            GameTooltip:AddLine(L["%d possible with your bags"]:format(craft.craftable), 0.7, 0.7, 0.7)
            GameTooltip:AddLine(ns.Craft_FromSpellBook(craft.recipe.id) and L["Click to craft it"]
                or L["Click to open it in the profession window"], 1, 0.82, 0)
        end
        GameTooltip:Show()
    end)
    ns.Craft_Secure(b) -- (Classic; on Forever, only for the recipes cast from the spell book)
    return b
end

-- A row that opens and closes what is under it: a + or - in front of the icon (the ranks and the recipes). A right click is for its
-- own page or panel.
local function newExpandRow(content)
    local b = newLine(content)
    b.mark = b:CreateTexture(nil, "ARTWORK")
    b.mark:SetSize(12, 12)
    b.mark:SetPoint("LEFT", 4, 0)
    b.icon:ClearAllPoints()
    b.icon:SetPoint("LEFT", 20, 0)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    return b
end

-- a recipe that can be learned: a click opens under it who teaches it, a right click its panel next to the window
local function newLearnRow(content, toggle)
    local b = newExpandRow(content)
    b:SetScript("OnClick", function(self, button)
        local learn = self.learn
        if not (learn and learn.recipe) then return end
        if button == "RightButton" then
            if _G.FabrikaoFrame then
                ns.RecipeDetail_Show(learn.recipe, { parent = _G.FabrikaoFrame, rank = learn.rank, owner = learn.owner })
            end
        else
            toggle("teach", learn.recipe.id)
        end
    end)
    b:SetScript("OnEnter", function(self)
        local learn = self.learn
        if not (learn and learn.recipe) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if not (learn.recipe.db and ns.RecipeDB_ShowProductTooltip(self, learn.recipe.id, learn.recipe.db)) then
            GameTooltip:SetText(learn.recipe.name, 1, 1, 1)
        end
        GameTooltip:AddLine(L["Click to see who teaches it"], 1, 0.82, 0)
        GameTooltip:AddLine(L["Right-click for its details"], 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    return b
end

-- a rank a trainer can teach: a click opens under it the trainers of the profession, a right click its page
local function newRankRow(content, toggle)
    local b = newExpandRow(content)
    b.name:SetFontObject("GameFontNormal")
    b:SetScript("OnClick", function(self, button)
        if not self.ofProfession then return end
        if button == "RightButton" then openProfession(self.ofProfession) else toggle("rank", self.foldKey) end
    end)
    b:SetScript("OnEnter", function(self)
        if not self.ofProfession then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.ofProfession.name, 1, 1, 1)
        GameTooltip:AddLine(L["You can train %s at a trainer"]:format(self.rank), 0.25, 1, 0.25)
        GameTooltip:AddLine(L["Click to see how to get it"], 1, 0.82, 0)
        GameTooltip:AddLine(L["Right-click for its page"], 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    return b
end

-- a trainer: the name and title, under them the zone and the distance, and the icons of the map and the waypoint
local function newTrainerRow(content)
    local row = CreateFrame("Frame", nil, content)
    row:SetHeight(TRAINER_H)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetPoint("TOPLEFT", 8, -2)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.where = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.where:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -1)
    row.where:SetJustifyH("LEFT")
    row.where:SetWordWrap(false)
    row.tomButton = ns.IconButton_Create(row, "pointer", ns.RecipeDetail_WaypointTooltip, function(npc) return ns.RecipeDetail_Waypoint(npc) end)
    row.mapButton = ns.IconButton_Create(row, "map", L["View on map"], function(npc) return ns.RecipeDetail_ViewOnMap(npc) end)
    -- with Completao!! (the icon is its own): the quest, there
    row.questButton = ns.IconButton_Create(row, "quest", L["View Quest"], function(npc) return ns.Quests_Show(npc.questID) end)
    return row
end

---------------------------------------------------------------------------------------------------
-- Quadrants
---------------------------------------------------------------------------------------------------
-- title, scroll (with its bar only when it is needed), a note for when there is nothing to list, and the pools of rows
local function newQuadrant(key, place)
    local q = { key = key }
    q.frame = CreateFrame("Frame", nil, overview)
    place(q.frame)
    local back = q.frame:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0, 0, 0, 0.22)
    q.title = q.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    q.title:SetPoint("TOPLEFT", 10, -6)
    q.title:SetJustifyH("LEFT")
    local line = q.frame:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 0.82, 0, 0.5)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 8, -(TITLE_H + 2))
    line:SetPoint("RIGHT", q.frame, "RIGHT", -8, 0)
    q.scroll, q.content = ns.AutoScroll_Create(q.frame, function(withBar, scroll)
        scroll:ClearAllPoints()
        scroll:SetPoint("TOPLEFT", q.frame, "TOPLEFT", 6, -(TITLE_H + 6))
        scroll:SetPoint("BOTTOMRIGHT", q.frame, "BOTTOMRIGHT", withBar and -26 or -6, 6)
    end)
    q.note = q.content:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    q.note:SetPoint("TOPLEFT", 8, -8)
    q.note:SetPoint("RIGHT", q.content, "RIGHT", -8, 0)
    q.note:SetJustifyH("LEFT")
    q.note:SetWordWrap(true)
    q.note:Hide()
    q.sections = newPool(function() return newSection(q.content) end)
    q.headers = newPool(function()
        return newGroupHeader(q.content, function(kind, groupKey)
            setFolded(kind, groupKey, not isFolded(kind, groupKey))
            if q.relayout then q.relayout() end
        end)
    end)
    quadrants[key] = q
    return q
end

local function startLayout(q)
    q.sections.reset()
    q.headers.reset()
    q.note:Hide()
    return 0
end

local function finishLayout(q, y, note)
    if note then
        q.note:SetText(note)
        q.note:Show()
        y = math.max(y, 40)
    end
    ns.AutoScroll_SetHeight(q.scroll, y + 8)
end

-- What a group of a profession is folded by: its skill line, or for an alt's ("Consolidate alts"), "<its key>:<skill line>".
local function foldKey(owner, skillLine)
    return owner and (owner .. ":" .. skillLine) or skillLine
end

-- A header that folds its group: kind = "learn" / "trainers", key = foldKey of the profession.
local function groupHeader(q, kind, profession, y, text, note)
    local h = q.headers.next()
    local key = foldKey(profession.owner, profession.skillLine)
    h.kind, h.key = kind, key
    h:ClearAllPoints()
    h:SetPoint("TOPLEFT", q.content, "TOPLEFT", 0, -y)
    h:SetPoint("RIGHT", q.content, "RIGHT", 0, 0)
    local folded = isFolded(kind, key)
    h.icon:SetTexture(folded and PLUS or MINUS)
    h.profIcon:SetTexture(profession.icon)
    h.text:SetText(text)
    h.note:SetText(note or "")
    h.folded = folded
    return folded, y + HEADER_H
end

---------------------------------------------------------------------------------------------------
-- Laying out each quadrant
---------------------------------------------------------------------------------------------------
-- the professions: the ones the character has and, when asked, the ones with recipes in the data that it hasn't learned
local function layoutProfessions()
    local q = quadrants.professions
    q.rows.reset()
    local y = startLayout(q)
    local list = ns.Professions_List()
    local missing = ns.char.showMissing and ns.Professions_Missing(list) or {}
    local shown = {}
    for _, profession in ipairs(list) do shown[#shown + 1] = profession end
    for _, profession in ipairs(missing) do shown[#shown + 1] = profession end

    local lastGroup
    for _, profession in ipairs(shown) do
        local learned = profession.learned ~= false
        local group = not learned and "missing" or (profession.primary and "primary" or "secondary")
        if group ~= lastGroup then
            lastGroup = group
            -- the primary ones are what the quadrant's own title says: only the other groups are told apart
            if group ~= "primary" then
                local s = q.sections.next()
                s:ClearAllPoints()
                s:SetPoint("TOPLEFT", q.content, "TOPLEFT", 6, -y - 2)
                s:SetText(({ secondary = L["Secondary professions"], missing = L["Not learned"] })[group])
                s:SetShownWithLine(true)
                y = y + 24
            end
        end
        local b = q.rows.next()
        b.profession = profession
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", q.content, "TOPLEFT", 0, -y)
        b:SetPoint("RIGHT", q.content, "RIGHT", 0, 0)
        b.icon:SetTexture(profession.icon)
        b.icon:SetDesaturated(not (profession.hasRecipes and learned))
        -- with "Consolidate alts" on, the alts that have it after its name, each in its class color: "Alchemy (Elsa, Bob)"
        local holders = profession.holders and #profession.holders > 0 and ns.Roster_NamesText(profession.holders)
        b.name:SetText(holders and ("%s |cffffffff(|r%s|cffffffff)|r"):format(profession.name, holders) or profession.name)
        if learned then
            b.bar:SetMinMaxValues(0, math.max(1, profession.maxRank))
            b.bar:SetValue(profession.rank)
            local full = profession.maxRank > 0 and profession.rank >= profession.maxRank
            b.bar:SetStatusBarColor(full and 0.2 or 0.1, full and 0.7 or 0.4, full and 0.2 or 0.9)
            b.barText:SetText(profession.rank .. " / " .. profession.maxRank)
        else
            b.bar:SetMinMaxValues(0, 1)
            b.bar:SetValue(0)
            b.barText:SetText(L["Not learned"])
        end
        b:SetAlpha((profession.hasRecipes and learned) and 1 or 0.6)
        local notice = ns.Professions_Notice(profession)
        b.train:SetText(notice or "")
        b.train:SetShown(notice ~= nil)
        y = y + PROFESSION_H + 4
    end
    finishLayout(q, y, #shown == 0 and L["No professions learned yet."] or nil)
end

-- what can be learned: the ranks a trainer can teach, then the recipes the skill reaches that are not known, by profession; under a
-- rank and under a recipe, once it is opened, the trainers and vendors that teach it
local layoutLearn
local function toggleLearn(kind, key)
    setFolded(kind, key, not isFolded(kind, key))
    layoutLearn()
end

-- how the recipes of a group are ordered: the character's choice (ns.char.learnSort), nearest first until it picks another
local function learnSort()
    local saved = ns.char and ns.char.learnSort
    for _, sort in ipairs(ns.LEARN_SORTS) do
        if sort == saved then return sort end
    end
    return "near"
end

local function learnSortLabel(sort)
    return ({ near = L["Nearest"], level = L["Level"], name = L["Name"] })[sort]
end

-- The icon at the right of the title that orders the recipes. In the game a click opens a menu with a radio per order; without the
-- menus it goes to the next order. `onChange` runs after a new order was picked.
local function newSortButton(parent, onChange)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(22, 22)
    b:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -10, -4)
    local texture = "Interface\\AddOns\\" .. ADDON .. "\\Icons\\Sort.png"
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexture(texture)
    b:SetHighlightTexture(texture, "ADD")
    b:SetScript("OnMouseDown", function(self) self.icon:SetPoint("TOPLEFT", 1, -1) end)
    b:SetScript("OnMouseUp", function(self) self.icon:SetAllPoints() end)

    local function pick(sort)
        ns.char.learnSort = sort
        onChange()
    end
    b.Pick = pick
    b:SetScript("OnClick", function(self)
        if MenuUtil and MenuUtil.CreateContextMenu then
            MenuUtil.CreateContextMenu(self, function(_, root)
                for _, sort in ipairs(ns.LEARN_SORTS) do
                    root:CreateRadio(learnSortLabel(sort), function() return learnSort() == sort end, function() pick(sort) end)
                end
            end)
            return
        end
        local current = learnSort()
        for i, sort in ipairs(ns.LEARN_SORTS) do
            if sort == current then pick(ns.LEARN_SORTS[i % #ns.LEARN_SORTS + 1]) return end
        end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L["Sort the recipes you can learn"], 1, 1, 1)
        GameTooltip:AddLine(L["Sort: %s"]:format(learnSortLabel(learnSort())), 1, 0.82, 0)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

-- Whose professions "You can learn" and "You can craft now" are about: the playing character's or, with "Consolidate alts" on, its
-- own and then every alt's of its realm (each one under its name, after the playing character's), each with its own professions:
-- { { owner = key or nil, professions = }, ... }.
local function learners()
    local list = { { owner = nil, professions = ns.Professions_Mine() } }
    if not ns.Consolidated() then return list end
    for _, alt in ipairs(ns.Roster_Alts()) do
        list[#list + 1] = { owner = alt.key, professions = ns.Roster_ProfessionsOf(alt.key) or {} }
    end
    return list
end

function layoutLearn()
    local q = quadrants.learn
    q.ranks.reset()
    q.recipes.reset()
    q.teachers.reset()
    local y = startLayout(q)
    local who = learners()

    -- each character's: the ranks a trainer can teach it and its recipes by profession
    local total = 0
    for _, learner in ipairs(who) do
        learner.ranks, learner.count = {}, 0
        for _, p in ipairs(learner.professions) do
            local name, cap = ns.Professions_NextRank(p)
            if name then learner.ranks[#learner.ranks + 1] = { profession = p, name = name, cap = cap } end
        end
        learner.groups = ns.Recipes_LearnableNow(learner.professions, LEARN_PER_GROUP, learnSort())
        learner.count = #learner.ranks
        for _, group in ipairs(learner.groups) do learner.count = learner.count + group.total end
        total = total + learner.count
    end
    q.title:SetText(("%s (%d)"):format(L["You can learn"], total))
    local withTomTom = ns.Map_CanGuide and ns.Map_CanGuide()

    -- a title with a line under it
    local function section(text)
        local s = q.sections.next()
        s:ClearAllPoints()
        s:SetPoint("TOPLEFT", q.content, "TOPLEFT", 6, -y - 2)
        s:SetText(text)
        s:SetShownWithLine(true)
        y = y + 24
    end

    -- a dim line (what is left out, or that nobody is known)
    local function dim(text, x)
        local line = q.sections.next()
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", q.content, "TOPLEFT", x, -y - 2)
        line:SetText(DIM .. text .. "|r")
        line:SetShownWithLine(true)
        line.line:Hide()
        y = y + 22
    end

    -- a trainer or a vendor under what it teaches: its name, under it what it is and how far, and the map and waypoint icons
    local function teacher(entry)
        local row = q.teachers.next()
        local spot = entry.id and ns.RecipeDB_NpcLocation(entry.id)
        row.teacher = entry
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", q.content, "TOPLEFT", 24, -y)
        row:SetPoint("RIGHT", q.content, "RIGHT", 0, 0)
        local where = { (entry.kind == "trainer" and L["Trainer"]) or (entry.kind == "quest" and L["Quest"])
            or (entry.kind == "drop" and L["Drop"]) or (entry.kind == "found" and L["Found in"]) or L["Vendor"] }
        if entry.kind == "quest" and entry.giver then where[#where + 1] = L["from %s"]:format(entry.giver) end
        local distance = entry.distance and ns.Map_FormatDistance and ns.Map_FormatDistance(entry.distance)
        if distance and distance ~= "" then where[#where + 1] = distance end
        row.name:SetText(entry.text or entry.name)
        row.where:SetText(table.concat(where, "  -  "))
        local quest = entry.questID and ns.Quests_Known(entry.questID)
        row.tomButton.npc, row.mapButton.npc, row.questButton.npc = entry, entry, entry
        row.tomButton:SetShown(spot ~= nil and withTomTom and true or false)
        row.mapButton:SetShown(spot ~= nil)
        row.questButton:SetShown(quest and true or false)
        local taken = ns.IconButton_Row(4, 7, row.tomButton, row.mapButton, row.questButton)
        local reserved = math.max(taken, 8) -- (the texts stop short of the icons)
        row.name:SetPoint("RIGHT", row, "RIGHT", -reserved, 0)
        row.where:SetPoint("RIGHT", row, "RIGHT", -reserved, 0)
        y = y + TRAINER_H
    end

    local function teachers(list)
        if #list == 0 then
            dim(L["No source is known for it."], 24)
            return
        end
        for i, entry in ipairs(list) do
            if i > TEACHERS_MAX then break end
            teacher(entry)
        end
        if #list > TEACHERS_MAX then dim(L["and %d more"]:format(#list - TEACHERS_MAX), 24) end
        y = y + 2
    end

    local function layRanks(ranks)
        for _, entry in ipairs(ranks) do
            local p = entry.profession
            local key = foldKey(p.owner, p.skillLine)
            local open = not isFolded("rank", key)
            local b = q.ranks.next()
            b.ofProfession, b.rank, b.foldKey = p, entry.name, key
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", q.content, "TOPLEFT", 0, -y)
            b:SetPoint("RIGHT", q.content, "RIGHT", 0, 0)
            b.mark:SetTexture(open and MINUS or PLUS)
            b.icon:SetTexture(p.icon)
            b.name:SetText(("%s: |cff40ff40%s|r"):format(p.name, entry.name))
            b.skillText:SetText(L["skill %d"]:format(entry.cap))
            y = y + ROW_H
            if open then
                -- the vendor of the book or the giver of the quest when that is how the rank is gained (the Expert rank of Cooking,
                -- First Aid and Fishing, and the Artisan of the three); else the profession's trainers, nearest first
                local list = ns.RecipeDB_RankSources(p.skillLine, entry.cap)
                if not list then
                    list = {}
                    for _, t in ipairs((ns.RecipeDB_Trainers(p.skillLine))) do
                        local title = t.title and t.title ~= "" and (" " .. DIM .. "<" .. t.title .. ">|r") or ""
                        list[#list + 1] = { id = t.id, name = t.name, text = t.text .. title, distance = t.distance, kind = "trainer" }
                    end
                end
                teachers(list)
            end
        end
    end

    local function layRecipe(recipe, p)
        local open = not isFolded("teach", recipe.id)
        local b = q.recipes.next()
        b.learn = { recipe = recipe, rank = p.rank, owner = p.owner }
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", q.content, "TOPLEFT", 0, -y)
        b:SetPoint("RIGHT", q.content, "RIGHT", 0, 0)
        b.mark:SetTexture(open and MINUS or PLUS)
        b.icon:SetTexture(recipe.icon)
        local color = difficultyColor(ns.RecipeDB_Difficulty(recipe.db, p.rank))
        b.name:SetText(recipe.name)
        b.name:SetTextColor(color[1], color[2], color[3])
        local source = ns.RecipeDB_ShortSource(recipe.db)
        b.skillText:SetText(source and ("%d  %s"):format(recipe.required or 0, source) or tostring(recipe.required or ""))
        y = y + ROW_H
        if open then teachers(ns.Recipes_Teachers(recipe.db)) end
    end

    local function layGroups(groups)
        for _, group in ipairs(groups) do
            local p = group.profession
            local folded
            folded, y = groupHeader(q, "learn", p, y, ("%s (%d)"):format(p.name, group.total))
            if not folded then
                for _, recipe in ipairs(group.recipes) do layRecipe(recipe, p) end
                if group.total > #group.recipes then dim(L["and %d more"]:format(group.total - #group.recipes), 28) end
                y = y + 4
            end
        end
    end

    -- the playing character's first, the ranks and the recipes under their own titles
    local mine = who[1]
    if #mine.ranks > 0 then
        section(L["Skill ranges"])
        layRanks(mine.ranks)
        y = y + 10 -- (room between the two parts)
    end
    if #mine.groups > 0 then
        section(L["Recipes"])
        layGroups(mine.groups)
    end
    if mine.count == 0 and #who > 1 then dim(L["Nothing new to learn with your skill."], 8) end

    -- then each alt's ("Consolidate alts"), under its name: its ranks and its recipes by profession
    for i = 2, #who do
        local learner = who[i]
        if learner.count > 0 then
            y = y + 10
            section(("%s (%d)"):format(ns.Roster_NameOf(learner.owner), learner.count))
            layRanks(learner.ranks)
            layGroups(learner.groups)
        end
    end
    finishLayout(q, y, total == 0 and L["Nothing new to learn with your skill."] or nil)
end

-- what the bags allow to craft now, from the recipes known: the playing character's first (a click crafts) and, with "Consolidate
-- alts" on, under them each alt's, from its copy of the recipes and Embolsao!!'s of its bags (only to tell: it crafts when it is the
-- one playing), in a group per profession and alt that folds, as in "You can learn" ("Cooking (3) - Elsa")
local function layoutCraft()
    local q = quadrants.craft
    q.rows.reset()
    local y = startLayout(q)
    local who = learners()

    local function line(text, x)
        local s = q.sections.next()
        s:ClearAllPoints()
        s:SetPoint("TOPLEFT", q.content, "TOPLEFT", x, -y - 4)
        s:SetText(text)
        s:SetShownWithLine(true)
        s.line:Hide()
        y = y + 24
    end

    local function row(craft, owner)
        local b = q.rows.next()
        b.craft = craft
        -- (Classic: the secure overlay opens the profession window; there is none for another character's)
        ns.Craft_Prepare(b, not owner and craft.recipe.id or nil, craft.skillLine)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", q.content, "TOPLEFT", 0, -y)
        b:SetPoint("RIGHT", q.content, "RIGHT", 0, 0)
        b.icon:SetTexture(craft.recipe.icon)
        local color = difficultyColor(craft.recipe.difficulty)
        b.name:SetText(("%s (%d)"):format(craft.recipe.name, craft.craftable))
        b.name:SetTextColor(color[1], color[2], color[3])
        b.skillText:SetText(craft.profession)
        y = y + ROW_H
    end

    -- the playing character's, as a plain list
    local crafts, total = ns.Recipes_CraftableNow(who[1].professions, MAX_CRAFT)
    local all = total
    for _, craft in ipairs(crafts) do row(craft) end
    if total > #crafts then line(DIM .. L["and %d more"]:format(total - #crafts) .. "|r", 8) end
    local mineNone = total == 0
    if mineNone and #who > 1 then line(DIM .. L["Nothing to craft with what your bags hold."] .. "|r", 8) end

    -- each alt's, under its name, by profession
    for i = 2, #who do
        local owner = who[i].owner
        local byProfession = {}
        local theirs, count = ns.Recipes_CraftableNow(who[i].professions, nil, owner)
        all = all + count
        for _, craft in ipairs(theirs) do
            local list = byProfession[craft.skillLine] or {}
            byProfession[craft.skillLine] = list
            list[#list + 1] = craft
        end
        if count > 0 then
            y = y + 10
            local s = q.sections.next()
            s:ClearAllPoints()
            s:SetPoint("TOPLEFT", q.content, "TOPLEFT", 6, -y - 2)
            s:SetText(("%s (%d)"):format(ns.Roster_NameOf(owner), count))
            s:SetShownWithLine(true)
            y = y + 24
        end
        for _, p in ipairs(who[i].professions) do
            local list = byProfession[p.skillLine]
            if list then
                local folded
                folded, y = groupHeader(q, "craft", p, y, ("%s (%d)"):format(p.name, #list))
                if not folded then
                    for n, craft in ipairs(list) do
                        if n > LEARN_PER_GROUP then break end
                        row(craft, owner)
                    end
                    if #list > LEARN_PER_GROUP then line(DIM .. L["and %d more"]:format(#list - LEARN_PER_GROUP) .. "|r", 28) end
                    y = y + 4
                end
            end
        end
    end
    q.title:SetText(("%s (%d)"):format(L["You can craft now"], all))

    -- without Embolsao!! nothing is known of what the other characters carry: said at the end, with its link
    local promo = q.embolsao
    promo:Hide()
    promo.box:Hide()
    if ns.Consolidated() and not ns.Inventory_Installed() then
        if mineNone and #who == 1 then line(DIM .. L["Nothing to craft with what your bags hold."] .. "|r", 8) end
        y = y + 8
        promo:ClearAllPoints()
        promo:SetPoint("TOPLEFT", q.content, "TOPLEFT", 8, -y)
        promo:SetPoint("RIGHT", q.content, "RIGHT", -8, 0)
        promo:Show()
        local textHeight = math.max(promo.text:GetStringHeight() or 0, 28)
        promo:SetHeight(textHeight + 34)
        y = y + textHeight + 38
        finishLayout(q, y)
        return
    end
    finishLayout(q, y, (mineNone and #who == 1) and L["Nothing to craft with what your bags hold."] or nil)
end

-- The end of "You can craft now" with "Consolidate alts" on and no Embolsao!!: why the alts are not there, and a button that shows the
-- link to Embolsao!! on CurseForge, selected to copy (the game cannot open a web page).
local function newEmbolsaoPromo(content)
    local promo = CreateFrame("Frame", nil, content)
    promo.text = promo:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    promo.text:SetPoint("TOPLEFT")
    promo.text:SetPoint("TOPRIGHT")
    promo.text:SetJustifyH("LEFT")
    promo.text:SetWordWrap(true)
    promo.text:SetText(
        L["Install Embolsao!! to bring your alts in: without it there is no knowing what they carry, so only what this character can craft is here."])
    promo.button = CreateFrame("Button", nil, promo, "UIPanelButtonTemplate")
    promo.button:SetSize(170, 22)
    promo.button:SetPoint("BOTTOMLEFT", 0, 4)
    promo.button:SetText(L["Embolsao!! on CurseForge"])
    promo.box = ns.LinkBox(promo, ns.EMBOLSAO_URL, 260)
    promo.box:SetPoint("LEFT", promo.button, "RIGHT", 8, 0)
    promo.box:SetPoint("RIGHT", promo, "RIGHT", 0, 0)
    promo.box:Hide()
    promo.button:SetScript("OnClick", function()
        promo.box:Show()
        promo.box:SetFocus()
        promo.box:HighlightText()
    end)
    promo.button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Embolsao!! on CurseForge"], 1, 1, 1)
        GameTooltip:AddLine(L["Shows the link, selected: copy it with Ctrl+C (the game cannot open web pages)."], 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    promo.button:SetScript("OnLeave", GameTooltip_Hide)
    promo:Hide()
    return promo
end

---------------------------------------------------------------------------------------------------
-- The whole screen
---------------------------------------------------------------------------------------------------
function ns.Overview_LayoutCraft()
    if overview then layoutCraft() end
end

function ns.Overview_Layout()
    if not overview then return end
    layoutProfessions()
    layoutLearn()
    layoutCraft()
end

function ns.Overview_Refresh()
    if not overview then return end
    ns.Overview_Layout()
    overview.allLabel:SetShown(ns.Consolidated())
    overview.toggle:SetText(ns.char.showMissing and L["Hide professions not learned"] or L["Show professions not learned"])
end

-- Builds the screen as a child of `parent`, `top` below its top. Returns the frame, which has .search and .toggle.
function ns.Overview_Create(parent, top)
    overview = CreateFrame("Frame", nil, parent)
    overview:SetPoint("TOPLEFT", 12, -top)
    overview:SetPoint("BOTTOMRIGHT", -12, 12)

    -- the welcome line, the search box (what is typed goes to the search of every recipe) and the row of the toggle
    overview.welcome = overview:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    overview.welcome:SetPoint("TOPLEFT", 8, -2)
    overview.welcome:SetText(L["Welcome to Fabrikao!!"])

    local search = CreateFrame("EditBox", nil, overview, "InputBoxTemplate")
    search:SetHeight(20)
    search:SetPoint("TOPLEFT", 6, -28)
    search:SetPoint("RIGHT", overview, "RIGHT", -6, 0)
    search:SetAutoFocus(false)
    search:SetMaxLetters(60)
    local hint = search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("LEFT", 2, 0)
    hint:SetText(L["Search any recipe in the game..."])
    local function startSearch(self)
        local text = self:GetText()
        if text == "" then return end
        self:SetText("")
        self:ClearFocus()
        ns.UI_ShowSearch(text)
    end
    search:SetScript("OnTextChanged", function(self, userInput)
        hint:SetShown(self:GetText() == "" and not self:HasFocus())
        if userInput then startSearch(self) end
    end)
    search:SetScript("OnEditFocusGained", function() hint:Hide() end)
    search:SetScript("OnEditFocusLost", function(self) hint:SetShown(self:GetText() == "") end)
    search:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
    search:SetScript("OnEnterPressed", startSearch)
    overview.search = search

    -- with "Consolidate alts" on, a line that says the screen is about every character
    overview.allLabel = overview:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    overview.allLabel:SetPoint("TOPLEFT", 8, -58)
    overview.allLabel:SetText(L["All your characters"])
    overview.allLabel:SetTextColor(0.4, 1, 0.4)
    overview.allLabel:Hide()
    overview.toggle = CreateFrame("Button", nil, overview, "UIPanelButtonTemplate")
    overview.toggle:SetSize(230, 22)
    overview.toggle:SetPoint("TOPRIGHT", -6, -54)
    overview.toggle:SetScript("OnClick", function()
        ns.char.showMissing = not ns.char.showMissing
        ns.Overview_Refresh()
    end)

    -- the four quadrants
    local grid = CreateFrame("Frame", nil, overview)
    grid:SetPoint("TOPLEFT", overview, "TOPLEFT", 0, -TOP_H)
    grid:SetPoint("BOTTOMRIGHT", overview, "BOTTOMRIGHT", 0, 0)
    local half = GAP / 2

    local professions = newQuadrant("professions", function(f)
        f:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, 0)
        f:SetPoint("BOTTOMRIGHT", grid, "CENTER", -half, half)
    end)
    professions.title:SetText(L["Professions"])
    professions.rows = newPool(function() return newProfessionRow(professions.content) end)

    -- what can be learned has the whole right side
    local learn = newQuadrant("learn", function(f)
        f:SetPoint("TOPLEFT", grid, "TOP", half, 0)
        f:SetPoint("BOTTOMRIGHT", grid, "BOTTOMRIGHT", 0, 0)
    end)
    learn.title:SetText(L["You can learn"])
    learn.ranks = newPool(function() return newRankRow(learn.content, toggleLearn) end)
    learn.recipes = newPool(function() return newLearnRow(learn.content, toggleLearn) end)
    learn.teachers = newPool(function() return newTrainerRow(learn.content) end)
    learn.relayout = layoutLearn
    learn.sortButton = newSortButton(learn.frame, layoutLearn)

    local craft = newQuadrant("craft", function(f)
        f:SetPoint("TOPLEFT", grid, "LEFT", 0, -half)
        f:SetPoint("BOTTOMRIGHT", grid, "BOTTOM", -half, 0)
    end)
    craft.title:SetText(L["You can craft now"])
    craft.rows = newPool(function() return newCraftRow(craft.content) end)
    craft.relayout = layoutCraft
    craft.embolsao = newEmbolsaoPromo(craft.content)

    return overview
end
