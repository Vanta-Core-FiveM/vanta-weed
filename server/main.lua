-- vanta-weed server. Plants live in the database and in memory here; growth, nutrition and health are worked
-- out from the time that has passed, on the server. Planting, feeding and harvesting are timed here, need the
-- items here, and only work next to a plant you own (police can destroy any plant).

Core = exports['vanta-core']:GetCoreObject()

local Weed = {}
WeedServer = Weed -- for the tests

local Plants = {}   -- [id] = { id, building, owner, sort, gender, coords, stage, progress, food, health, planted_at, ticks }
local dirty = {}    -- [id] = true: changed since the last save
local inHouse = {}  -- [src] = house name (sent by qb-houses' client event)
local pending = {}  -- [src] = { kind, id, sort, building, coords, startedAt, duration }
local lastAsk = {}  -- [src] = ms

local TICK = QBWeed.GrowthTick * 60 -- seconds

local function now() return GetGameTimer() end
local function inv() return exports['vanta-inventory'] end

local function notify(src, key, kind, subs)
    Core.Functions.Notify(src, Lang:t(key, subs), kind or 'primary')
end

local function citizenid(src)
    local Player = Core.Functions.GetPlayer(src)
    return Player and Player.PlayerData.citizenid, Player
end

local function pos(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return nil end
    return GetEntityCoords(ped)
end

local function count(src, item)
    local ok, n = pcall(function() return inv():GetItemCount(src, item) end)
    return ok and tonumber(n) or 0
end

local function take(src, item, amount, reason)
    if count(src, item) < amount then return false end
    local left = amount
    local ok, stacks = pcall(function() return inv():GetItemsByName(src, item) end)
    for _, stack in ipairs(ok and stacks or {}) do
        local n = math.min(left, stack.amount or 0)
        if n > 0 and inv():RemoveItem(src, item, n, stack.slot, reason) then left = left - n end
        if left <= 0 then break end
    end
    TriggerClientEvent('vanta-inventory:client:ItemBox', src, Core.Shared.Items[item], 'remove')
    return left <= 0
end

local function give(src, item, amount, reason)
    if amount <= 0 then return true end
    local ok, done = pcall(function() return inv():AddItem(src, item, amount, false, false, reason) end)
    if ok and done then TriggerClientEvent('vanta-inventory:client:ItemBox', src, Core.Shared.Items[item], 'add') end
    return ok and done
end

-- ── Growing ────────────────────────────────────────────────────────────────

--- Works out the ticks that have passed up to `t` (os.time). Returns true if anything changed.
function Weed.Grow(p, t)
    local target = math.floor((t - p.planted_at) / TICK)
    if p.ticks >= target then return false end
    local cfg = QBWeed.Plants[p.sort]
    local done = 0
    while p.ticks < target and done < QBWeed.MaxCatchUpTicks do
        p.ticks = p.ticks + 1
        done = done + 1
        if p.health > 50 and p.stage < cfg.highestStage then
            p.progress = p.progress + math.random(QBWeed.Progress.min, QBWeed.Progress.max)
            if p.progress >= 100 then
                p.stage = p.stage + 1
                p.progress = 0
            end
        end
        if p.ticks % 2 == 0 then -- every second tick: nutrition and health
            p.food = math.max(0, p.food - QBWeed.FoodUsage)
            p.health = p.food >= 50 and math.min(100, p.health + 1) or math.max(0, p.health - 1)
        end
    end
    p.ticks = target
    dirty[p.id] = true
    return true
end

local function public(p, cid)
    local cfg = QBWeed.Plants[p.sort]
    return {
        id = p.id, sort = p.sort, label = cfg.label, stage = p.stage, highestStage = cfg.highestStage,
        progress = p.progress, food = p.food, health = p.health, gender = p.gender == 'woman' and 'F' or 'M',
        coords = { x = p.coords.x, y = p.coords.y, z = p.coords.z }, mine = p.owner == cid,
    }
end

local function save(p)
    MySQL.update.await('UPDATE vanta_weed_plants SET stage = ?, progress = ?, food = ?, health = ?, ticks = ? WHERE id = ?',
        { p.stage, p.progress, p.food, p.health, p.ticks, p.id })
    dirty[p.id] = nil
end

local function refresh() TriggerClientEvent('vanta-weed:client:Refresh', -1) end

CreateThread(function()
    local ok, err = exports['vanta-core']:ExecuteSqlFile(GetCurrentResourceName(), 'vanta-weed.sql')
    if not ok then print(('^1vanta-weed: database setup failed: %s^0'):format(tostring(err))) return end
    for _, r in ipairs(MySQL.query.await('SELECT * FROM vanta_weed_plants') or {}) do
        if QBWeed.Plants[r.sort] then
            Plants[r.id] = {
                id = r.id, building = r.building, owner = r.owner, sort = r.sort, gender = r.gender,
                coords = vector3(r.x, r.y, r.z), stage = r.stage, progress = r.progress, food = r.food,
                health = r.health, planted_at = r.planted_at, ticks = r.ticks,
            }
        end
    end
    -- grow every plant once a minute (catches up after a restart), save what changed
    while true do
        local t, changed = os.time(), false
        for _, p in pairs(Plants) do
            if Weed.Grow(p, t) then changed = true end
        end
        for id in pairs(dirty) do if Plants[id] then save(Plants[id]) else dirty[id] = nil end end
        if changed then refresh() end
        Wait(60000)
    end
end)

-- ── Where you are ──────────────────────────────────────────────────────────

--- The building (grow spot or house) src is standing in, as a key, and its plant limit.
function Weed.Building(src)
    local here = pos(src)
    if not here then return nil end
    for key, spot in pairs(QBWeed.Spots) do
        if #(here - spot.coords) <= spot.radius then return 'spot:' .. key, spot.maxPlants end
    end
    if QBWeed.HousePlants and inHouse[src] then return 'house:' .. inHouse[src], QBWeed.HouseMaxPlants end
    return nil
end

local function countWhere(fn)
    local n = 0
    for _, p in pairs(Plants) do if fn(p) then n = n + 1 end end
    return n
end

--- The plant `id` if src is next to it.
local function plantNear(src, id)
    local p = Plants[tonumber(id)]
    local here = pos(src)
    if not p or not here or #(here - p.coords) > QBWeed.Distance then return nil end
    return p
end

local function closestOwned(src, cid)
    local here = pos(src)
    local best, bestDist
    if not here then return nil end
    for _, p in pairs(Plants) do
        local d = #(here - p.coords)
        if p.owner == cid and d <= QBWeed.Distance and (not bestDist or d < bestDist) then best, bestDist = p, d end
    end
    return best
end

local function isPolice(Player)
    local job = Player and Player.PlayerData.job
    return job and job.name == 'police' and job.onduty == true
end

-- ── Timed actions ──────────────────────────────────────────────────────────

local function begin(src, data)
    data.startedAt = now()
    pending[src] = data
    TriggerClientEvent('vanta-weed:client:Progress', src, data.kind, data.duration)
    return data.duration
end

--- Using a seed: plant it in front of you, if you're in a grow spot (or a house) with room.
function Weed.StartPlant(src, sort)
    local cid = citizenid(src)
    if not cid or pending[src] or not QBWeed.Plants[sort] then return nil end
    local building, max = Weed.Building(src)
    if not building then notify(src, 'error.not_safe_here', 'error') return nil end
    if countWhere(function(p) return p.building == building end) >= max then notify(src, 'error.building_full', 'error') return nil end
    if countWhere(function(p) return p.owner == cid end) >= QBWeed.MaxPlantsPerPlayer then notify(src, 'error.too_many_plants', 'error') return nil end
    if count(src, 'weed_' .. sort .. '_seed') < 1 then return nil end
    -- 0.75 m in front of the player, worked out from the server's position and heading
    local here = pos(src)
    local h = math.rad(GetEntityHeading(GetPlayerPed(src)))
    local spot = vector3(here.x - math.sin(h) * 0.75, here.y + math.cos(h) * 0.75, here.z)
    for _, p in pairs(Plants) do
        if #(p.coords - spot) < QBWeed.PlantSpacing then notify(src, 'error.cant_place_here', 'error') return nil end
    end
    return begin(src, { kind = 'plant', sort = sort, building = building, coords = spot, duration = QBWeed.PlantTime })
end

--- Using plant food: feeds the closest plant you own.
function Weed.StartFeed(src)
    local cid = citizenid(src)
    if not cid or pending[src] then return nil end
    local p = closestOwned(src, cid)
    if not p then notify(src, 'error.no_plant_nearby', 'error') return nil end
    Weed.Grow(p, os.time())
    if p.health <= 0 then notify(src, 'error.plant_dead', 'error') return nil end
    if p.food >= 100 then notify(src, 'error.not_need_nutrition', 'error') return nil end
    if count(src, 'weed_nutrition') < 1 then return nil end
    return begin(src, { kind = 'feed', id = p.id, duration = math.random(QBWeed.FeedTime.min, QBWeed.FeedTime.max) })
end

--- [E] at a plant: harvest it when it's ready, remove it when it's dead, or destroy it (police).
function Weed.StartTend(src, id)
    local cid, Player = citizenid(src)
    if not cid or pending[src] then return nil end
    local p = plantNear(src, id)
    if not p then return nil end
    Weed.Grow(p, os.time())
    local kind
    if p.owner == cid and p.health > 0 and p.stage >= QBWeed.Plants[p.sort].highestStage then kind = 'harvest'
    elseif p.owner == cid and p.health <= 0 then kind = 'remove'
    elseif QBWeed.PoliceCanDestroy and isPolice(Player) then kind = 'destroy'
    else return nil end
    return begin(src, { kind = kind, id = p.id, duration = QBWeed.HarvestTime })
end

local FINISH = {}

function FINISH.plant(src, a, cid)
    local building = Weed.Building(src)
    if building ~= a.building or #(pos(src) - a.coords) > QBWeed.Distance + 1.0 then return false end
    if not take(src, 'weed_' .. a.sort .. '_seed', 1, 'vanta-weed:plant') then return false end
    local gender = math.random(1, 2) == 1 and 'man' or 'woman'
    local t = os.time()
    local id = MySQL.insert.await('INSERT INTO vanta_weed_plants (building, owner, sort, gender, x, y, z, planted_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        { building, cid, a.sort, gender, a.coords.x, a.coords.y, a.coords.z, t })
    if not id then return false end
    Plants[id] = { id = id, building = building, owner = cid, sort = a.sort, gender = gender, coords = a.coords,
        stage = 1, progress = 0, food = 100, health = 100, planted_at = t, ticks = 0 }
    refresh()
    return true
end

function FINISH.feed(src, a)
    local p = plantNear(src, a.id)
    if not p or not take(src, 'weed_nutrition', 1, 'vanta-weed:feed') then return false end
    local before = p.food
    p.food = math.min(100, p.food + math.random(QBWeed.FeedAmount.min, QBWeed.FeedAmount.max))
    save(p)
    notify(src, 'text.fed', 'success', { label = QBWeed.Plants[p.sort].label, before = before, after = p.food })
    refresh()
    return true
end

local function delete(p)
    Plants[p.id], dirty[p.id] = nil, nil
    MySQL.query.await('DELETE FROM vanta_weed_plants WHERE id = ?', { p.id })
    refresh()
end

function FINISH.harvest(src, a, cid)
    local p = plantNear(src, a.id)
    if not p or p.owner ~= cid then return false end
    local bags = math.random(QBWeed.BagsNeeded.min, QBWeed.BagsNeeded.max)
    if count(src, 'empty_weed_bag') < bags then notify(src, 'error.you_dont_have_enough_resealable_bags', 'error') return false end
    if not take(src, 'empty_weed_bag', bags, 'vanta-weed:harvest') then return false end
    delete(p)
    local s = QBWeed.Seeds[p.gender == 'woman' and 'female' or 'male']
    give(src, QBWeed.Plants[p.sort].item, bags, 'vanta-weed:harvest')
    give(src, 'weed_' .. p.sort .. '_seed', math.random(s.min, s.max), 'vanta-weed:harvest')
    notify(src, 'text.the_plant_has_been_harvested', 'success')
    return true
end

function FINISH.remove(src, a, cid)
    local p = plantNear(src, a.id)
    if not p or p.owner ~= cid or p.health > 0 then return false end
    delete(p)
    return true
end

function FINISH.destroy(src, a)
    local p = plantNear(src, a.id)
    if not p or not isPolice(Core.Functions.GetPlayer(src)) then return false end
    delete(p)
    notify(src, 'text.plant_destroyed', 'success')
    return true
end

--- Finishes the action src started: only after its time, and the checks again.
function Weed.Finish(src, kind)
    local a = pending[src]
    pending[src] = nil
    local cid = citizenid(src)
    if not a or a.kind ~= kind or not cid then return false end
    if now() - a.startedAt < a.duration - 300 then return false end -- the client skipped the wait
    return FINISH[kind](src, a, cid) == true
end

-- ── Events ─────────────────────────────────────────────────────────────────

--- The plants within 60 m of the player (to draw).
Core.Functions.CreateCallback('vanta-weed:server:GetPlants', function(source, cb)
    local t = now()
    if lastAsk[source] and t - lastAsk[source] < 500 then return cb(nil) end
    lastAsk[source] = t
    local cid = citizenid(source)
    local here = pos(source)
    local list = {}
    if cid and here then
        for _, p in pairs(Plants) do
            if #(here - p.coords) <= 60.0 then
                Weed.Grow(p, os.time())
                list[#list + 1] = public(p, cid)
            end
        end
    end
    cb(list)
end)

Core.Functions.CreateCallback('vanta-weed:server:Tend', function(source, cb, id)
    cb(Weed.StartTend(source, id))
end)

RegisterNetEvent('vanta-weed:server:Finish', function(kind)
    if type(kind) ~= 'string' or not FINISH[kind] then return end
    Weed.Finish(source, kind)
end)

RegisterNetEvent('vanta-weed:server:Cancel', function() pending[source] = nil end)

-- qb-houses' client tells us which house the player walked into (see config: HousePlants)
RegisterNetEvent('vanta-weed:server:EnterHouse', function(house)
    if type(house) ~= 'string' or house == '' then return end
    inHouse[source] = house:sub(1, 50)
end)

RegisterNetEvent('vanta-weed:server:LeaveHouse', function() inHouse[source] = nil end)

AddEventHandler('playerDropped', function()
    pending[source], inHouse[source], lastAsk[source] = nil, nil, nil
end)

CreateThread(function()
    for sort in pairs(QBWeed.Plants) do
        Core.Functions.CreateUseableItem('weed_' .. sort .. '_seed', function(source) return Weed.StartPlant(source, sort) end)
    end
    Core.Functions.CreateUseableItem('weed_nutrition', function(source) return Weed.StartFeed(source) end)
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for id in pairs(dirty) do if Plants[id] then save(Plants[id]) end end
end)

Weed.Plants, Weed.Pending = Plants, pending -- for the tests
