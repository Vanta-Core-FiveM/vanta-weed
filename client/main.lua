-- vanta-weed client: draws the plants near you (local props) with their stats, and asks the server to plant,
-- feed, harvest or remove. The server sends the stats, times every action and hands out the items.

local plants = {}   -- what the server sent: list of public plants
local props = {}    -- [plant id] = { obj, stage }
local closest = nil
local busy = false

local function drawText3D(x, y, z, text)
    SetTextScale(0.35, 0.35)
    SetTextFont(4)
    SetTextProportional(true)
    SetTextColour(255, 255, 255, 215)
    BeginTextCommandDisplayText('STRING')
    SetTextCentre(true)
    AddTextComponentSubstringPlayerName(text)
    SetDrawOrigin(x, y, z, 0)
    EndTextCommandDisplayText(0.0, 0.0)
    local factor = string.len(text) / 370
    DrawRect(0.0, 0.0125, 0.017 + factor, 0.03, 0, 0, 0, 75)
    ClearDrawOrigin()
end

local function deleteProp(id)
    local p = props[id]
    if p and DoesEntityExist(p.obj) then DeleteObject(p.obj) end
    props[id] = nil
end

--- Spawns, swaps (new stage) and removes props to match the list.
local function sync(list)
    plants = list or {}
    local seen = {}
    for _, p in ipairs(plants) do
        seen[p.id] = true
        local cfg = QBWeed.Plants[p.sort]
        local current = props[p.id]
        if cfg and (not current or current.stage ~= p.stage) then
            deleteProp(p.id)
            local model = Util.LoadModel(cfg.stages[p.stage] or cfg.stages[1])
            if model then
                local obj = CreateObject(model, p.coords.x, p.coords.y, p.coords.z, false, false, false)
                PlaceObjectOnGroundProperly(obj)
                FreezeEntityPosition(obj, true)
                SetModelAsNoLongerNeeded(model)
                props[p.id] = { obj = obj, stage = p.stage }
            end
        end
    end
    for id in pairs(props) do if not seen[id] then deleteProp(id) end end
end

local function load()
    local list = Core.Functions.TriggerCallback('vanta-weed:server:GetPlants')
    if list then sync(list) end
end

local function nearAnySpot()
    local here = GetEntityCoords(PlayerPedId())
    for _, spot in pairs(QBWeed.Spots) do
        if #(here - spot.coords) <= spot.radius + 60.0 then return true end
    end
    return false
end

local inHouse = false

-- Refresh the plants around you every so often, and whenever the server says something changed
CreateThread(function()
    while true do
        if LocalPlayer.state.isLoggedIn and (inHouse or nearAnySpot() or next(props)) then load() end
        Wait(15000)
    end
end)

RegisterNetEvent('vanta-weed:client:Refresh', function()
    if LocalPlayer.state.isLoggedIn and (inHouse or nearAnySpot() or next(props)) then load() end
end)

-- ── Actions: the server starts them and says how long they take ────────────

local LABELS = {
    plant = { 'text.planting', 'amb@world_human_gardener_plant@male@base', 'base' },
    feed = { 'text.feeding_plant', 'timetable@gardener@filling_can', 'gar_ig_5_filling_can' },
    harvest = { 'text.harvesting_plant', 'amb@world_human_gardener_plant@male@base', 'base' },
    remove = { 'text.removing_the_plant', 'amb@world_human_gardener_plant@male@base', 'base' },
    destroy = { 'text.removing_the_plant', 'amb@world_human_gardener_plant@male@base', 'base' },
}

RegisterNetEvent('vanta-weed:client:Progress', function(kind, duration)
    local l = LABELS[kind]
    if not l or busy then return TriggerServerEvent('vanta-weed:server:Cancel') end
    busy = true
    LocalPlayer.state:set('inv_busy', true, true)
    Util.Progress({ name = 'vanta_weed_' .. kind, label = Lang:t(l[1]), duration = duration, disableMovement = true, disableCarMovement = true,
        anim = { dict = l[2], clip = l[3], flags = 16 } }, function()
        busy = false
        LocalPlayer.state:set('inv_busy', false, true)
        ClearPedTasks(PlayerPedId())
        TriggerServerEvent('vanta-weed:server:Finish', kind)
    end, function()
        busy = false
        LocalPlayer.state:set('inv_busy', false, true)
        ClearPedTasks(PlayerPedId())
        TriggerServerEvent('vanta-weed:server:Cancel')
        Core.Functions.Notify(Lang:t('error.process_canceled'), 'error')
    end)
end)

-- ── Drawing the stats, [E] to tend ─────────────────────────────────────────

CreateThread(function()
    while true do
        if #plants == 0 then
            closest = nil
            Wait(1000)
        else
            local here = GetEntityCoords(PlayerPedId())
            closest = nil
            for _, p in ipairs(plants) do
                if #(here - vector3(p.coords.x, p.coords.y, p.coords.z)) < 0.8 + 0.5 then closest = p break end
            end
            if not closest then
                Wait(250)
            else
                local p = closest
                local c = p.coords
                drawText3D(c.x, c.y, c.z, ('%s ~g~%s~w~ [%s] | %s ~b~%d%%~w~ | %s ~b~%d%%'):format(Lang:t('text.sort'), p.label, p.gender,
                    Lang:t('text.nutrition'), p.food, Lang:t('text.health'), p.health))
                local action
                if p.health <= 0 then
                    action = p.mine and Lang:t('error.plant_has_died') or nil
                elseif p.stage >= p.highestStage then
                    action = p.mine and Lang:t('text.harvest_plant') or nil
                elseif QBWeed.ShowStages then
                    drawText3D(c.x, c.y, c.z - 0.1, ('%s ~b~%s~w~ %s ~b~%d%%~w~ / %s ~b~%s'):format(Lang:t('text.stage'), QBWeed.StageLabels[p.stage] or p.stage,
                        Lang:t('text.progress'), p.progress, Lang:t('text.highestStage'), QBWeed.StageLabels[p.highestStage] or p.highestStage))
                end
                local job = (Core.Functions.GetPlayerData() or {}).job
                if not action and QBWeed.PoliceCanDestroy and job and job.name == 'police' and job.onduty then action = Lang:t('text.destroy_plant') end
                if action then
                    drawText3D(c.x, c.y, c.z + 0.2, action)
                    if not busy and IsControlJustPressed(0, 38) then
                        CreateThread(function() Core.Functions.TriggerCallback('vanta-weed:server:Tend', p.id) end)
                    end
                end
                Wait(0)
            end
        end
    end
end)

-- ── Houses (qb-houses sends these when you walk in and out) ────────────────

RegisterNetEvent('qb-weed:client:getHousePlants', function(house)
    inHouse = true
    TriggerServerEvent('vanta-weed:server:EnterHouse', house)
    load()
end)

RegisterNetEvent('qb-weed:client:leaveHouse', function()
    inHouse = false
    TriggerServerEvent('vanta-weed:server:LeaveHouse')
end)

RegisterNetEvent('Vanta:Client:OnPlayerUnload', function()
    for id in pairs(props) do deleteProp(id) end
    plants = {}
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for id in pairs(props) do deleteProp(id) end
end)
