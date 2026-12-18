dofile("setupTests.lua")

describe("Craft", function()
    local ns, toRecipe, openedSkill

    local function lastLine() return WowMock.printed[#WowMock.printed] end

    before_each(function()
        WowMock.Reset()
        toRecipe, openedSkill = nil, nil
        _G.ProfessionsUtil = { OpenProfessionFrameToRecipe = function(recipeID) toRecipe = recipeID; return true end }
        _G.OpenProfessionUIToSkillLine = function(skillLine) openedSkill = skillLine end
        _G.C_TradeSkillUI = nil
        ns = LoadAddon()
    end)

    after_each(function()
        _G.ProfessionsUtil, _G.OpenProfessionUIToSkillLine = nil, nil
    end)

    it("opens the game's profession window on the recipe, the way the game does it for its own alerts", function()
        assert.is_true(ns.Craft_Open(2152, 165))
        assert.are.equal(2152, toRecipe)
        assert.is_nil(openedSkill)
    end)

    it("opens the profession when the game's helper can't place the recipe", function()
        _G.ProfessionsUtil.OpenProfessionFrameToRecipe = function() return false end
        assert.is_true(ns.Craft_Open(2152, 165))
        assert.are.equal(165, openedSkill)
    end)

    it("and when the helper fails with an error", function()
        _G.ProfessionsUtil.OpenProfessionFrameToRecipe = function() error("no data") end
        assert.is_true(ns.Craft_Open(2152, 165))
        assert.are.equal(165, openedSkill)
    end)

    it("opens the profession when the helper does not exist", function()
        _G.ProfessionsUtil = nil
        assert.is_true(ns.Craft_Open(2152, 165))
        assert.are.equal(165, openedSkill)
    end)

    it("falls back to the trade skill when the game's profession helper is missing too", function()
        _G.ProfessionsUtil, _G.OpenProfessionUIToSkillLine = nil, nil
        local opened
        _G.C_TradeSkillUI = { OpenTradeSkill = function(skillLine) opened = skillLine end }
        assert.is_true(ns.Craft_Open(2152, 165))
        assert.are.equal(165, opened)
    end)

    it("says so when there is no way to open it", function()
        _G.ProfessionsUtil, _G.OpenProfessionUIToSkillLine = nil, nil
        assert.is_false(ns.Craft_Open(2152, 165))
        assert.matches("Could not open the profession window", lastLine())
    end)

    it("says so when it does not know the profession either", function()
        _G.ProfessionsUtil.OpenProfessionFrameToRecipe = function() return false end
        assert.is_false(ns.Craft_Open(2152, nil))
        assert.matches("Could not open the profession window", lastLine())
    end)

    describe("a recipe cast from the spell book (Blinding Powder)", function()
        local BLINDING_POWDER = 6510

        before_each(function()
            _G.C_Spell = { GetSpellInfo = function(id) return id == BLINDING_POWDER and { name = "Polvo cegador" } or nil end }
        end)

        after_each(function() _G.C_Spell = nil end)

        it("is the only one", function()
            assert.is_true(ns.Craft_FromSpellBook(BLINDING_POWDER))
            assert.is_false(ns.Craft_FromSpellBook(2152))
            assert.is_false(ns.Craft_FromSpellBook(nil))
        end)

        it("is cast by the secure overlay of the button, by its name", function()
            local button = WowMock.NewFrame("Button", nil, nil)
            local secure = ns.Craft_Secure(button)
            ns.Craft_Prepare(button, BLINDING_POWDER, 40)
            assert.are.equal("spell", secure:GetAttribute("type"))
            assert.are.equal("Polvo cegador", secure:GetAttribute("spell"))
            assert.is_true(secure:IsShown())
        end)

        it("falls back to the spell id when the client gives no name", function()
            _G.C_Spell = nil
            local button = WowMock.NewFrame("Button", nil, nil)
            ns.Craft_Secure(button)
            ns.Craft_Prepare(button, BLINDING_POWDER, 40)
            assert.are.equal(BLINDING_POWDER, button.secure:GetAttribute("spell"))
        end)

        it("leaves Forever's other recipes to the button: the overlay hides", function()
            local button = WowMock.NewFrame("Button", nil, nil)
            ns.Craft_Secure(button)
            ns.Craft_Prepare(button, BLINDING_POWDER, 40)
            ns.Craft_Prepare(button, 2152, 165)
            assert.is_false(button.secure:IsShown())
        end)

        it("casts on every click and opens no window after it", function()
            local button = WowMock.NewFrame("Button", nil, nil)
            ns.Craft_Secure(button)
            ns.Craft_Prepare(button, BLINDING_POWDER, 40)
            button.secure._scripts.PreClick(button.secure)
            assert.are.equal("spell", button.secure:GetAttribute("type"))
            local timers = 0
            local after = C_Timer.After
            C_Timer.After = function() timers = timers + 1 end
            button.secure._scripts.PostClick(button.secure)
            C_Timer.After = after
            assert.are.equal(0, timers)
            assert.is_nil(toRecipe)
        end)

        it("says where to cast it when the button's own click gets it (no overlay, as in combat)", function()
            assert.is_false(ns.Craft_Open(BLINDING_POWDER, 40))
            assert.is_nil(toRecipe)
            assert.is_nil(openedSkill)
            assert.matches("spell book", lastLine())
        end)
    end)
end)
